//// Guarda el boletín que está en uso y lo cambia cuando aparece uno nuevo en la carpeta, sin
//// reiniciar el servidor. Si el nuevo no se puede leer, sigue con el que tenía.

import botica_core/bulletin.{type Index}
import botica_server/store
import gleam/erlang/process.{type Name, type Subject}
import gleam/json
import gleam/otp/actor
import gleam/otp/supervision
import gleam/result
import gleam/string
import pog
import simplifile
import wisp

/// Cada cuánto se mira si el archivo cambió.
pub const every_ms = 300_000

pub opaque type Message {
  Look
  Take(reply: Subject(Index))
}

type State {
  State(
    db: pog.Connection,
    path: String,
    index: Index,
    seen: Int,
    self: Subject(Message),
    every: Int,
  )
}

pub fn supervised(
  name: Name(Message),
  db: pog.Connection,
  path: String,
  index: Index,
) {
  supervision.worker(fn() { start(name, db, path, index, every_ms) })
}

pub fn start(
  name: Name(Message),
  db: pog.Connection,
  path: String,
  index: Index,
  every: Int,
) -> actor.StartResult(Subject(Message)) {
  actor.new_with_initialiser(1000, fn(self) {
    let _ = process.send_after(self, every, Look)
    actor.initialised(State(db:, path:, index:, seen: 0, self:, every:))
    |> actor.returning(self)
    |> Ok
  })
  |> actor.on_message(handle)
  |> actor.named(name)
  |> actor.start
}

/// El boletín en uso.
pub fn take(name: Name(Message)) -> Index {
  actor.call(process.named_subject(name), 1000, Take)
}

pub fn read(path: String) -> Result(Index, String) {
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

fn handle(state: State, message: Message) -> actor.Next(State, Message) {
  case message {
    Take(reply:) -> {
      process.send(reply, state.index)
      actor.continue(state)
    }
    Look -> {
      let _ = process.send_after(state.self, state.every, Look)
      actor.continue(look(state))
    }
  }
}

fn look(state: State) -> State {
  let modified =
    simplifile.file_info(state.path)
    |> result.map(fn(info) { info.mtime_seconds })
    |> result.unwrap(state.seen)
  case modified == state.seen {
    True -> state
    False ->
      case replace(state) {
        Ok(index) -> State(..state, index:, seen: modified)
        Error(reason) -> {
          wisp.log_error("Se queda el boletín anterior: " <> reason)
          State(..state, seen: modified)
        }
      }
  }
}

/// Las listas entran a la base antes de aceptar avisos con ellas.
fn replace(state: State) -> Result(Index, String) {
  use index <- result.try(read(state.path))
  store.sync(state.db, index)
  |> result.map_error(store.describe)
  |> result.replace(index)
}
