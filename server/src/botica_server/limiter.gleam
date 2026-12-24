//// Freno a los envíos en masa: cada dirección tiene un balde de fichas que se rellena despacio.
//// Vive en memoria, en un actor; al reiniciar empieza de cero y ninguna dirección se escribe.

import gleam/dict.{type Dict}
import gleam/erlang/process.{type Name, type Subject}
import gleam/int
import gleam/otp/actor
import gleam/otp/supervision

pub type Rules {
  Rules(burst: Int, refill_seconds: Int)
}

/// Seis avisos seguidos y luego uno cada diez minutos.
pub const default_rules = Rules(burst: 6, refill_seconds: 600)

const max_addresses = 50_000

pub opaque type Message {
  Take(address: String, now: Int, reply: Subject(Bool))
}

type Bucket {
  Bucket(tokens: Int, since: Int)
}

type State {
  State(rules: Rules, buckets: Dict(String, Bucket))
}

pub fn supervised(name: Name(Message), rules: Rules) {
  supervision.worker(fn() { start(name, rules) })
}

pub fn start(
  name: Name(Message),
  rules: Rules,
) -> actor.StartResult(Subject(Message)) {
  actor.new(State(rules:, buckets: dict.new()))
  |> actor.on_message(handle)
  |> actor.named(name)
  |> actor.start
}

/// Pide permiso para un aviso más. `now` son segundos.
pub fn allow(name: Name(Message), address: String, now: Int) -> Bool {
  actor.call(process.named_subject(name), 1000, Take(address, now, _))
}

fn handle(state: State, message: Message) -> actor.Next(State, Message) {
  let Take(address:, now:, reply:) = message
  let buckets = case dict.size(state.buckets) >= max_addresses {
    True -> drop_full(state.buckets, state.rules, now)
    False -> state.buckets
  }
  let bucket = case dict.get(buckets, address) {
    Ok(bucket) -> refill(bucket, state.rules, now)
    Error(_) -> Bucket(tokens: state.rules.burst, since: now)
  }
  case bucket.tokens > 0 {
    True -> {
      process.send(reply, True)
      let bucket = Bucket(..bucket, tokens: bucket.tokens - 1)
      actor.continue(
        State(..state, buckets: dict.insert(buckets, address, bucket)),
      )
    }
    False -> {
      process.send(reply, False)
      actor.continue(
        State(..state, buckets: dict.insert(buckets, address, bucket)),
      )
    }
  }
}

fn refill(bucket: Bucket, rules: Rules, now: Int) -> Bucket {
  let earned = int.max(0, now - bucket.since) / rules.refill_seconds
  case bucket.tokens + earned >= rules.burst {
    True -> Bucket(tokens: rules.burst, since: now)
    False ->
      Bucket(
        tokens: bucket.tokens + earned,
        since: bucket.since + earned * rules.refill_seconds,
      )
  }
}

/// Un balde lleno no dice nada que un balde nuevo no diga: se puede olvidar.
fn drop_full(
  buckets: Dict(String, Bucket),
  rules: Rules,
  now: Int,
) -> Dict(String, Bucket) {
  dict.filter(buckets, fn(_, bucket) {
    refill(bucket, rules, now).tokens < rules.burst
  })
}
