//// Números y frases que salen de los datos.

import botica_core/bulletin.{type Province, type Reading}
import botica_core/day
import gleam/float
import gleam/int
import gleam/list
import gleam/result
import gleam/string

pub fn percent(value: Float) -> String {
  int.to_string(float.round(value))
}

/// 1234567 → "1.234.567"
pub fn thousands(number: Int) -> String {
  let text = int.to_string(number)
  case string.length(text) > 3 {
    True ->
      thousands(number / 1000)
      <> "."
      <> string.pad_start(int.to_string(number % 1000), 3, "0")
    False -> text
  }
}

/// 2.83 → "2,8"
pub fn decimal(value: Float) -> String {
  let tenths = float.round(value *. 10.0)
  let sign = case tenths < 0 {
    True -> "−"
    False -> ""
  }
  let tenths = int.absolute_value(tenths)
  sign <> int.to_string(tenths / 10) <> "," <> int.to_string(tenths % 10)
}

/// "2025-12" → "diciembre de 2025"
pub fn month(text: String) -> String {
  case string.split(text, "-") {
    [year, month, ..] ->
      case int.parse(month) {
        Ok(month) -> day.month_name(month) <> " de " <> year
        Error(_) -> text
      }
    _ -> text
  }
}

/// ["2024-07", "2025-01", "2025-04"] → "julio de 2024; enero y abril de 2025"
pub fn months(list: List(String)) -> String {
  list.chunk(list, string.slice(_, 0, 4))
  |> list.map(fn(year) {
    let names =
      list.filter_map(year, fn(text) {
        string.slice(text, 5, 2) |> int.parse |> result.map(day.month_name)
      })
    let of_year = list.first(year) |> result.unwrap("") |> string.slice(0, 4)
    join(names) <> " de " <> of_year
  })
  |> string.join("; ")
}

/// Los meses de los dos últimos años de la lista, y cuántos hay antes: son más de veinte.
pub fn lately(list: List(String)) -> String {
  let years = list.map(list, string.slice(_, 0, 4)) |> list.unique
  let recent = list.drop(years, int.max(0, list.length(years) - 2))
  let #(new, old) =
    list.partition(list, fn(m) { list.contains(recent, string.slice(m, 0, 4)) })
  months(new)
  <> case old {
    [] -> ""
    [only] -> ", y las de " <> month(only)
    [first, ..] ->
      ", y las de otros "
      <> int.to_string(list.length(old))
      <> " meses desde "
      <> month(first)
  }
}

/// "2025-12" → "dic 2025"
pub fn short_month(text: String) -> String {
  day.parse(text <> "-01")
  |> result.map(day.to_short_spanish)
  |> result.unwrap(text)
}

pub fn join(names: List(String)) -> String {
  case list.reverse(names) {
    [] -> ""
    [only] -> only
    [last, ..rest] -> string.join(list.reverse(rest), ", ") <> " y " <> last
  }
}

/// El titular del mueble sale de los números, no está escrito a mano.
pub fn cabinet_headline(
  provinces: List(Province),
  value: fn(Province) -> Float,
) {
  let over = list.filter(provinces, fn(p) { value(p) >=. 50.0 })
  case over {
    [] -> "Ninguna provincia llega a la mitad."
    [_] | [_, _] | [_, _, _] ->
      "Solo "
      <> join(list.map(over, fn(p) { p.name }))
      <> case over {
        [_] -> " pasa de la mitad."
        _ -> " pasan de la mitad."
      }
    _ -> int.to_string(list.length(over)) <> " provincias pasan de la mitad."
  }
}

/// Qué frasco dibujar: hay uno cada cinco puntos, menos en los extremos.
pub fn jar(percent: Float) -> String {
  let step = float.round(percent /. 5.0) * 5
  let step = case step {
    5 -> 10
    95 -> 90
    _ -> int.clamp(step, 0, 100)
  }
  "mueble/" <> int.to_string(step) <> ".webp"
}

pub fn change(readings: List(Reading)) -> String {
  case list.reverse(readings) {
    [now, before, ..] -> {
      let gap = now.percent - before.percent
      let points = case int.absolute_value(gap) {
        1 -> "1 punto"
        many -> int.to_string(many) <> " puntos"
      }
      case gap {
        0 -> "Igual que en " <> month(before.month) <> "."
        _ if gap < 0 ->
          "Bajó " <> points <> " desde " <> month(before.month) <> "."
        _ -> "Subió " <> points <> " desde " <> month(before.month) <> "."
      }
    }
    _ -> ""
  }
}
