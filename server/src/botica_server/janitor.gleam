//// Una vez al día borra las huellas de los avisos que ya no cuentan.

import botica_server/clock
import botica_server/store
import gleam/erlang/process.{type Subject}
import gleam/int
import gleam/otp/actor
import gleam/otp/supervision
import pog
import wisp

const every_ms = 86_400_000

type Sweep {
  Sweep
}

pub fn supervised(db: pog.Connection) {
  supervision.worker(fn() { start(db) })
}

fn start(db: pog.Connection) {
  actor.new_with_initialiser(1000, fn(subject: Subject(Sweep)) {
    process.send(subject, Sweep)
    Ok(actor.initialised(subject) |> actor.returning(Nil))
  })
  |> actor.on_message(fn(subject, _) {
    case store.forget(db, clock.today()) {
      Ok(0) -> Nil
      Ok(count) -> wisp.log_info("Huellas borradas: " <> int.to_string(count))
      Error(error) ->
        wisp.log_error("No se borraron huellas: " <> store.describe(error))
    }
    let _ = process.send_after(subject, every_ms, Sweep)
    actor.continue(subject)
  })
  |> actor.start
}
