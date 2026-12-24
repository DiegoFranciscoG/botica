//// Fechas de calendario, sin horas ni zonas. El cálculo es el mismo en el servidor (Erlang) y en
//// la página (JavaScript), así que un aviso vale los mismos días en los dos lados.

import gleam/int
import gleam/order.{type Order}
import gleam/result
import gleam/string

/// Días contados desde el 1 de enero de 1970.
pub opaque type Day {
  Day(number: Int)
}

pub fn from_number(number: Int) -> Day {
  Day(number)
}

pub fn to_number(day: Day) -> Int {
  day.number
}

pub fn add(day: Day, days: Int) -> Day {
  Day(day.number + days)
}

/// Días que van de `from` a `to`. Es negativo si `to` es anterior.
pub fn between(from: Day, to: Day) -> Int {
  to.number - from.number
}

pub fn compare(a: Day, b: Day) -> Order {
  int.compare(a.number, b.number)
}

/// Lee "2026-02-28". Rechaza fechas que no existen, como el 30 de febrero.
pub fn parse(text: String) -> Result(Day, Nil) {
  case string.split(text, "-") {
    [y, m, d] -> {
      use <- guard_length(y, 4)
      use <- guard_length(m, 2)
      use <- guard_length(d, 2)
      use year <- result.try(int.parse(y))
      use month <- result.try(int.parse(m))
      use date <- result.try(int.parse(d))
      let day = from_calendar(year, month, date)
      case to_calendar(day) == #(year, month, date) {
        True -> Ok(day)
        False -> Error(Nil)
      }
    }
    _ -> Error(Nil)
  }
}

fn guard_length(
  text: String,
  length: Int,
  next: fn() -> Result(a, Nil),
) -> Result(a, Nil) {
  case string.length(text) == length {
    True -> next()
    False -> Error(Nil)
  }
}

pub fn to_iso(day: Day) -> String {
  let #(year, month, date) = to_calendar(day)
  pad(year, 4) <> "-" <> pad(month, 2) <> "-" <> pad(date, 2)
}

fn pad(number: Int, width: Int) -> String {
  string.pad_start(int.to_string(number), width, "0")
}

/// "8 de noviembre de 2026".
pub fn to_spanish(day: Day) -> String {
  let #(year, month, date) = to_calendar(day)
  int.to_string(date)
  <> " de "
  <> month_name(month)
  <> " de "
  <> int.to_string(year)
}

/// "nov 2026", para tablas y espacios cortos.
pub fn to_short_spanish(day: Day) -> String {
  let #(year, month, _) = to_calendar(day)
  string.slice(month_name(month), 0, 3) <> " " <> int.to_string(year)
}

pub fn month_name(month: Int) -> String {
  case month {
    1 -> "enero"
    2 -> "febrero"
    3 -> "marzo"
    4 -> "abril"
    5 -> "mayo"
    6 -> "junio"
    7 -> "julio"
    8 -> "agosto"
    9 -> "septiembre"
    10 -> "octubre"
    11 -> "noviembre"
    _ -> "diciembre"
  }
}

/// Cuánto tiempo son tantos días, dicho como lo diría una persona.
pub fn duration(days: Int) -> String {
  case days {
    _ if days < 0 -> duration(-days)
    0 -> "hoy"
    1 -> "1 día"
    _ if days < 60 -> int.to_string(days) <> " días"
    _ if days < 700 -> int.to_string({ days + 15 } / 30) <> " meses"
    _ -> {
      let halves = { days + 91 } / 182
      case halves % 2 {
        0 -> int.to_string(halves / 2) <> " años"
        _ -> int.to_string(halves / 2) <> " años y medio"
      }
    }
  }
}

// Conversión de Howard Hinnant entre calendario gregoriano y número de día, para años positivos.

fn from_calendar(year: Int, month: Int, date: Int) -> Day {
  let y = case month <= 2 {
    True -> year - 1
    False -> year
  }
  let era = y / 400
  let year_of_era = y - era * 400
  let shifted = { month + 9 } % 12
  let day_of_year = { 153 * shifted + 2 } / 5 + date - 1
  let day_of_era =
    year_of_era * 365 + year_of_era / 4 - year_of_era / 100 + day_of_year
  Day(era * 146_097 + day_of_era - 719_468)
}

pub fn to_calendar(day: Day) -> #(Int, Int, Int) {
  let z = day.number + 719_468
  let era = z / 146_097
  let day_of_era = z - era * 146_097
  let year_of_era =
    {
      day_of_era
      - day_of_era
      / 1460
      + day_of_era
      / 36_524
      - day_of_era
      / 146_096
    }
    / 365
  let day_of_year =
    day_of_era - { 365 * year_of_era + year_of_era / 4 - year_of_era / 100 }
  let shifted = { 5 * day_of_year + 2 } / 153
  let date = day_of_year - { 153 * shifted + 2 } / 5 + 1
  let month = case shifted < 10 {
    True -> shifted + 3
    False -> shifted - 9
  }
  let year = year_of_era + era * 400
  case month <= 2 {
    True -> #(year + 1, month, date)
    False -> #(year, month, date)
  }
}
