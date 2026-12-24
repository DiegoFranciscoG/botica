//// Contar una visita. Es una sola frase con huecos; no hay casilla para nombre, cédula ni teléfono.

import botica_core/bulletin.{type Index}
import botica_core/day
import botica_core/report
import botica_web/picker
import botica_web/route
import botica_web/state.{
  type Message, type Model, DateChosen, KeptCleared, KeptHere, OutcomeChosen,
  Refused, Sending, Sent, TellAgain, TellHospital, TellMedicine, TellSubmitted,
  Writing,
}
import botica_web/view/parts
import gleam/list
import gleam/option.{Some}
import lustre/attribute as a
import lustre/element.{type Element}
import lustre/element/html
import lustre/event

pub fn view(model: Model, index: Index) -> List(Element(Message)) {
  let tell = model.tell
  case tell.status {
    Sent(tally) -> done(model, "Gracias. Ya cuenta.", report.sentence(tally))
    KeptHere ->
      done(
        model,
        "Anotado.",
        "Quedó en este navegador y nadie más lo ve. Si pides explicaciones por escrito, la carta pone la fecha de esta visita.",
      )
    _ -> [form(model, index), notebook(model, index)]
  }
}

fn form(model: Model, index: Index) -> Element(Message) {
  let tell = model.tell
  html.form(
    [
      a.class("frase"),
      event.on_submit(fn(_) { TellSubmitted }),
      a.novalidate(True),
    ],
    [
      parts.heading([html.text("Cómo me fue en la farmacia")]),
      html.div([a.class("renglon")], [
        html.label([a.for("hospital")], [html.text("Fui a la farmacia del")]),
        picker.view(
          tell.hospital.picker,
          id: "hospital",
          choices: state.hospital_choices(index, tell.hospital.picker.text),
          empty: "Ese hospital no está en la lista.",
          attributes: [a.placeholder("hospital o ciudad")],
        )
          |> element.map(TellHospital),
      ]),
      html.div([a.class("renglon")], [
        html.label([a.for("medicina")], [html.text("a pedir")]),
        picker.view(
          tell.medicine.picker,
          id: "medicina",
          choices: state.medicine_choices(index, tell.medicine.picker.text),
          empty: "No está en la lista oficial. Prueba con el genérico.",
          attributes: [a.placeholder("medicina de la receta")],
        )
          |> element.map(TellMedicine),
      ]),
      html.fieldset([a.class("renglon")], [
        html.legend([], [html.text("y")]),
        html.div([a.class("respuestas")], [
          outcome(tell, report.Missing, "no había"),
          outcome(tell, report.Partial, "me dieron una parte"),
          outcome(tell, report.Found, "sí me la dieron"),
        ]),
      ]),
      html.div([a.class("renglon")], [
        html.label([a.for("fecha")], [html.text("Eso fue")]),
        html.select([a.id("fecha"), event.on_change(DateChosen)], days(model)),
      ]),
      html.div([a.class("cierre")], [
        html.button(
          [
            a.type_("submit"),
            a.class("placa llena"),
            a.disabled(tell.status == Sending),
          ],
          [
            html.text(case tell.status {
              Sending -> "Enviando…"
              _ if model.api == "" -> "Anotarlo"
              _ -> "Contarlo"
            }),
          ],
        ),
        html.p([a.role("alert"), a.class("queja")], [
          html.text(case tell.status {
            Refused(reason) -> reason
            Writing | _ -> ""
          }),
        ]),
        html.p([a.class("nota")], [
          html.text(case model.api {
            "" ->
              "Se guarda solo en este navegador, para que tengas la fecha a mano y la carta al hospital la ponga por ti. "
            _ ->
              "No pedimos quién eres. Lo que contaste se muestra cuando coinciden tres personas, y a las tres semanas deja de contar. "
          }),
          parts.link(route.Method, "", "Qué se guarda y qué no"),
        ]),
      ]),
    ],
  )
}

/// Las visitas guardadas en este navegador, con la forma de borrarlas.
fn notebook(model: Model, index: Index) -> Element(Message) {
  case model.kept {
    [] -> element.none()
    kept ->
      html.section([a.class("hoja")], [
        html.h2([], [html.text("Tus visitas")]),
        html.ul(
          [a.class("avisos")],
          list.map(kept, fn(own) {
            parts.kept_line(
              parts.pair_name(index, own.hospital, own.medicine),
              own,
              model,
            )
          }),
        ),
        html.p([a.class("acciones")], [
          html.button(
            [a.type_("button"), a.class("placa"), event.on_click(KeptCleared)],
            [html.text("Borrarlas de este navegador")],
          ),
        ]),
      ])
  }
}

fn outcome(tell: state.Tell, value: report.Outcome, text: String) {
  let id = report.outcome_to_string(value)
  html.span([], [
    html.input([
      a.type_("radio"),
      a.name("resultado"),
      a.id(id),
      a.value(id),
      a.checked(tell.outcome == Some(value)),
      event.on_check(fn(_) { OutcomeChosen(value) }),
    ]),
    html.label([a.for(id), a.class("placa")], [html.text(text)]),
  ])
}

fn days(model: Model) -> List(Element(Message)) {
  list.repeat(Nil, report.max_age_days + 1)
  |> list.index_map(fn(_, back) {
    let date = day.add(model.today, -back)
    let text = case back {
      0 -> "hoy"
      1 -> "ayer"
      _ -> "el " <> day.to_spanish(date)
    }
    html.option(
      [a.value(day.to_iso(date)), a.selected(date == model.tell.visited_on)],
      text,
    )
  })
}

fn done(model: Model, title: String, text: String) -> List(Element(Message)) {
  let hospital = model.tell.hospital.id
  let medicine = model.tell.medicine.id
  [
    html.section([a.class("frase lista-frase")], [
      html.div([a.role("status")], [
        parts.heading([html.text(title)]),
        html.p([a.class("grande")], [html.text(text)]),
      ]),
      html.p([a.class("acciones")], [
        html.button(
          [a.type_("button"), a.class("placa llena"), event.on_click(TellAgain)],
          [html.text("Falta otra medicina de la receta")],
        ),
        parts.link(
          route.Ask(hospital, medicine),
          "placa",
          "Pedir explicaciones por escrito",
        ),
        parts.link(route.Hospital(hospital), "seguir", "Ver el hospital"),
      ]),
    ]),
  ]
}
