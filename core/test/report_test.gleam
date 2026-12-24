import botica_core/day
import botica_core/report.{
  Confirmed, Found, Missing, Partial, Report, VisitInFuture, VisitTooOld,
  Waiting,
}
import gleam/json
import gleam/list
import gleam/string

fn today() {
  let assert Ok(day) = day.parse("2026-12-24")
  day
}

fn tally(missing, partial, found) {
  report.tally("h", "m", missing, partial, found, today())
}

pub fn visits_test() {
  assert report.check_visit(today(), today()) == Ok(today())
  assert report.check_visit(day.add(today(), -14), today())
    == Ok(day.add(today(), -14))
  assert report.check_visit(day.add(today(), -15), today())
    == Error(VisitTooOld)
  assert report.check_visit(day.add(today(), 1), today())
    == Error(VisitInFuture)
}

pub fn nothing_is_said_with_two_people_test() {
  assert tally(2, 0, 0) == Waiting("h", "m", needed: 1)
  let sent = tally(1, 1, 0) |> report.tally_to_json |> json.to_string
  // Ni siquiera lo que se envía a la página deja ver qué contaron.
  assert !string.contains(sent, "missing")
  assert !string.contains(sent, "last_visit")
}

pub fn sentences_test() {
  assert report.sentence(tally(0, 0, 0))
    == "Faltan 3 avisos más, de otras personas, para mostrar qué pasa."
  assert report.sentence(tally(2, 0, 0))
    == "Falta 1 aviso más, de otra persona, para mostrar qué pasa."
  assert report.sentence(tally(7, 1, 1)) == "7 de 9 personas no la encontraron."
  assert report.sentence(tally(1, 4, 1))
    == "5 de 6 personas no recibieron todo."
  assert report.sentence(tally(1, 0, 5)) == "5 de 6 personas sí la recibieron."
  assert report.sentence(tally(0, 0, 4)) == "4 de 4 personas sí la recibieron."
}

pub fn formats_test() {
  list.each([tally(1, 0, 0), tally(3, 2, 1)], fn(value) {
    let text = value |> report.tally_to_json |> json.to_string
    assert json.parse(text, report.tally_decoder()) == Ok(value)
  })
  list.each([Missing, Partial, Found], fn(outcome) {
    let value = Report("h", "m", outcome, today())
    let text = value |> report.report_to_json |> json.to_string
    assert json.parse(text, report.report_decoder()) == Ok(value)
  })
  let assert Error(_) =
    json.parse(
      "{\"status\":\"otro\",\"hospital\":\"h\",\"medicine\":\"m\"}",
      report.tally_decoder(),
    )
  let assert Confirmed(..) = tally(3, 0, 0)
}

pub fn every_rejection_is_explained_test() {
  [
    report.UnknownHospital,
    report.UnknownMedicine,
    VisitInFuture,
    VisitTooOld,
  ]
  |> list.each(fn(rejection) {
    assert string.ends_with(report.explain(rejection), ".")
  })
}
