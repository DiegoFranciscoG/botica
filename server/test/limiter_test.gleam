import botica_server/limiter.{Rules}
import gleam/erlang/process
import gleam/list

fn start(rules) {
  let name = process.new_name("limiter_test")
  let assert Ok(_) = limiter.start(name, rules)
  name
}

pub fn burst_then_wait_test() {
  let name = start(Rules(burst: 3, refill_seconds: 600))
  let tries =
    list.map([1, 2, 3, 4], fn(_) { limiter.allow(name, "10.0.0.1", 1000) })
  assert tries == [True, True, True, False]
  assert limiter.allow(name, "10.0.0.1", 1599) == False
  assert limiter.allow(name, "10.0.0.1", 1600) == True
  assert limiter.allow(name, "10.0.0.1", 1601) == False
}

pub fn each_address_has_its_own_bucket_test() {
  let name = start(Rules(burst: 1, refill_seconds: 600))
  assert limiter.allow(name, "10.0.0.1", 0)
  assert !limiter.allow(name, "10.0.0.1", 0)
  assert limiter.allow(name, "10.0.0.2", 0)
}

pub fn refill_never_passes_the_burst_test() {
  let name = start(Rules(burst: 2, refill_seconds: 10))
  assert limiter.allow(name, "a", 0)
  let tries = list.map([1, 2, 3], fn(_) { limiter.allow(name, "a", 100_000) })
  assert tries == [True, True, False]
}
