import botica_core/bulletin
import botica_core/day
import botica_server/bulletin_board
import botica_server/bulletin_shelf
import botica_server/clock
import botica_server/limiter.{type Rules, Rules}
import botica_server/privacy.{Visitor}
import botica_server/router.{Context}
import gleam/erlang/process
import gleam/http.{Delete, Get, Options, Post}
import gleam/http/response
import gleam/json
import gleam/list
import gleam/string
import pog
import simplifile
import store_test.{Timeout}
import support
import wisp
import wisp/simulate

const losartan = "losartan-solido-oral-50-mg"

const site = "build/site-de-prueba"

type App {
  App(context: router.Context, board: process.Name(bulletin_board.Message))
}

fn app(db: pog.Connection, rules: Rules) -> App {
  let limiter_name = process.new_name("limiter")
  let board = process.new_name("board")
  let shelf = process.new_name("shelf")
  let assert Ok(_) =
    bulletin_shelf.start(shelf, db, "no-hay", support.index(), 60_000)
  let assert Ok(_) = limiter.start(limiter_name, rules)
  let assert Ok(_) = bulletin_board.start(board)
  let assert Ok(_) = simplifile.create_directory_all(site <> "/assets")
  let assert Ok(_) = simplifile.write(site <> "/index.html", "<p>portada</p>")
  let assert Ok(_) = simplifile.write(site <> "/assets/a.js", "1")
  App(
    board:,
    context: Context(
      db:,
      shelf:,
      secret: string.repeat("clave", 8),
      site:,
      allowed_origin: "https://ejemplo.github.io",
      limiter: limiter_name,
      board:,
    ),
  )
}

fn call(app: App, request: wisp.Request, network: String) {
  router.handle(request, Visitor(network, "Firefox"), app.context)
}

fn body(hospital: String, medicine: String, outcome: String, date: String) {
  json.object([
    #("hospital", json.string(hospital)),
    #("medicine", json.string(medicine)),
    #("outcome", json.string(outcome)),
    #("visited_on", json.string(date)),
  ])
}

fn post(app: App, json: json.Json, network: String) {
  simulate.request(Post, "/api/v1/reports")
  |> simulate.json_body(json)
  |> call(app, _, network)
}

fn today() -> String {
  day.to_iso(clock.today())
}

const generous = Rules(burst: 50, refill_seconds: 1)

pub fn from_the_first_report_to_the_open_data_test_() {
  Timeout(30, fn() {
    use db <- support.database
    let app = app(db, generous)
    let listener = process.new_subject()
    assert bulletin_board.join(app.board, listener)

    let sent = body("hospital-uno", losartan, "missing", today())
    let first = post(app, sent, "10.0.0.1")
    assert first.status == 201
    assert string.contains(simulate.read_body(first), "\"needed\":2")

    // Lo que falta confirmar no sale en los datos abiertos.
    let csv = call(app, simulate.request(Get, "/api/v1/reports.csv"), "x")
    assert simulate.read_body(csv)
      == "hospital,medicine,missing,partial,found,last_visit\n"

    let _ = post(app, sent, "10.0.0.2")
    let third = post(app, sent, "10.0.0.3")
    assert string.contains(simulate.read_body(third), "\"missing\":3")
    let csv = call(app, simulate.request(Get, "/api/v1/reports.csv"), "x")
    assert string.contains(
      simulate.read_body(csv),
      "hospital-uno," <> losartan <> ",3,0,0," <> today(),
    )

    // Cada aviso llegó a las páginas abiertas.
    let assert Ok(_) = process.receive(listener, 1000)
    let assert Ok(_) = process.receive(listener, 1000)
    let assert Ok(_) = process.receive(listener, 1000)

    let list =
      call(
        app,
        simulate.request(Get, "/api/v1/reports?hospital=hospital-uno"),
        "x",
      )
    assert list.status == 200
    assert string.contains(simulate.read_body(list), "\"confirmed\"")
    let other =
      call(
        app,
        simulate.request(Get, "/api/v1/reports?hospital=hospital-dos"),
        "x",
      )
    assert string.contains(simulate.read_body(other), "\"reports\":[]")
  })
}

pub fn what_is_not_accepted_test_() {
  Timeout(30, fn() {
    use db <- support.database
    let app = app(db, generous)
    let rejected = fn(json, fragment) {
      let response = post(app, json, "10.0.0.1")
      assert response.status == 422
      assert string.contains(simulate.read_body(response), fragment)
    }
    let old = day.to_iso(day.add(clock.today(), -15))
    let tomorrow = day.to_iso(day.add(clock.today(), 1))
    rejected(body("otro", losartan, "missing", today()), "no está en la lista")
    rejected(body("hospital-uno", "x", "missing", today()), "lista oficial")
    rejected(
      body("hospital-uno", losartan, "missing", tomorrow),
      "después de hoy",
    )
    rejected(body("hospital-uno", losartan, "missing", old), "dos semanas")
    rejected(body("hospital-uno", losartan, "robada", today()), "qué pasó")
    rejected(
      body("hospital-uno", losartan, "missing", "2026-02-30"),
      "la fecha",
    )
    rejected(json.object([]), "necesita hospital")

    // Un cuerpo enorme no se lee.
    let huge = body(string.repeat("a", 5000), losartan, "missing", today())
    assert post(app, huge, "10.0.0.1").status == 413

    let text =
      simulate.request(Post, "/api/v1/reports")
      |> simulate.string_body("hola")
    assert call(app, text, "10.0.0.1").status == 415
    assert call(app, simulate.request(Delete, "/api/v1/reports"), "x").status
      == 405
  })
}

pub fn brakes_test_() {
  Timeout(30, fn() {
    use db <- support.database
    let sent = body("hospital-uno", losartan, "missing", today())

    let app_one = app(db, Rules(burst: 2, refill_seconds: 600))
    assert post(app_one, sent, "10.0.0.1").status == 201
    assert post(app_one, sent, "10.0.0.1").status == 201
    let limited = post(app_one, sent, "10.0.0.1")
    assert limited.status == 429
    assert response.get_header(limited, "retry-after") == Ok("600")

    // Tres navegadores desde una misma conexión: el tercero no cuenta.
    let app_two = app(db, generous)
    let from = fn(agent) {
      simulate.request(Post, "/api/v1/reports")
      |> simulate.json_body(sent)
      |> router.handle(Visitor("10.0.0.7", agent), app_two.context)
    }
    assert list.map(["a", "b", "c"], fn(agent) { from(agent).status })
      == [201, 201, 409]
  })
}

pub fn pages_and_headers_test_() {
  Timeout(30, fn() {
    use db <- support.database
    let app = app(db, generous)
    let get = fn(path) { call(app, simulate.request(Get, path), "x") }

    let home = get("/")
    assert home.status == 200
    assert simulate.read_body(home) == "<p>portada</p>"
    let assert Ok(policy) = response.get_header(home, "content-security-policy")
    assert string.contains(policy, "default-src 'none'")
    assert get("/assets/a.js").status == 200
    assert get("/assets/../../../gleam.toml").status == 404
    assert get("/no-hay").status == 404
    assert get("/api/v1/no-hay").status == 404
    assert get("/health").status == 200

    // Solo el origen configurado puede leer desde otra página.
    let from = fn(origin, method) {
      simulate.request(method, "/api/v1/reports")
      |> simulate.header("origin", origin)
      |> call(app, _, "x")
      |> response.get_header("access-control-allow-origin")
    }
    assert from("https://ejemplo.github.io", Get)
      == Ok("https://ejemplo.github.io")
    assert from("https://ejemplo.github.io", Options)
      == Ok("https://ejemplo.github.io")
    assert from("https://otro.example", Get) == Error(Nil)
  })
}

pub fn without_a_database_test() {
  // Un nombre sin conexiones detrás: la base "no responde".
  let config = pog.default_config(process.new_name("apagada")) |> pog.port(1)
  let assert Ok(_) = pog.start(config)
  let app = app(pog.named_connection(config.pool_name), generous)
  let health = call(app, simulate.request(Get, "/health"), "x")
  assert health.status == 503
}

pub fn fixture_matches_the_format_test() {
  assert support.index().kind == bulletin.Base
}
