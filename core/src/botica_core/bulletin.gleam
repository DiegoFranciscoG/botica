//// El boletín: lo que arma `forecast/` y leen el servidor y la página.

import botica_core/day.{type Day}
import gleam/dict.{type Dict}
import gleam/dynamic/decode.{type Decoder}
import gleam/int
import gleam/list
import gleam/option.{type Option, None}
import gleam/string

/// `Base` es el que viene en el repositorio: catálogos y cifras oficiales, sin compras todavía.
pub type Kind {
  Base
  Real
}

pub type Index {
  Index(
    kind: Kind,
    generated_on: Day,
    /// Última vez que se miró si la fuente traía algo nuevo.
    checked_on: Day,
    purchases_to: Option(Day),
    /// Meses ("2025-04") en que la fuente no trae ninguna orden de catálogo.
    gaps: List(String),
    /// Quién compra para toda la red del Ministerio de Salud: su matriz y la empresa pública AIL E.P.
    central: Option(String),
    company: Option(String),
    horizon_days: Int,
    provinces: List(Province),
    hospitals: List(Hospital),
    medicines: List(Medicine),
    /// Nombres de medicina sin concentración, por su identificador.
    generics: Dict(String, String),
    /// Las compras más nuevas, una por entidad.
    recent: List(Bought),
    sources: List(Source),
    model: Option(Model),
    /// Cuántos renglones se leyeron y qué pasó con ellos.
    reading: Dict(String, Int),
  )
}

pub type Province {
  Province(
    id: String,
    name: String,
    /// Casillero en el mueble ancho (6 × 4) y en el alto (4 × 6): columna y fila.
    wide: #(Int, Int),
    tall: #(Int, Int),
    essential: Float,
    vital: Float,
    month: String,
    source: String,
  )
}

pub type Hospital {
  Hospital(
    id: String,
    name: String,
    city: String,
    province: String,
    network: String,
    source: String,
    readings: List(Reading),
    late: Int,
    tracked: Int,
    /// Su último contrato de medicinas, estén o no en la lista.
    last_on: Option(Day),
    habit: Habit,
    /// Cuántas de las que compraba compró después el Ministerio.
    covered: Int,
    /// Contratos de medicinas del último año que no dicen de cuál, y la fecha del último.
    unnamed: Int,
    unnamed_on: Option(Day),
  )
}

/// Si lo que compraba antes todavía sirve para decir qué le toca comprar ahora.
pub type Habit {
  Holds
  /// Hace más de seis meses que no firma ningún contrato de medicinas.
  Quiet
  /// Tampoco firma contratos propios, pero se sabe qué compró el Ministerio para su red.
  Central
  /// Más de la mitad de lo que compraba seguido se atrasó a la vez: `overdue` de `usual`.
  Changed(overdue: Int, usual: Int)
}

pub type Bought {
  Bought(
    hospital: String,
    medicine: String,
    bought_on: Day,
    units: Option(Int),
    process: String,
  )
}

pub type Reading {
  Reading(month: String, percent: Int)
}

pub type Medicine {
  Medicine(
    id: String,
    name: String,
    form: String,
    strength: String,
    tracked: Int,
    /// El nombre sin forma ni concentración, como lo escriben muchos contratos.
    generic: String,
  )
}

pub type Source {
  Source(
    id: String,
    title: String,
    publisher: String,
    published_on: String,
    url: String,
  )
}

pub type Model {
  Model(
    published: Bool,
    reasons: List(String),
    test_from: String,
    test_to: String,
    cases: Int,
    hospitals: Int,
    base_rate: Float,
    brier_model: Float,
    brier_rule: Float,
    skill: Float,
    skill_low: Float,
    skill_high: Float,
    calibration_error: Float,
    calibration: List(Bin),
  )
}

pub type Bin {
  Bin(from: Float, to: Float, cases: Int, said: Float, happened: Float)
}

/// Una medicina en un hospital (o al revés, según el archivo): qué se compró y qué se espera.
pub type Entry {
  Entry(
    id: String,
    last_on: Day,
    /// Vacío cuando el contrato no detalla la cantidad: anota "1" por un lote completo.
    units: Option(Int),
    /// Número del proceso en el SERCOP.
    process: String,
    purchases: Int,
    /// Con menos de tres compras no se sabe cada cuánto repite ni cuándo toca.
    every_days: Option(Int),
    due_on: Option(Day),
    late: Bool,
    /// De cada 100 casos parecidos, cuántos siguieron sin compra. Solo si el modelo pasó la prueba.
    risk: Option(Int),
    /// El contrato nombra la medicina y no su concentración. En el archivo de un hospital, `id` es
    /// entonces el de `generics`; en el de una medicina, el del hospital, como siempre.
    unclear: Bool,
    /// Lo que compró el Ministerio de esta medicina después de la última compra del hospital.
    central: Option(Supply),
  )
}

/// Una compra para toda la red del Ministerio. No dice a qué hospital llegó.
pub type Supply {
  Supply(
    on: Day,
    units: Option(Int),
    process: String,
    /// El de `generics` si el contrato no dice la concentración.
    medicine: String,
    by: Buyer,
  )
}

pub type Buyer {
  Ministry
  /// AIL E.P., la empresa pública creada en mayo de 2026 para abastecer a la red.
  Company
}

pub fn index_decoder() -> Decoder(Index) {
  use kind <- decode.field("kind", kind_decoder())
  use generated_on <- decode.field("generated_on", day_decoder())
  use checked_on <- decode.field("checked_on", day_decoder())
  use purchases_to <- decode.field(
    "purchases_to",
    decode.optional(day_decoder()),
  )
  use gaps <- decode.optional_field("gaps", [], decode.list(decode.string))
  use central <- decode.optional_field(
    "central",
    None,
    decode.optional(decode.at(["hospital"], decode.string)),
  )
  use company <- decode.optional_field(
    "central",
    None,
    decode.optional(decode.optionally_at(
      ["company"],
      None,
      decode.optional(decode.string),
    ))
      |> decode.map(option.flatten),
  )
  use horizon_days <- decode.field("horizon_days", decode.int)
  use provinces <- decode.field("provinces", decode.list(province_decoder()))
  use hospitals <- decode.field("hospitals", decode.list(hospital_decoder()))
  use medicines <- decode.field("medicines", decode.list(medicine_decoder()))
  use generics <- decode.optional_field(
    "generics",
    [],
    decode.list({
      use id <- decode.field("id", decode.string)
      use name <- decode.field("name", decode.string)
      decode.success(#(id, name))
    }),
  )
  use recent <- decode.field("recent", decode.list(bought_decoder()))
  use sources <- decode.field("sources", decode.list(source_decoder()))
  use model <- decode.field("model", decode.optional(model_decoder()))
  use reading <- decode.field("reading", decode.dict(decode.string, decode.int))
  decode.success(Index(
    kind:,
    generated_on:,
    checked_on:,
    purchases_to:,
    gaps:,
    central:,
    company:,
    horizon_days:,
    provinces:,
    hospitals:,
    medicines:,
    generics: dict.from_list(generics),
    recent:,
    sources:,
    model:,
    reading:,
  ))
}

fn bought_decoder() -> Decoder(Bought) {
  use hospital <- decode.field("hospital", decode.string)
  use medicine <- decode.field("medicine", decode.string)
  use bought_on <- decode.field("bought_on", day_decoder())
  use units <- decode.field("units", decode.optional(decode.int))
  use process <- decode.field("process", decode.string)
  decode.success(Bought(hospital:, medicine:, bought_on:, units:, process:))
}

fn kind_decoder() -> Decoder(Kind) {
  use text <- decode.then(decode.string)
  case text {
    "real" -> decode.success(Real)
    "base" -> decode.success(Base)
    _ -> decode.failure(Base, "Kind")
  }
}

pub fn day_decoder() -> Decoder(Day) {
  use text <- decode.then(decode.string)
  case day.parse(text) {
    Ok(value) -> decode.success(value)
    Error(_) -> decode.failure(day.from_number(0), "Day")
  }
}

fn number_decoder() -> Decoder(Float) {
  decode.one_of(decode.float, [decode.map(decode.int, int.to_float)])
}

fn pair_decoder() -> Decoder(#(Int, Int)) {
  use column <- decode.field(0, decode.int)
  use row <- decode.field(1, decode.int)
  decode.success(#(column, row))
}

fn province_decoder() -> Decoder(Province) {
  use id <- decode.field("id", decode.string)
  use name <- decode.field("name", decode.string)
  use wide <- decode.field("wide", pair_decoder())
  use tall <- decode.field("tall", pair_decoder())
  use essential <- decode.field("essential", number_decoder())
  use vital <- decode.field("vital", number_decoder())
  use month <- decode.field("month", decode.string)
  use source <- decode.field("source", decode.string)
  decode.success(Province(
    id:,
    name:,
    wide:,
    tall:,
    essential:,
    vital:,
    month:,
    source:,
  ))
}

fn hospital_decoder() -> Decoder(Hospital) {
  use id <- decode.field("id", decode.string)
  use name <- decode.field("name", decode.string)
  use city <- decode.field("city", decode.string)
  use province <- decode.field("province", decode.string)
  use network <- decode.field("network", decode.string)
  use source <- decode.field("source", decode.string)
  use readings <- decode.field("readings", decode.list(reading_decoder()))
  use late <- decode.field("late", decode.int)
  use tracked <- decode.field("tracked", decode.int)
  use last_on <- decode.optional_field(
    "last_on",
    None,
    decode.optional(day_decoder()),
  )
  use habit <- decode.optional_field("habit", "holds", decode.string)
  use overdue <- decode.optional_field("overdue", 0, decode.int)
  use usual <- decode.optional_field("usual", 0, decode.int)
  use covered <- decode.optional_field("covered", 0, decode.int)
  use unnamed <- decode.optional_field("unnamed", 0, decode.int)
  use unnamed_on <- decode.optional_field(
    "unnamed_on",
    None,
    decode.optional(day_decoder()),
  )
  decode.success(Hospital(
    id:,
    name:,
    city:,
    province:,
    network:,
    source:,
    readings:,
    late:,
    tracked:,
    last_on:,
    habit: case habit {
      "quiet" -> Quiet
      "central" -> Central
      "changed" -> Changed(overdue:, usual:)
      _ -> Holds
    },
    covered:,
    unnamed:,
    unnamed_on:,
  ))
}

fn reading_decoder() -> Decoder(Reading) {
  use month <- decode.field("month", decode.string)
  use percent <- decode.field("percent", decode.int)
  decode.success(Reading(month:, percent:))
}

fn medicine_decoder() -> Decoder(Medicine) {
  use id <- decode.field("id", decode.string)
  use name <- decode.field("name", decode.string)
  use form <- decode.field("form", decode.string)
  use strength <- decode.field("strength", decode.string)
  use tracked <- decode.field("tracked", decode.int)
  use generic <- decode.optional_field("generic", "", decode.string)
  decode.success(Medicine(id:, name:, form:, strength:, tracked:, generic:))
}

fn source_decoder() -> Decoder(Source) {
  use id <- decode.field("id", decode.string)
  use title <- decode.field("title", decode.string)
  use publisher <- decode.field("publisher", decode.string)
  use published_on <- decode.field("published_on", decode.string)
  use url <- decode.field("url", decode.string)
  decode.success(Source(id:, title:, publisher:, published_on:, url:))
}

fn model_decoder() -> Decoder(Model) {
  use published <- decode.field("published", decode.bool)
  use reasons <- decode.field("reasons", decode.list(decode.string))
  use test_from <- decode.field("test_from", decode.string)
  use test_to <- decode.field("test_to", decode.string)
  use cases <- decode.field("cases", decode.int)
  use hospitals <- decode.field("hospitals", decode.int)
  use base_rate <- decode.field("base_rate", number_decoder())
  use brier_model <- decode.field("brier_model", number_decoder())
  use brier_rule <- decode.field("brier_rule", number_decoder())
  use skill <- decode.field("skill", number_decoder())
  use skill_low <- decode.field("skill_low", number_decoder())
  use skill_high <- decode.field("skill_high", number_decoder())
  use calibration_error <- decode.field("calibration_error", number_decoder())
  use calibration <- decode.field("calibration", decode.list(bin_decoder()))
  decode.success(Model(
    published:,
    reasons:,
    test_from:,
    test_to:,
    cases:,
    hospitals:,
    base_rate:,
    brier_model:,
    brier_rule:,
    skill:,
    skill_low:,
    skill_high:,
    calibration_error:,
    calibration:,
  ))
}

fn bin_decoder() -> Decoder(Bin) {
  use from <- decode.field("from", number_decoder())
  use to <- decode.field("to", number_decoder())
  use cases <- decode.field("cases", decode.int)
  use said <- decode.field("said", number_decoder())
  use happened <- decode.field("happened", number_decoder())
  decode.success(Bin(from:, to:, cases:, said:, happened:))
}

pub fn entries_decoder() -> Decoder(List(Entry)) {
  decode.list({
    use id <- decode.field("id", decode.string)
    use last_on <- decode.field("last_on", day_decoder())
    use units <- decode.field("units", decode.optional(decode.int))
    use process <- decode.field("process", decode.string)
    use purchases <- decode.field("purchases", decode.int)
    use every_days <- decode.field("every_days", decode.optional(decode.int))
    use due_on <- decode.field("due_on", decode.optional(day_decoder()))
    use late <- decode.field("late", decode.bool)
    use risk <- decode.field("risk", decode.optional(decode.int))
    use unclear <- decode.optional_field("unclear", False, decode.bool)
    use central <- decode.optional_field(
      "central",
      None,
      decode.optional(supply_decoder()),
    )
    decode.success(Entry(
      id:,
      last_on:,
      units:,
      process:,
      purchases:,
      every_days:,
      due_on:,
      late:,
      risk:,
      unclear:,
      central:,
    ))
  })
}

fn supply_decoder() -> Decoder(Supply) {
  use on <- decode.field("on", day_decoder())
  use units <- decode.field("units", decode.optional(decode.int))
  use process <- decode.field("process", decode.string)
  use medicine <- decode.field("medicine", decode.string)
  use company <- decode.optional_field("company", False, decode.bool)
  let by = case company {
    True -> Company
    False -> Ministry
  }
  decode.success(Supply(on:, units:, process:, medicine:, by:))
}

pub fn find_hospital(index: Index, id: String) -> Result(Hospital, Nil) {
  list.find(index.hospitals, fn(h) { h.id == id })
}

pub fn find_medicine(index: Index, id: String) -> Result(Medicine, Nil) {
  list.find(index.medicines, fn(m) { m.id == id })
}

pub fn find_province(index: Index, id: String) -> Result(Province, Nil) {
  list.find(index.provinces, fn(p) { p.id == id })
}

pub fn find_source(index: Index, id: String) -> Result(Source, Nil) {
  list.find(index.sources, fn(s) { s.id == id })
}

/// "Losartán 50 mg", o "Clotrimazol 1 %, semisólido cutáneo" cuando la forma no es la de siempre.
pub fn medicine_label(medicine: Medicine) -> String {
  let label = medicine.name <> " " <> medicine.strength
  case medicine.form {
    "Sólido oral" -> label
    form -> label <> ", " <> plain_form(form)
  }
}

/// La forma farmacéutica en palabras de la calle.
pub fn plain_form(form: String) -> String {
  case form {
    "Sólido oral" | "Sólido oral (tableta ranurada)" -> "tabletas o cápsulas"
    "Sólido oral (cápsula blanda)" -> "cápsulas blandas"
    "Sólido oral (dispersable)" -> "tabletas para disolver en agua"
    "Sólido oral (sublingual)" -> "tabletas para poner bajo la lengua"
    "Sólido oral (liberación prolongada)"
    | "Sólido oral (liberación controlada)" -> "tabletas de liberación lenta"
    "Sólido oral (polvo)" | "Sólido oral (gránulos)" -> "polvo para tomar"
    "Líquido oral" -> "jarabe o gotas"
    "Líquido oral (solución bucal)" -> "enjuague bucal"
    "Líquido parenteral"
    | "Sólido parenteral"
    | "Líquido parenteral / Sólido parenteral" -> "inyectable"
    "Sólido parenteral (implante subdérmico)" -> "implante bajo la piel"
    "Líquido para inhalación" | "Sólido para inhalación" -> "inhalador"
    "Líquido para nebulización" -> "para nebulizar"
    "Líquido intratraqueal" -> "por el tubo de respiración"
    "Semisólido cutáneo" | "Semisólido cutáneo / Líquido cutáneo" ->
      "crema o ungüento"
    "Líquido cutáneo" -> "loción para la piel"
    "Líquido cutáneo (champú)" -> "champú"
    "Sólido cutáneo (parche transdérmico)" -> "parche"
    "Líquido oftálmico" -> "gotas para los ojos"
    "Semisólido oftálmico" -> "ungüento para los ojos"
    "Sólido vaginal" -> "óvulos o tabletas vaginales"
    "Semisólido vaginal" -> "crema vaginal"
    "Sólido rectal" -> "supositorios"
    other -> string.lowercase(other)
  }
}
