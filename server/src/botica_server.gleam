//// Servidor de botica: página, API de avisos y novedades en vivo, bajo un supervisor de OTP.

import botica_core/bulletin.{type Index}
import botica_core/report.{type Tally}
import botica_server/bulletin_board
import botica_server/config.{type Config}
import botica_server/janitor
import botica_server/limiter
import botica_server/privacy.{type Visitor}
import botica_server/router.{Context}
import botica_server/store
import gleam/erlang/process.{type Subject}
import gleam/http
import gleam/http/request.{type Request}
import gleam/http/response.{type Response}
import gleam/int
import gleam/io
import gleam/json
import gleam/list
import gleam/option.{Some}
import gleam/otp/actor
import gleam/otp/static_supervisor as supervisor
import gleam/result
import gleam/string
import gleam/string_tree
import mist
import pog
import simplifile
import wisp
import wisp/wisp_mist

pub fn main() -> Nil {
  wisp.configure_logger()
  hide_state()
  case config.load() |> result.try(start) {
    Ok(_) -> process.sleep_forever()
    Error(reason) -> {
      io.println_error("botica no arrancó: " <> reason)
      halt(1)
    }
  }
}

@external(erlang, "erlang", "halt")
fn halt(status: Int) -> Nil

@external(erlang, "botica_server_log_ffi", "hide_state")
fn hide_state() -> Nil

/// Arranca todo o explica por qué no pudo.
pub fn start(config: Config) -> Result(Nil, String) {
  use index <- result.try(read_index(config.site <> "/bulletin/index.json"))
  let pool = process.new_name("botica_db")
  let limiter_name = process.new_name("botica_limiter")
  let board = process.new_name("botica_board")
  let db = pog.named_connection(pool)

  // La base primero: sin tablas no tiene sentido abrir el puerto.
  use _ <- result.try(
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(pog.supervised(database(config, pool)))
    |> supervisor.start
    |> result.replace_error("no se pudo abrir la conexión con la base"),
  )
  use applied <- result.try(prepare(db, index, 10))
  list.each(applied, fn(name) { wisp.log_info("Migración aplicada: " <> name) })

  let context =
    Context(
      db:,
      index:,
      secret: config.secret,
      site: config.site,
      allowed_origin: config.allowed_origin,
      limiter: limiter_name,
      board:,
    )
  let web =
    mist.new(fn(request) { serve(request, config, context) })
    |> mist.port(config.port)
    |> mist.bind(config.interface)
    |> mist.after_start(fn(port, _, _) {
      wisp.log_info("botica escucha en el puerto " <> int.to_string(port))
    })
  supervisor.new(supervisor.OneForOne)
  |> supervisor.add(limiter.supervised(limiter_name, limiter.default_rules))
  |> supervisor.add(bulletin_board.supervised(board))
  |> supervisor.add(janitor.supervised(db))
  |> supervisor.add(mist.supervised(web))
  |> supervisor.start
  |> result.replace(Nil)
  |> result.map_error(fn(error) { string.inspect(error) })
}

fn read_index(path: String) -> Result(Index, String) {
  use text <- result.try(
    simplifile.read(path)
    |> result.map_error(fn(error) {
      "no se pudo leer " <> path <> ": " <> simplifile.describe_error(error)
    }),
  )
  json.parse(text, bulletin.index_decoder())
  |> result.map_error(fn(error) {
    path <> " no es un boletín válido: " <> string.inspect(error)
  })
}

fn database(config: Config, pool: process.Name(pog.Message)) -> pog.Config {
  let db = config.database
  pog.default_config(pool)
  |> pog.host(db.host)
  |> pog.port(db.port)
  |> pog.database(db.name)
  |> pog.user(db.user)
  |> pog.password(Some(db.password))
  |> pog.ssl(case db.ssl {
    True -> pog.SslVerified
    False -> pog.SslDisabled
  })
  |> pog.pool_size(8)
}

/// Espera a que la base responda, aplica migraciones y carga las listas del boletín.
fn prepare(
  db: pog.Connection,
  index: Index,
  tries: Int,
) -> Result(List(String), String) {
  let assert Ok(priv) = wisp.priv_directory("botica_server")
  let outcome = {
    use applied <- result.try(store.migrate(db, priv <> "/migrations"))
    use _ <- result.map(store.sync(db, index))
    applied
  }
  case outcome {
    Ok(applied) -> Ok(applied)
    Error(store.QueryFailed(pog.ConnectionUnavailable)) if tries > 1 -> {
      process.sleep(1000)
      prepare(db, index, tries - 1)
    }
    Error(error) -> Error(store.describe(error))
  }
}

// ---------------------------------------------------------------- peticiones

fn serve(
  request: Request(mist.Connection),
  config: Config,
  context: router.Context,
) -> Response(mist.ResponseData) {
  case request.method, request.path_segments(request) {
    http.Get, ["api", "v1", "reports", "stream"] -> stream(request, context)
    _, _ -> {
      let visitor = visitor(request, config.trust_proxy)
      wisp_mist.handler(router.handle(_, visitor, context), config.secret)(
        request,
      )
    }
  }
}

fn visitor(request: Request(mist.Connection), trust_proxy: Bool) -> Visitor {
  let direct =
    mist.get_connection_info(request.body)
    |> result.map(fn(info) { mist.ip_address_to_string(info.ip_address) })
    |> result.unwrap("desconocida")
  let address = case trust_proxy {
    False -> direct
    True ->
      request.get_header(request, "x-forwarded-for")
      |> result.try(fn(hops) { string.split(hops, ",") |> list.last })
      |> result.map(string.trim)
      |> result.unwrap(direct)
  }
  let agent = request.get_header(request, "user-agent") |> result.unwrap("")
  privacy.visitor(address, agent)
}

type StreamMessage {
  Changed(Tally)
  KeepAlive
}

/// Novedades en vivo por Server-Sent Events. Cada conexión es un proceso; al cerrarse, el tablón
/// deja de escribirle.
fn stream(
  request: Request(mist.Connection),
  context: router.Context,
) -> Response(mist.ResponseData) {
  mist.server_sent_events(
    request:,
    initial_response: response.new(200)
      |> response.set_header("x-accel-buffering", "no")
      |> router.cors_headers(request, context),
    init: fn(subject) {
      relay(subject, context.board)
      process.send(subject, KeepAlive)
      subject
    },
    loop: fn(subject, message, connection) {
      let event = case message {
        Changed(tally) ->
          report.tally_to_json(tally)
          |> json.to_string_tree
          |> mist.event
          |> mist.event_name("report")
        KeepAlive -> {
          let _ = process.send_after(subject, 25_000, KeepAlive)
          mist.event(string_tree.from_string("{}"))
          |> mist.event_name("alive")
        }
      }
      case mist.send_event(connection, event) {
        Ok(_) -> actor.continue(subject)
        Error(_) -> actor.stop()
      }
    },
  )
}

/// Un proceso enlazado a la conexión traduce los conteos del tablón a mensajes de la conexión.
fn relay(
  subject: Subject(StreamMessage),
  board: process.Name(bulletin_board.Message),
) -> Nil {
  let _ =
    process.spawn(fn() {
      let tallies = process.new_subject()
      case bulletin_board.join(board, tallies) {
        True -> forward(tallies, subject)
        False -> Nil
      }
    })
  Nil
}

fn forward(from: Subject(Tally), to: Subject(StreamMessage)) -> Nil {
  process.send(to, Changed(process.receive_forever(from)))
  forward(from, to)
}
