import botica_core/bulletin.{Province, Reading}
import botica_web/say
import gleam/list

pub fn numbers_test() {
  assert say.thousands(4_300_000) == "4.300.000"
  assert say.thousands(822) == "822"
  assert say.thousands(1005) == "1.005"
  assert say.percent(33.2) == "33"
  assert say.decimal(2.83) == "2,8"
  assert say.decimal(-0.51) == "−0,5"
}

pub fn lately_test() {
  assert say.lately(["2018-03", "2023-12", "2024-07", "2025-10", "2025-12"])
    == "julio de 2024; octubre y diciembre de 2025, y las de otros 2 meses desde marzo de 2018"
  assert say.lately(["2023-12", "2024-07", "2025-12"])
    == "julio de 2024; diciembre de 2025, y las de diciembre de 2023"
  assert say.lately(["2025-12"]) == "diciembre de 2025"
}

pub fn months_test() {
  assert say.month("2025-12") == "diciembre de 2025"
  assert say.short_month("2025-09") == "sep 2025"
  assert say.month("ayer") == "ayer"
}

fn provinces(values) {
  list.map(values, fn(pair: #(String, Float)) {
    Province(
      pair.0,
      pair.0,
      #(1, 1),
      #(1, 1),
      pair.1,
      0.0,
      "2026-06",
      "lupa-junio",
    )
  })
}

fn headline(values) {
  say.cabinet_headline(provinces(values), fn(p) { p.essential })
}

pub fn the_headline_follows_the_numbers_test() {
  assert headline([#("Loja", 45.0), #("Azuay", 33.0)])
    == "Ninguna provincia llega a la mitad."
  assert headline([#("Loja", 51.0), #("Azuay", 33.0)])
    == "Solo Loja pasa de la mitad."
  assert headline([#("Loja", 51.0), #("Napo", 60.0), #("Azuay", 33.0)])
    == "Solo Loja y Napo pasan de la mitad."
  assert headline(list.repeat(#("X", 80.0), 5))
    == "5 provincias pasan de la mitad."
}

pub fn jars_test() {
  assert say.jar(33.2) == "mueble/35.webp"
  assert say.jar(4.0) == "mueble/10.webp"
  assert say.jar(0.4) == "mueble/0.webp"
  assert say.jar(97.0) == "mueble/90.webp"
  assert say.jar(100.0) == "mueble/100.webp"
}

pub fn changes_test() {
  let from = fn(before, now) {
    say.change([Reading("2025-09", before), Reading("2025-12", now)])
  }
  assert from(61, 44) == "Bajó 17 puntos desde septiembre de 2025."
  assert from(43, 44) == "Subió 1 punto desde septiembre de 2025."
  assert from(44, 44) == "Igual que en septiembre de 2025."
  assert say.change([Reading("2025-12", 44)]) == ""
}
