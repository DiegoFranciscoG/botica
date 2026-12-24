import botica_core/day
import gleam/int
import gleam/list

fn at(text) {
  let assert Ok(day) = day.parse(text)
  day
}

pub fn known_days_test() {
  assert day.to_number(at("1970-01-01")) == 0
  assert day.to_number(at("2000-03-01")) == 11_017
  assert day.to_number(at("2026-12-24")) == 20_811
}

pub fn there_and_back_test() {
  // Cada día entre 1995 y 2045, con sus años bisiestos.
  int.range(from: 9131, to: 27_394, with: Nil, run: fn(_, number) {
    let value = day.from_number(number)
    assert day.parse(day.to_iso(value)) == Ok(value)
    Nil
  })
}

pub fn dates_that_do_not_exist_test() {
  [
    "2026-02-29", "2026-13-01", "2026-00-10", "2026-1-1", "24-12-2026", "hoy",
    "", "2026-12-24T00:00", "2100-02-29",
  ]
  |> list.each(fn(text) {
    assert day.parse(text) == Error(Nil)
  })
  assert day.parse("2028-02-29") |> is_ok
}

fn is_ok(result) {
  case result {
    Ok(_) -> True
    Error(_) -> False
  }
}

pub fn words_test() {
  assert day.to_spanish(at("2026-11-08")) == "8 de noviembre de 2026"
  assert day.to_short_spanish(at("2026-11-08")) == "nov 2026"
  assert day.between(at("2026-12-20"), at("2026-12-24")) == 4
  assert day.add(at("2026-12-24"), 10) == at("2027-01-03")
}

pub fn durations_test() {
  assert list.map([0, 1, 12, 95, 400, 730, 900, -12], day.duration)
    == [
      "hoy", "1 día", "12 días", "3 meses", "13 meses", "2 años",
      "2 años y medio", "12 días",
    ]
}
