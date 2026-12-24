//// El servidor entero, por la red.

import botica_core/day
import botica_server
import botica_server/clock
import botica_server/config.{type Config, Config, Database}
import envoy
import gleam/erlang/process
import gleam/int
import gleam/option.{Some}
import gleam/string
import gleeunit
import pog
import simplifile
import store_test.{Timeout}
import support

pub fn main() -> Nil {
  gleeunit.main()
}

type Socket

@external(erlang, "http_test_ffi", "open")
fn open(port: Int, request: String) -> Socket

@external(erlang, "http_test_ffi", "send")
fn send(port: Int, request: String) -> String

@external(erlang, "http_test_ffi", "read_until")
fn read_until(socket: Socket, wanted: String) -> String

@external(erlang, "http_test_ffi", "close")
fn close(socket: Socket) -> Nil

const port = 8790

const site = "build/sitio-entero"

fn settings() -> Config {
  let assert Ok(url) = envoy.get("BOTICA_TEST_DB_URL")
  let assert Ok(db) = pog.url_config(process.new_name("x"), url)
  let assert Some(password) = db.password
  Config(
    port:,
    interface: "127.0.0.1",
    secret: string.repeat("clave", 8),
    database: Database(
      host: db.host,
      port: db.port,
      name: db.database,
      user: db.user,
      password:,
      ssl: False,
    ),
    site:,
    allowed_origin: "https://ejemplo.github.io",
    trust_proxy: True,
  )
}

fn get(path: String) -> String {
  "GET "
  <> path
  <> " HTTP/1.1\r\nhost: localhost\r\norigin: https://ejemplo.github.io\r\nconnection: close\r\n\r\n"
}

fn post(from: String) -> String {
  let body =
    "{\"hospital\":\"hospital-uno\",\"medicine\":\"losartan-solido-oral-50-mg\",\"outcome\":\"missing\",\"visited_on\":\""
    <> day.to_iso(clock.today())
    <> "\"}"
  "POST /api/v1/reports HTTP/1.1\r\nhost: localhost\r\nconnection: close\r\ncontent-type: application/json\r\nx-forwarded-for: 1.1.1.1, "
  <> from
  <> "\r\ncontent-length: "
  <> int.to_string(string.code_unit_size(body))
  <> "\r\n\r\n"
  <> body
}

pub fn a_report_reaches_an_open_page_test_() {
  Timeout(40, fn() {
    // Deja la base vacía antes de que el servidor ponga sus tablas.
    support.database(fn(_) { Nil })
    let assert Ok(_) = simplifile.create_directory_all(site <> "/bulletin")
    let assert Ok(_) =
      simplifile.copy_file(
        "test/fixtures/site_index.json",
        site <> "/bulletin/index.json",
      )
    let assert Ok(_) = simplifile.write(site <> "/index.html", "portada")
    assert botica_server.start(settings()) == Ok(Nil)

    assert string.contains(send(port, get("/")), "portada")
    assert string.contains(send(port, get("/health")), "\"ok\"")

    let live = open(port, get("/api/v1/reports/stream"))
    let hello = read_until(live, "event: alive")
    assert string.contains(hello, "text/event-stream")
    assert string.contains(
      hello,
      "access-control-allow-origin: https://ejemplo.github.io",
    )

    // Detrás del proxy cuentan las direcciones que él escribe al final: son tres personas.
    assert string.contains(send(port, post("10.0.0.1")), "\"needed\":2")
    assert string.contains(send(port, post("10.0.0.2")), "\"needed\":1")
    assert string.contains(send(port, post("10.0.0.3")), "\"confirmed\"")
    let news = read_until(live, "\"confirmed\"")
    assert string.contains(news, "event: report")
    assert string.contains(news, "\"missing\":3")
    close(live)
  })
}

pub fn it_says_why_it_does_not_start_test_() {
  Timeout(40, fn() {
    let config = settings()
    let assert Error(reason) =
      botica_server.start(Config(..config, site: "no-hay"))
    assert string.contains(reason, "no-hay/bulletin/index.json")

    let folder = "build/sitio-roto/bulletin"
    let assert Ok(_) = simplifile.create_directory_all(folder)
    let assert Ok(_) = simplifile.write(folder <> "/index.json", "{}")
    let assert Error(reason) =
      botica_server.start(Config(..config, site: "build/sitio-roto"))
    assert string.contains(reason, "no es un boletín válido")
  })
}
