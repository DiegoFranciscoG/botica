//// Rutas de la API y de los archivos de la página.

import botica_core/bulletin
import botica_core/day
import botica_core/report.{type Report}
import botica_server/bulletin_board
import botica_server/bulletin_shelf
import botica_server/clock
import botica_server/limiter
import botica_server/privacy.{type Visitor}
import botica_server/store
import gleam/dynamic/decode
import gleam/erlang/process.{type Name}
import gleam/http
import gleam/http/request
import gleam/http/response
import gleam/int
import gleam/json
import gleam/list
import gleam/option
import gleam/result
import gleam/string
import gleam/time/timestamp
import pog
import wisp.{type Request, type Response}

pub type Context {
  Context(
    db: pog.Connection,
    shelf: Name(bulletin_shelf.Message),
    secret: String,
    site: String,
    allowed_origin: String,
    limiter: Name(limiter.Message),
    board: Name(bulletin_board.Message),
  )
}

/// Un aviso cabe de sobra en 2 KB.
const max_body = 2048

pub fn handle(
  request: Request,
  visitor: Visitor,
  context: Context,
) -> Response {
  let request = wisp.set_max_body_size(request, max_body)
  use <- wisp.log_request(request)
  use <- wisp.rescue_crashes
  use request <- wisp.handle_head(request)
  case wisp.path_segments(request) {
    ["health"] -> health(request, context)
    ["api", "v1", ..rest] -> {
      use <- cors(request, context)
      case rest {
        ["reports"] ->
          case request.method {
            http.Get -> list_reports(request, context)
            http.Post -> create_report(request, visitor, context)
            _ -> wisp.method_not_allowed([http.Get, http.Post])
          }
        ["reports.csv"] -> export_reports(request, context)
        _ -> problem(404, "Esa dirección no existe.")
      }
    }
    _ -> site(request, context)
  }
  |> secure_headers
}

// ---------------------------------------------------------------- estado

fn health(request: Request, context: Context) -> Response {
  use <- wisp.require_method(request, http.Get)
  case store.healthy(context.db) {
    True ->
      wisp.json_response("{\"status\":\"ok\"}", 200)
      |> wisp.set_header("cache-control", "no-store")
    False -> problem(503, "La base de datos no responde.")
  }
}

// ---------------------------------------------------------------- avisos

fn list_reports(request: Request, context: Context) -> Response {
  let #(hospital, medicine) = filters(request)
  case store.tallies(context.db, clock.today(), hospital:, medicine:) {
    Ok(tallies) ->
      json.object([
        #("window_days", json.int(report.window_days)),
        #("threshold", json.int(report.threshold)),
        #("reports", json.array(tallies, report.tally_to_json)),
      ])
      |> json.to_string
      |> wisp.json_response(200)
      |> wisp.set_header("cache-control", "public, max-age=15")
    Error(error) -> unavailable(error)
  }
}

fn filters(request: Request) -> #(String, String) {
  let query = wisp.get_query(request)
  let pick = fn(name) { list.key_find(query, name) |> result.unwrap("") }
  #(pick("hospital"), pick("medicine"))
}

fn create_report(
  request: Request,
  visitor: Visitor,
  context: Context,
) -> Response {
  let now = timestamp.to_unix_seconds_and_nanoseconds(timestamp.system_time()).0
  use body <- wisp.require_json(request)
  case decode.run(body, report.report_decoder()) {
    Error(_) ->
      problem(
        422,
        "El aviso necesita hospital, medicina, qué pasó y la fecha de la visita.",
      )
    Ok(report) ->
      case check(report, context) {
        Error(rejection) -> problem(422, report.explain(rejection))
        Ok(report) ->
          case limiter.allow(context.limiter, visitor.network, now) {
            False ->
              problem(429, "Ya enviaste varios avisos. Espera unos minutos.")
              |> wisp.set_header("retry-after", "600")
            True -> save(report, visitor, context)
          }
      }
  }
}

fn check(report: Report, context: Context) -> Result(Report, report.Rejection) {
  let index = bulletin_shelf.take(context.shelf)
  use _ <- result.try(
    bulletin.find_hospital(index, report.hospital)
    |> result.replace_error(report.UnknownHospital),
  )
  use _ <- result.try(
    bulletin.find_medicine(index, report.medicine)
    |> result.replace_error(report.UnknownMedicine),
  )
  report.check_visit(report.visited_on, clock.today())
  |> result.replace(report)
}

fn save(report: Report, visitor: Visitor, context: Context) -> Response {
  let keys =
    privacy.keys(context.secret, visitor, report.hospital, report.medicine)
  case store.save(context.db, report, keys, clock.today()) {
    Ok(store.OriginFull) ->
      problem(
        409,
        "Desde esta conexión ya hay dos avisos de esa medicina en ese hospital. Para que cuente, el siguiente tiene que llegar desde otra.",
      )
    Ok(store.Saved(tally)) -> {
      bulletin_board.publish(context.board, tally)
      report.tally_to_json(tally)
      |> json.to_string
      |> wisp.json_response(201)
    }
    Error(error) -> unavailable(error)
  }
}

/// Datos abiertos: solo lo confirmado, igual que en la página.
fn export_reports(request: Request, context: Context) -> Response {
  use <- wisp.require_method(request, http.Get)
  case store.tallies(context.db, clock.today(), hospital: "", medicine: "") {
    Error(error) -> unavailable(error)
    Ok(tallies) -> {
      let rows =
        list.filter_map(tallies, fn(tally) {
          case tally {
            report.Waiting(..) -> Error(Nil)
            report.Confirmed(
              hospital:,
              medicine:,
              missing:,
              partial:,
              found:,
              last_visit:,
            ) ->
              [
                hospital,
                medicine,
                int.to_string(missing),
                int.to_string(partial),
                int.to_string(found),
                day.to_iso(last_visit),
              ]
              |> string.join(",")
              |> Ok
          }
        })
      let header = "hospital,medicine,missing,partial,found,last_visit"
      wisp.ok()
      |> wisp.set_header("content-type", "text/csv; charset=utf-8")
      |> wisp.set_header(
        "content-disposition",
        "attachment; filename=\"avisos-botica.csv\"",
      )
      |> wisp.string_body(string.join([header, ..rows], "\n") <> "\n")
    }
  }
}

// ---------------------------------------------------------------- página

fn site(request: Request, context: Context) -> Response {
  use <- wisp.serve_static(request, under: "/", from: context.site)
  case request.method, wisp.path_segments(request) {
    http.Get, [] ->
      wisp.response(200)
      |> wisp.set_header("content-type", "text/html; charset=utf-8")
      |> wisp.set_header("cache-control", "no-cache")
      |> wisp.set_body(wisp.File(
        path: context.site <> "/index.html",
        offset: 0,
        limit: option.None,
      ))
    _, _ -> problem(404, "Esa dirección no existe.")
  }
}

// ---------------------------------------------------------------- respuestas

fn problem(status: Int, detail: String) -> Response {
  json.object([#("detail", json.string(detail))])
  |> json.to_string
  |> wisp.json_response(status)
}

fn unavailable(error: store.StoreError) -> Response {
  wisp.log_error("Base de datos: " <> store.describe(error))
  problem(503, "No pudimos guardar ni leer avisos ahora. Intenta en un rato.")
}

fn cors(
  request: Request,
  context: Context,
  next: fn() -> Response,
) -> Response {
  case request.method, allowed(request, context) {
    http.Options, True -> wisp.no_content()
    _, _ -> next()
  }
  |> cors_headers(request, context)
}

fn allowed(request: request.Request(a), context: Context) -> Bool {
  context.allowed_origin != ""
  && request.get_header(request, "origin") == Ok(context.allowed_origin)
}

/// Deja que lea la respuesta la copia de la página que está en el origen configurado, y ninguna otra.
pub fn cors_headers(
  response: response.Response(a),
  request: request.Request(b),
  context: Context,
) -> response.Response(a) {
  case allowed(request, context) {
    False -> response
    True ->
      response
      |> response.set_header(
        "access-control-allow-origin",
        context.allowed_origin,
      )
      |> response.set_header("access-control-allow-methods", "GET, POST")
      |> response.set_header("access-control-allow-headers", "content-type")
      |> response.set_header("vary", "origin")
  }
}

fn secure_headers(response: Response) -> Response {
  response
  |> response.set_header("x-content-type-options", "nosniff")
  |> response.set_header("referrer-policy", "no-referrer")
  |> response.set_header(
    "permissions-policy",
    "camera=(), geolocation=(), microphone=()",
  )
  |> response.set_header(
    "content-security-policy",
    "default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; font-src 'self'; connect-src 'self'; manifest-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
  )
}
