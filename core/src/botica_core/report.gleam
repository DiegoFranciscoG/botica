//// Los avisos de la gente: qué se puede contar, cuándo se muestra y qué nunca se pide.

import botica_core/bulletin
import botica_core/day.{type Day}
import gleam/dynamic/decode.{type Decoder}
import gleam/int
import gleam/json.{type Json}

/// Un aviso cuenta durante tres semanas desde la visita.
pub const window_days = 21

/// Con menos de tres personas distintas no se publica qué dijeron.
pub const threshold = 3

/// Se puede contar una visita de hasta dos semanas atrás.
pub const max_age_days = 14

pub type Outcome {
  Missing
  Partial
  Found
}

pub type Report {
  Report(hospital: String, medicine: String, outcome: Outcome, visited_on: Day)
}

/// Lo que se publica de un hospital y una medicina.
pub type Tally {
  /// Todavía no hay suficientes personas; solo se dice cuántas faltan.
  Waiting(hospital: String, medicine: String, needed: Int)
  Confirmed(
    hospital: String,
    medicine: String,
    missing: Int,
    partial: Int,
    found: Int,
    last_visit: Day,
  )
}

pub type Rejection {
  UnknownHospital
  UnknownMedicine
  VisitInFuture
  VisitTooOld
}

pub fn outcome_to_string(outcome: Outcome) -> String {
  case outcome {
    Missing -> "missing"
    Partial -> "partial"
    Found -> "found"
  }
}

pub fn outcome_from_string(text: String) -> Result(Outcome, Nil) {
  case text {
    "missing" -> Ok(Missing)
    "partial" -> Ok(Partial)
    "found" -> Ok(Found)
    _ -> Error(Nil)
  }
}

/// La misma regla en los dos lados: la página avisa antes de enviar y el servidor vuelve a mirar.
pub fn check_visit(visited_on: Day, today: Day) -> Result(Day, Rejection) {
  case day.between(visited_on, today) {
    age if age < 0 -> Error(VisitInFuture)
    age if age > max_age_days -> Error(VisitTooOld)
    _ -> Ok(visited_on)
  }
}

pub fn explain(rejection: Rejection) -> String {
  case rejection {
    UnknownHospital -> "Ese hospital no está en la lista."
    UnknownMedicine -> "Esa medicina no está en la lista oficial."
    VisitInFuture -> "La visita no puede ser después de hoy."
    VisitTooOld ->
      "Solo cuentan visitas de las últimas dos semanas: lo de antes ya pudo cambiar."
  }
}

/// Junta los conteos en lo que se puede mostrar.
pub fn tally(
  hospital: String,
  medicine: String,
  missing: Int,
  partial: Int,
  found: Int,
  last_visit: Day,
) -> Tally {
  case missing + partial + found {
    people if people < threshold ->
      Waiting(hospital:, medicine:, needed: threshold - people)
    _ ->
      Confirmed(hospital:, medicine:, missing:, partial:, found:, last_visit:)
  }
}

/// "7 de 9 personas no la encontraron".
pub fn sentence(tally: Tally) -> String {
  case tally {
    Waiting(needed: 1, ..) ->
      "Falta 1 aviso más, de otra persona, para mostrar qué pasa."
    Waiting(needed:, ..) ->
      "Faltan "
      <> int.to_string(needed)
      <> " avisos más, de otras personas, para mostrar qué pasa."
    Confirmed(missing:, partial:, found:, ..) -> {
      let total = int.to_string(missing + partial + found)
      case missing >= found, missing + partial > found {
        True, _ if missing > 0 && missing >= partial ->
          int.to_string(missing)
          <> " de "
          <> total
          <> " personas no la encontraron."
        _, True ->
          int.to_string(missing + partial)
          <> " de "
          <> total
          <> " personas no recibieron todo."
        _, _ ->
          int.to_string(found)
          <> " de "
          <> total
          <> " personas sí la recibieron."
      }
    }
  }
}

pub fn report_to_json(report: Report) -> Json {
  json.object([
    #("hospital", json.string(report.hospital)),
    #("medicine", json.string(report.medicine)),
    #("outcome", json.string(outcome_to_string(report.outcome))),
    #("visited_on", json.string(day.to_iso(report.visited_on))),
  ])
}

pub fn report_decoder() -> Decoder(Report) {
  use hospital <- decode.field("hospital", decode.string)
  use medicine <- decode.field("medicine", decode.string)
  use outcome <- decode.field("outcome", outcome_decoder())
  use visited_on <- decode.field("visited_on", bulletin.day_decoder())
  decode.success(Report(hospital:, medicine:, outcome:, visited_on:))
}

fn outcome_decoder() -> Decoder(Outcome) {
  use text <- decode.then(decode.string)
  case outcome_from_string(text) {
    Ok(outcome) -> decode.success(outcome)
    Error(_) -> decode.failure(Missing, "Outcome")
  }
}

pub fn tally_to_json(tally: Tally) -> Json {
  case tally {
    Waiting(hospital:, medicine:, needed:) ->
      json.object([
        #("status", json.string("waiting")),
        #("hospital", json.string(hospital)),
        #("medicine", json.string(medicine)),
        #("needed", json.int(needed)),
      ])
    Confirmed(hospital:, medicine:, missing:, partial:, found:, last_visit:) ->
      json.object([
        #("status", json.string("confirmed")),
        #("hospital", json.string(hospital)),
        #("medicine", json.string(medicine)),
        #("missing", json.int(missing)),
        #("partial", json.int(partial)),
        #("found", json.int(found)),
        #("last_visit", json.string(day.to_iso(last_visit))),
      ])
  }
}

pub fn tally_decoder() -> Decoder(Tally) {
  use status <- decode.field("status", decode.string)
  use hospital <- decode.field("hospital", decode.string)
  use medicine <- decode.field("medicine", decode.string)
  case status {
    "waiting" -> {
      use needed <- decode.field("needed", decode.int)
      decode.success(Waiting(hospital:, medicine:, needed:))
    }
    "confirmed" -> {
      use missing <- decode.field("missing", decode.int)
      use partial <- decode.field("partial", decode.int)
      use found <- decode.field("found", decode.int)
      use last_visit <- decode.field("last_visit", bulletin.day_decoder())
      decode.success(Confirmed(
        hospital:,
        medicine:,
        missing:,
        partial:,
        found:,
        last_visit:,
      ))
    }
    _ -> decode.failure(Waiting(hospital:, medicine:, needed: 0), "Tally")
  }
}
