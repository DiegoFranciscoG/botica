//// La carta para pedir explicaciones por escrito. Se arma en el teléfono o la computadora de la
//// persona y no se envía a ningún servidor.
////
//// Base legal: Ley Orgánica de Transparencia y Acceso a la Información Pública, art. 7 letra d
//// (no hay que justificar el pedido), art. 32 (qué debe llevar) y art. 34 (diez días para
//// responder, prorrogables por cinco).

import botica_core/day.{type Day}
import gleam/string

pub type Letter {
  Letter(
    hospital: String,
    city: String,
    medicine: String,
    name: String,
    document: String,
    contact: String,
    date: Day,
  )
}

pub const answer_days = 10

pub const extension_days = 5

/// Días para contestar, contados desde que el hospital recibe la carta.
pub fn answer_by(letter: Letter) -> Day {
  day.add(letter.date, answer_days)
}

pub fn paragraphs(letter: Letter) -> List(String) {
  [
    or_blank(letter.city, 14) <> ", " <> day.to_spanish(letter.date),
    "Gerencia del " <> or_blank(letter.hospital, 30),
    "Yo, "
      <> or_blank(letter.name, 30)
      <> ", con cédula "
      <> or_blank(letter.document, 14)
      <> ", con base en el artículo 32 de la Ley Orgánica de Transparencia y Acceso a la Información Pública, pido la siguiente información sobre "
      <> or_blank(letter.medicine, 30)
      <> ":",
    "1. Cuántas unidades hay hoy en la farmacia y en la bodega del hospital.",
    "2. Desde qué fecha falta, si no hay, y en qué fecha se espera la próxima entrega.",
    "3. El número de proceso de la última compra y el estado de la siguiente.",
    "4. Qué alternativa entrega el hospital a los pacientes mientras tanto.",
    "Pido la respuesta por escrito a "
      <> or_blank(letter.contact, 30)
      <> ", en el plazo de diez días que fija el artículo 34 de la misma ley.",
    "Atentamente,",
    or_blank(letter.name, 30),
  ]
}

pub fn to_text(letter: Letter) -> String {
  string.join(paragraphs(letter), "\n\n")
}

fn or_blank(text: String, width: Int) -> String {
  case string.trim(text) {
    "" -> string.repeat("_", width)
    filled -> filled
  }
}
