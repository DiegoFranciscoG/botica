//// Reparte cada novedad a las páginas abiertas. Es un actor que guarda a quién avisar y se entera
//// solo, por el monitor de Erlang, cuando una de esas conexiones se cierra.

import botica_core/report.{type Tally}
import gleam/dict.{type Dict}
import gleam/erlang/process.{type Name, type Subject}
import gleam/otp/actor
import gleam/otp/supervision
import gleam/result

/// Conexiones en vivo a la vez. Las demás piden los datos al abrir y no reciben cambios.
pub const max_listeners = 2000

pub opaque type Message {
  Join(listener: Subject(Tally), reply: Subject(Bool))
  Publish(tally: Tally)
  Left(process.Down)
  Count(reply: Subject(Int))
}

type State {
  State(
    listeners: Dict(process.Pid, Subject(Tally)),
    selector: process.Selector(Message),
  )
}

pub fn supervised(name: Name(Message)) {
  supervision.worker(fn() { start(name) })
}

pub fn start(name: Name(Message)) -> actor.StartResult(Subject(Message)) {
  actor.new_with_initialiser(1000, fn(subject) {
    let selector =
      process.new_selector()
      |> process.select(subject)
      |> process.select_monitors(Left)
    actor.initialised(State(listeners: dict.new(), selector:))
    |> actor.selecting(selector)
    |> actor.returning(subject)
    |> Ok
  })
  |> actor.on_message(handle)
  |> actor.named(name)
  |> actor.start
}

/// Se apunta para recibir novedades. Devuelve `False` si ya no caben más.
pub fn join(name: Name(Message), listener: Subject(Tally)) -> Bool {
  actor.call(process.named_subject(name), 1000, Join(listener, _))
}

pub fn publish(name: Name(Message), tally: Tally) -> Nil {
  process.send(process.named_subject(name), Publish(tally))
}

pub fn count(name: Name(Message)) -> Int {
  actor.call(process.named_subject(name), 1000, Count)
}

fn handle(state: State, message: Message) -> actor.Next(State, Message) {
  case message {
    Join(listener:, reply:) -> {
      let owner = process.subject_owner(listener)
      case dict.size(state.listeners) < max_listeners, owner {
        True, Ok(pid) -> {
          let _ = process.monitor(pid)
          process.send(reply, True)
          actor.continue(
            State(
              ..state,
              listeners: dict.insert(state.listeners, pid, listener),
            ),
          )
        }
        _, _ -> {
          process.send(reply, False)
          actor.continue(state)
        }
      }
    }
    Publish(tally:) -> {
      dict.each(state.listeners, fn(_, listener) {
        process.send(listener, tally)
      })
      actor.continue(state)
    }
    Left(down) -> {
      let listeners =
        down_pid(down)
        |> result.map(dict.delete(state.listeners, _))
        |> result.unwrap(state.listeners)
      actor.continue(State(..state, listeners:))
    }
    Count(reply:) -> {
      process.send(reply, dict.size(state.listeners))
      actor.continue(state)
    }
  }
}

fn down_pid(down: process.Down) -> Result(process.Pid, Nil) {
  case down {
    process.ProcessDown(pid:, ..) -> Ok(pid)
    process.PortDown(..) -> Error(Nil)
  }
}
