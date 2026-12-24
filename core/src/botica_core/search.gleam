//// Búsqueda tolerante: la gente escribe "losartan", "Losartán 50" o "acido folico".

import gleam/int
import gleam/list
import gleam/order
import gleam/string

/// Minúsculas, sin tildes ni signos.
pub fn plain(text: String) -> String {
  text
  |> string.lowercase
  |> string.to_graphemes
  |> list.map(plain_letter)
  |> string.concat
}

fn plain_letter(letter: String) -> String {
  case letter {
    "á" | "à" | "ä" -> "a"
    "é" | "è" | "ë" -> "e"
    "í" | "ì" | "ï" -> "i"
    "ó" | "ò" | "ö" -> "o"
    "ú" | "ù" | "ü" -> "u"
    "ñ" -> "n"
    "," | "." | "(" | ")" | "+" | "/" | "-" | ";" | ":" -> " "
    _ -> letter
  }
}

fn words(text: String) -> List(String) {
  plain(text) |> string.split(" ") |> list.filter(fn(w) { w != "" })
}

/// Los `limit` mejores resultados. Cada palabra escrita tiene que empezar alguna palabra del texto;
/// va primero lo que empieza igual que lo buscado y, a igualdad, lo que tiene más peso.
pub fn best(
  items: List(a),
  query: String,
  limit: Int,
  label: fn(a) -> String,
  weight: fn(a) -> Int,
) -> List(a) {
  case words(query) {
    [] -> []
    [first, ..] as wanted ->
      items
      |> list.filter_map(fn(item) {
        let have = words(label(item))
        let hit =
          list.all(wanted, fn(w) {
            list.any(have, fn(h) { string.starts_with(h, w) })
          })
        case hit, have {
          True, [start, ..] ->
            case string.starts_with(start, first) {
              True -> Ok(#(0, item))
              False -> Ok(#(1, item))
            }
          _, _ -> Error(Nil)
        }
      })
      |> list.sort(fn(a, b) {
        int.compare(a.0, b.0)
        |> order.break_tie(int.compare(weight(b.1), weight(a.1)))
        |> order.break_tie(string.compare(plain(label(a.1)), plain(label(b.1))))
      })
      |> list.take(limit)
      |> list.map(fn(pair) { pair.1 })
  }
}
