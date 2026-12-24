import botica_core/bulletin.{Company, Entry, Medicine, Ministry, Supply}
import botica_core/day
import gleam/dict
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/string

fn medicine(form) {
  Medicine("id", "Paracetamol", form, "500 mg", 0, "paracetamol")
}

pub fn labels_test() {
  assert bulletin.medicine_label(medicine("Sólido oral"))
    == "Paracetamol 500 mg"
  assert bulletin.medicine_label(medicine("Líquido oral"))
    == "Paracetamol 500 mg, jarabe o gotas"
  assert bulletin.plain_form("Gas medicinal") == "gas medicinal"
}

pub fn entries_test() {
  let assert Ok(on) = day.parse("2026-01-31")
  let assert Ok(due) = day.parse("2026-05-01")
  let text =
    "[{\"id\":\"a\",\"last_on\":\"2026-01-31\",\"units\":900,\"process\":\"CE-1\",\"purchases\":4,\"every_days\":90,\"due_on\":\"2026-05-01\",\"late\":true,\"risk\":62},
      {\"id\":\"b\",\"last_on\":\"2026-01-31\",\"units\":null,\"process\":\"SIE-2\",\"purchases\":2,\"every_days\":null,\"due_on\":null,\"late\":false,\"risk\":null,\"unclear\":true}]"
  assert json.parse(text, bulletin.entries_decoder())
    == Ok([
      Entry(
        "a",
        on,
        Some(900),
        "CE-1",
        4,
        Some(90),
        Some(due),
        True,
        Some(62),
        False,
        None,
      ),
      Entry("b", on, None, "SIE-2", 2, None, None, False, None, True, None),
    ])
}

pub fn what_the_ministry_bought_test() {
  let assert Ok(on) = day.parse("2026-02-12")
  let text =
    "[{\"id\":\"a\",\"last_on\":\"2025-01-31\",\"units\":900,\"process\":\"CE-1\",\"purchases\":4,\"every_days\":90,\"due_on\":null,\"late\":false,\"risk\":null,\"unclear\":false,
      \"central\":{\"on\":\"2026-02-12\",\"units\":1200000,\"process\":\"CE-9\",\"medicine\":\"a\"}}]"
  let assert Ok([entry]) = json.parse(text, bulletin.entries_decoder())
  assert entry.central
    == Some(Supply(on, Some(1_200_000), "CE-9", "a", Ministry))
  let text =
    string.replace(
      text,
      "\"medicine\":\"a\"",
      "\"medicine\":\"a\",\"company\":true",
    )
  let assert Ok([entry]) = json.parse(text, bulletin.entries_decoder())
  assert entry.central
    == Some(Supply(on, Some(1_200_000), "CE-9", "a", Company))
}

pub fn broken_entries_test() {
  let assert Error(_) =
    json.parse("[{\"id\":\"a\"}]", bulletin.entries_decoder())
  let assert Error(_) = json.parse("{}", bulletin.index_decoder())
}

fn real() -> json.Json {
  let share = json.float
  json.object([
    #("kind", json.string("real")),
    #("generated_on", json.string("2026-12-24")),
    #("checked_on", json.string("2026-12-28")),
    #("purchases_to", json.string("2026-11-08")),
    #("horizon_days", json.int(90)),
    #(
      "provinces",
      json.preprocessed_array([
        json.object([
          #("id", json.string("azuay")),
          #("name", json.string("Azuay")),
          #("wide", json.array([4, 4], json.int)),
          #("tall", json.array([3, 6], json.int)),
          #("essential", share(33.2)),
          // Un porcentaje redondo llega como entero.
          #("vital", json.int(30)),
          #("month", json.string("2026-06")),
          #("source", json.string("prensa")),
        ]),
      ]),
    ),
    #(
      "hospitals",
      json.preprocessed_array([
        json.object([
          #("id", json.string("h")),
          #("name", json.string("Hospital de Prueba")),
          #("city", json.string("Cuenca")),
          #("province", json.string("azuay")),
          #("network", json.string("MSP")),
          #("source", json.string("prensa")),
          #(
            "readings",
            json.preprocessed_array([
              json.object([
                #("month", json.string("2025-12")),
                #("percent", json.int(44)),
              ]),
            ]),
          ),
          #("late", json.int(1)),
          #("tracked", json.int(3)),
        ]),
      ]),
    ),
    #(
      "medicines",
      json.preprocessed_array([
        json.object([
          #("id", json.string("m")),
          #("name", json.string("Losartán")),
          #("form", json.string("Sólido oral")),
          #("strength", json.string("50 mg")),
          #("tracked", json.int(3)),
        ]),
      ]),
    ),
    #(
      "recent",
      json.preprocessed_array([
        json.object([
          #("hospital", json.string("h")),
          #("medicine", json.string("m")),
          #("bought_on", json.string("2026-11-08")),
          #("units", json.int(900)),
          #("process", json.string("CE-1")),
        ]),
      ]),
    ),
    #(
      "sources",
      json.preprocessed_array([
        json.object([
          #("id", json.string("prensa")),
          #("title", json.string("Una nota")),
          #("publisher", json.string("Un diario")),
          #("published_on", json.string("2026-02-03")),
          #("url", json.string("https://ejemplo.ec/nota")),
        ]),
      ]),
    ),
    #(
      "model",
      json.object([
        #("published", json.bool(True)),
        #("reasons", json.array([], json.string)),
        #("test_from", json.string("2024-03-31")),
        #("test_to", json.string("2026-06-30")),
        #("cases", json.int(10)),
        #("hospitals", json.int(2)),
        #("base_rate", share(0.6)),
        #("brier_model", share(0.2)),
        #("brier_rule", share(0.21)),
        #("skill", share(0.05)),
        #("skill_low", share(0.01)),
        #("skill_high", share(0.08)),
        #("calibration_error", share(0.02)),
        #(
          "calibration",
          json.preprocessed_array([
            json.object([
              #("from", json.int(0)),
              #("to", share(0.2)),
              #("cases", json.int(4)),
              #("said", share(0.1)),
              #("happened", share(0.15)),
            ]),
          ]),
        ),
      ]),
    ),
    #(
      "reading",
      json.object([#("items", json.int(20)), #("kept", json.int(9))]),
    ),
  ])
}

pub fn index_test() {
  let assert Ok(index) =
    json.parse(json.to_string(real()), bulletin.index_decoder())
  assert index.kind == bulletin.Real
  let assert Ok(province) = bulletin.find_province(index, "azuay")
  assert province.vital == 30.0 && province.wide == #(4, 4)
  let assert Ok(hospital) = bulletin.find_hospital(index, "h")
  assert hospital.readings == [bulletin.Reading("2025-12", 44)]
  let assert Ok(medicine) = bulletin.find_medicine(index, "m")
  assert bulletin.medicine_label(medicine) == "Losartán 50 mg"
  let assert Ok(source) = bulletin.find_source(index, "prensa")
  assert source.publisher == "Un diario"
  let assert Some(model) = index.model
  assert model.published
  assert dict.get(index.reading, "kept") == Ok(9)
  let assert Some(newest) = index.purchases_to
  assert index.recent == [bulletin.Bought("h", "m", newest, Some(900), "CE-1")]
  assert bulletin.find_hospital(index, "otro") == Error(Nil)
}

pub fn every_form_has_a_plain_name_test() {
  [
    #("Sólido oral (sublingual)", "tabletas para poner bajo la lengua"),
    #("Sólido oral (gránulos)", "polvo para tomar"),
    #("Líquido para inhalación", "inhalador"),
    #("Líquido parenteral / Sólido parenteral", "inyectable"),
    #("Líquido oftálmico", "gotas para los ojos"),
    #("Sólido rectal", "supositorios"),
  ]
  |> list.each(fn(pair) {
    assert bulletin.plain_form(pair.0) == pair.1
  })
}
