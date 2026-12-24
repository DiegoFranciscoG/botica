import botica_core/day
import botica_core/letter.{Letter}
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
    ))
  assert string.starts_with(text, "Cuenca, 24 de diciembre de 2026")
  assert string.contains(text, "Gerencia del Hospital Vicente Corral Moscoso")
  assert string.contains(text, "Yo, Rosa Quizhpi, con cédula 0100000000")
  assert !string.contains(text, "___")
}

pub fn blanks_to_fill_by_hand_test() {
  let empty = Letter("", "", "Losartán 50 mg", " ", "", "", date())
  assert string.contains(letter.to_text(empty), "Yo, ______")
  assert letter.answer_by(empty) == day.add(date(), 10)
}
