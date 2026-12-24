//// La carta para pedir explicaciones por escrito. Se arma en el teléfono o la computadora de la
//// persona y no se envía a ningún servidor.
////
//// Base legal: Ley Orgánica de Transparencia y Acceso a la Información Pública, art. 7 letra d
//// (no hay que justificar el pedido), art. 32 (qué debe llevar) y art. 34 (diez días para
//// responder, prorrogables por cinco).

import botica_core/bulletin.{type Buyer, Company, Ministry}
import botica_core/day.{type Day}
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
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
    /// Lo que se sabe de esa medicina en ese hospital. Vacío si la persona no quiere ponerlo.
    evidence: Evidence,
  )
}

pub type Evidence {
  Evidence(
    /// Días en que fue a la farmacia y no se la dieron completa, del más viejo al más nuevo.
    visits: List(Day),
    /// En alguna de esas visitas sí le dieron una parte.
    partly: Bool,
    purchase: Option(Purchase),
    /// La compra para toda la red del Ministerio, si es más nueva que la del hospital, y quién la hizo.
    central: Option(#(Buyer, Purchase)),
    /// Último abastecimiento publicado del hospital: porcentaje y mes, ya en palabras.
    official: Option(#(Int, String)),
  )
}

pub type Purchase {
  Purchase(
    process: String,
    bought_on: Day,
    /// Vacío si el contrato no detalla la cantidad.
    units: Option(String),
    /// El contrato nombra la medicina sin su concentración.
    unclear: Bool,
  )
}

pub const no_evidence = Evidence([], False, None, None, None)

pub const answer_days = 10

pub const extension_days = 5

/// Días para contestar, contados desde que el hospital recibe la carta.
pub fn answer_by(letter: Letter) -> Day {
  day.add(letter.date, answer_days)
}

pub fn paragraphs(letter: Letter) -> List(String) {
  let known = case background(letter.evidence) {
    [] -> []
    sentences -> [string.join(sentences, " ")]
  }
  let last = case letter.evidence.central, letter.evidence.purchase {
    Some(#(buyer, _)), _ ->
      "3. Cuántas unidades de la compra "
      <> case buyer {
        Ministry -> "del Ministerio"
        Company -> "de AIL E.P."
      }
      <> " se asignaron a este hospital y en qué fecha llegaron."
    None, Some(_) ->
      "3. Si llegó lo comprado en ese proceso, cuánto y en qué fecha, y el estado de la siguiente compra."
    None, None ->
      "3. El número de proceso de la última compra y el estado de la siguiente."
  }
  let opening = [
    or_blank(letter.city, 14) <> ", " <> day.to_spanish(letter.date),
    addressee(letter.hospital),
    "Yo, "
      <> or_blank(letter.name, 30)
      <> ", con cédula "
      <> or_blank(letter.document, 14)
      <> ", con base en el artículo 32 de la Ley Orgánica de Transparencia y Acceso a la Información Pública, pido la siguiente información sobre "
      <> or_blank(letter.medicine, 30)
      <> ":",
  ]
  let questions = [
    "1. Cuántas unidades hay hoy en la farmacia y en la bodega del hospital.",
    "2. Desde qué fecha falta, si no hay, y en qué fecha se espera la próxima entrega.",
    last,
    "4. Qué alternativa entrega el hospital a los pacientes mientras tanto.",
    "Pido la respuesta por escrito a "
      <> or_blank(letter.contact, 30)
      <> ", en el plazo de diez días que fija el artículo 34 de la misma ley.",
    "Atentamente,",
    or_blank(letter.name, 30),
  ]
  // Primero lo que pasó y después lo que se pregunta: "ese proceso" ya se nombró.
  case opening, known {
    [place, to, request], [_, ..] ->
      list.flatten([[place, to], known, [request], questions])
    _, _ -> list.append(opening, questions)
  }
}

/// Lo que ya se sabe, en frases que cualquiera puede comprobar.
fn background(evidence: Evidence) -> List(String) {
  let visits = case evidence.visits {
    [] -> []
    days -> [
      "Pedí esta medicina en la farmacia del hospital "
      <> join(list.map(days, fn(d) { "el " <> day.to_spanish(d) }))
      <> case evidence.partly {
        True -> " y no me la entregaron completa."
        False -> " y no había."
      },
    ]
  }
  let purchase = case evidence.purchase {
    None -> []
    Some(p) -> [
      "La última compra que consta en los datos abiertos del SERCOP es el proceso "
      <> cited(p),
    ]
  }
  let central = case evidence.central {
    None -> []
    Some(#(Ministry, p)) -> [
      "El Ministerio de Salud Pública compró esta medicina con el proceso "
      <> cited(p),
    ]
    Some(#(Company, p)) -> [
      "La empresa pública AIL E.P., que compra para la red del Ministerio de Salud Pública, adquirió esta medicina con el proceso "
      <> cited(p),
    ]
  }
  let official = case evidence.official {
    None -> []
    Some(#(percent, month)) -> [
      "Según el Ministerio de Salud Pública, el abastecimiento de medicinas del hospital era de "
      <> int.to_string(percent)
      <> "% en "
      <> month
      <> ".",
    ]
  }
  list.flatten([visits, purchase, central, official])
}

fn cited(p: Purchase) -> String {
  p.process
  <> ", del "
  <> day.to_spanish(p.bought_on)
  <> case p.units {
    Some(units) -> ", por " <> units <> " unidades."
    None -> ". No detalla la cantidad."
  }
  <> case p.unclear {
    True -> " Tampoco se sabe la concentración: solo consta el nombre."
    False -> ""
  }
}

fn join(parts: List(String)) -> String {
  case list.reverse(parts) {
    [] -> ""
    [only] -> only
    [last, ..rest] -> string.join(list.reverse(rest), ", ") <> " y " <> last
  }
}

pub fn to_text(letter: Letter) -> String {
  string.join(paragraphs(letter), "\n\n")
}

/// "Gerencia del Hospital…", pero "Dirección Distrital…" a secas: ya nombra a quien responde.
fn addressee(place: String) -> String {
  let has_manager =
    list.any(["", "Hospital", "Centro", "Instituto", "Puesto"], fn(kind) {
      list.first(string.split(string.trim(place), " ")) == Ok(kind)
    })
  case has_manager {
    True -> "Gerencia del " <> or_blank(place, 30)
    False -> place
  }
}

fn or_blank(text: String, width: Int) -> String {
  case string.trim(text) {
    "" -> string.repeat("_", width)
    filled -> filled
  }
}
