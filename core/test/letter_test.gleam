import botica_core/bulletin.{Company, Ministry}
import botica_core/day
import botica_core/letter.{Evidence, Letter, Purchase}
import gleam/list
import gleam/option.{None, Some}
import gleam/string

fn date() {
  let assert Ok(day) = day.parse("2026-12-24")
  day
}

pub fn filled_test() {
  let text =
    letter.to_text(Letter(
      hospital: "Hospital Vicente Corral Moscoso",
      city: "Cuenca",
      medicine: "Losartán 50 mg",
      name: "Rosa Quizhpi",
      document: "0100000000",
      contact: "rosa@ejemplo.ec",
      date: date(),
      evidence: letter.no_evidence,
    ))
  assert string.starts_with(text, "Cuenca, 24 de diciembre de 2026")
  assert string.contains(text, "Gerencia del Hospital Vicente Corral Moscoso")
  assert string.contains(text, "Yo, Rosa Quizhpi, con cédula 0100000000")
  assert !string.contains(text, "___")
  assert string.contains(text, "3. El número de proceso de la última compra")
}

pub fn blanks_to_fill_by_hand_test() {
  let empty =
    Letter("", "", "Losartán 50 mg", " ", "", "", date(), letter.no_evidence)
  assert string.contains(letter.to_text(empty), "Yo, ______")
  assert string.contains(letter.to_text(empty), "Gerencia del ______")
  // Una dirección distrital no tiene gerencia, y "Gerencia del Dirección" no es español.
  let office =
    letter.to_text(Letter(..empty, hospital: "Dirección Distrital 01D01"))
  assert string.contains(office, "\n\nDirección Distrital 01D01\n\n")
  assert letter.answer_by(empty) == day.add(date(), 10)
}

pub fn it_says_what_is_already_known_test() {
  let evidence =
    Evidence(
      visits: [day.add(date(), -14), date()],
      partly: False,
      purchase: Some(Purchase(
        "CE-20250002777762",
        day.add(date(), -30),
        Some("1.200"),
        False,
      )),
      central: None,
      official: Some(#(44, "diciembre de 2025")),
    )
  let write = fn(evidence) {
    letter.paragraphs(Letter(
      "Hospital Vicente Corral Moscoso",
      "Cuenca",
      "Losartán 50 mg",
      "Rosa Quizhpi",
      "0100000000",
      "rosa@ejemplo.ec",
      date(),
      evidence,
    ))
  }
  let assert [_, _, known, request, ..] = write(evidence)
  assert known
    == "Pedí esta medicina en la farmacia del hospital el 10 de diciembre de 2026 y el 24 de diciembre de 2026 y no había. La última compra que consta en los datos abiertos del SERCOP es el proceso CE-20250002777762, del 24 de noviembre de 2026, por 1.200 unidades. Según el Ministerio de Salud Pública, el abastecimiento de medicinas del hospital era de 44% en diciembre de 2025."
  assert string.starts_with(request, "Yo, Rosa Quizhpi")
  assert list.any(write(evidence), string.contains(_, "en ese proceso"))

  let vague = Purchase("SIE-HVCM-1", date(), None, True)
  let assert [_, _, known, ..] =
    write(Evidence(..letter.no_evidence, purchase: Some(vague)))
  assert string.ends_with(
    known,
    "del 24 de diciembre de 2026. No detalla la cantidad. Tampoco se sabe la concentración: solo consta el nombre.",
  )

  // Si después compró el Ministerio, la pregunta es a dónde fue esa compra.
  let supply = Purchase("CE-9", date(), Some("90.000"), False)
  let paragraphs =
    write(Evidence(..evidence, central: Some(#(Ministry, supply))))
  let assert [_, _, known, ..] = paragraphs
  assert string.contains(
    known,
    "El Ministerio de Salud Pública compró esta medicina con el proceso CE-9, del 24 de diciembre de 2026, por 90.000 unidades.",
  )
  assert list.any(paragraphs, string.contains(_, "se asignaron a este hospital"))
  assert !list.any(paragraphs, string.contains(_, "en ese proceso"))
  let paragraphs =
    write(Evidence(..evidence, central: Some(#(Company, supply))))
  assert list.any(paragraphs, string.contains(
    _,
    "La empresa pública AIL E.P., que compra para la red",
  ))
  assert list.any(paragraphs, string.contains(_, "de la compra de AIL E.P. se"))

  let some = Evidence(..letter.no_evidence, visits: [date()], partly: True)
  let assert [_, _, known, ..] = write(some)
  assert string.ends_with(known, "y no me la entregaron completa.")
  assert !list.any(write(some), string.contains(_, "en ese proceso"))
  assert some.purchase == None
}
