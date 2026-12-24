//// La carta: se escribe a la izquierda, se ve en la hoja de la derecha y se imprime.

import botica_core/bulletin.{type Index}
import botica_core/letter
import botica_web/picker
import botica_web/state.{
  type Message, type Model, AskHospital, AskMedicine, Contact, CopyPressed,
  Document, EvidenceChosen, LetterTyped, Name, PrintPressed,
}
import botica_web/view/parts
import gleam/list
import gleam/option.{None, Some}
import lustre/attribute as a
import lustre/element.{type Element}
import lustre/element/html
import lustre/event

pub fn view(model: Model, index: Index) -> List(Element(Message)) {
  let ask = model.ask
  [
    html.section([a.class("carta")], [
      html.div([a.class("dictado")], [
        parts.heading([html.text("Que contesten por escrito")]),
        html.p([], [
          html.text(
            "La ley de transparencia deja preguntar sin decir para qué. El hospital tiene diez días para responder, y puede tomarse cinco más si explica por qué.",
          ),
        ]),
        field("carta-hospital", "Hospital", [
          picker.view(
            ask.hospital.picker,
            id: "carta-hospital",
            choices: state.hospital_choices(index, ask.hospital.picker.text),
            empty: "Ese hospital no está en la lista, pero puedes dejarlo escrito.",
            attributes: [],
          )
          |> element.map(AskHospital),
        ]),
        field("carta-medicina", "Medicina", [
          picker.view(
            ask.medicine.picker,
            id: "carta-medicina",
            choices: state.medicine_choices(index, ask.medicine.picker.text),
            empty: "No está en la lista oficial, pero puedes dejarla escrita.",
            attributes: [],
          )
          |> element.map(AskMedicine),
        ]),
        field("carta-nombre", "Tu nombre", [
          input("carta-nombre", ask.name, "name", Name),
        ]),
        field("carta-cedula", "Tu cédula", [
          input("carta-cedula", ask.document, "off", Document),
        ]),
        field("carta-contacto", "Correo o dirección para la respuesta", [
          input("carta-contacto", ask.contact, "email", Contact),
        ]),
        known(model),
        html.p([a.class("nota")], [
          html.text(
            "Nada de lo que escribas aquí sale de tu teléfono. Lo que dejes en blanco sale con una raya para llenarlo a mano.",
          ),
        ]),
        html.p([a.class("acciones")], [
          html.button(
            [
              a.type_("button"),
              a.class("placa llena"),
              event.on_click(PrintPressed),
            ],
            [html.text("Imprimir la carta")],
          ),
          html.button(
            [a.type_("button"), a.class("placa"), event.on_click(CopyPressed)],
            [html.text("Copiar el texto")],
          ),
        ]),
        html.p([a.role("status"), a.class("nota")], [
          html.text(case ask.copied {
            None -> ""
            Some(True) -> "Copiada. Pégala en un correo al hospital."
            Some(False) ->
              "Tu navegador no dejó copiar. Selecciona el texto de la hoja."
          }),
        ]),
      ]),
      html.article(
        [a.class("papel"), a.aria_label("Vista de la carta")],
        list.map(letter.paragraphs(state.to_letter(model)), fn(text) {
          html.p([], [html.text(text)])
        }),
      ),
      html.div([a.class("despues")], [
        html.h2([], [html.text("Cuando la entregues")]),
        html.p([], [
          html.text(
            "Lleva dos copias y pide que te sellen una con la fecha: desde ese día corre el plazo. Si no contestan, la Defensoría del Pueblo recibe el reclamo dentro de los treinta días siguientes.",
          ),
        ]),
        html.p([a.class("nota")], [
          html.text(
            "Ley Orgánica de Transparencia y Acceso a la Información Pública, artículos 7, 32, 34 y 41. ",
          ),
          parts.source(index, "lotaip"),
        ]),
      ]),
    ]),
  ]
}

/// Solo aparece si hay algo que contar del hospital y la medicina elegidos.
fn known(model: Model) -> Element(Message) {
  case state.evidence(model) == letter.no_evidence {
    True -> element.none()
    False ->
      html.p([a.class("casilla")], [
        html.input([
          a.type_("checkbox"),
          a.id("carta-datos"),
          a.checked(model.ask.evidence),
          event.on_check(EvidenceChosen),
        ]),
        html.label([a.for("carta-datos")], [
          html.text(
            "Contar en la carta lo que ya se sabe: tus visitas anotadas, la última compra y el abastecimiento publicado.",
          ),
        ]),
      ])
  }
}

fn field(id: String, label: String, control: List(Element(a))) -> Element(a) {
  html.div([a.class("campo")], [
    html.label([a.for(id)], [html.text(label)]),
    ..control
  ])
}

fn input(id: String, value: String, fill: String, field: state.Field) {
  html.input([
    a.id(id),
    a.type_("text"),
    a.value(value),
    a.autocomplete(fill),
    event.on_input(LetterTyped(field, _)),
  ])
}
