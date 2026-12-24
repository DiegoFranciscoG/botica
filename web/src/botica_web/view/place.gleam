//// Páginas de provincia, hospital y medicina.

import botica_core/bulletin.{
  type Hospital, type Index, type Medicine, type Province,
}
import botica_core/day
import botica_core/report.{type Tally}
import botica_web/route
import botica_web/say
import botica_web/state.{type Message, type Model}
import botica_web/view/parts
import gleam/bool
import gleam/dict
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/order
import gleam/result
import lustre/attribute as a
import lustre/element.{type Element}
import lustre/element/html

// ---------------------------------------------------------------- provincia

pub fn province(index: Index, province: Province) -> List(Element(Message)) {
  let #(others, hospitals) =
    index.hospitals
    |> list.filter(fn(h) { h.province == province.id })
    |> list.sort(by_reading)
    |> list.partition(fn(h) { h.network == "" })
  let better =
    list.count(index.provinces, fn(p) { p.essential >. province.essential })
  [
    html.section([a.class("ficha")], [
      parts.niche(
        [#("Esenciales", province.essential), #("Vitales", province.vital)],
        0,
      ),
      html.div([a.class("ficha-texto")], [
        parts.stamp(parts.Official),
        parts.heading([html.text(province.name)]),
        html.dl([a.class("cifras")], [
          figure(say.percent(province.essential) <> "%", "de las esenciales"),
          figure(say.percent(province.vital) <> "%", "de las vitales"),
        ]),
        html.p([], [
          html.text(case better {
            0 ->
              "Es la provincia mejor abastecida en esenciales, y aun así le faltaba el "
              <> say.percent(100.0 -. province.essential)
              <> "%."
            1 -> "Solo una provincia está mejor en esenciales."
            _ ->
              "Hay "
              <> int.to_string(better)
              <> " provincias mejor abastecidas en esenciales."
          }),
        ]),
        html.p([a.class("nota")], [
          html.text(
            "Abastecimiento de la dirección provincial del Ministerio de Salud, corte de "
            <> say.month(province.month)
            <> ". ",
          ),
          parts.source(index, province.source),
        ]),
      ]),
    ]),
    html.section([a.class("hoja")], [
      html.h2([], [html.text("Hospitales de " <> province.name)]),
      hospital_list(hospitals),
      case others {
        [] -> element.none()
        _ ->
          html.details([], [
            html.summary([], [
              html.text(case others {
                [_] -> "Ver otra entidad que compra medicinas"
                _ ->
                  "Ver otras "
                  <> int.to_string(list.length(others))
                  <> " entidades que compran medicinas"
              }),
            ]),
            hospital_list(others),
          ])
      },
    ]),
  ]
}

fn by_reading(x: Hospital, y: Hospital) -> order.Order {
  int.compare(last_percent(y), last_percent(x))
  |> order.break_tie(int.compare(y.tracked, x.tracked))
}

fn last_percent(hospital: Hospital) -> Int {
  list.last(hospital.readings)
  |> result.map(fn(r) { r.percent })
  |> result.unwrap(-1)
}

fn figure(number: String, text: String) -> Element(a) {
  html.div([], [
    html.dt([], [html.text(text)]),
    html.dd([], [html.text(number)]),
  ])
}

fn hospital_list(hospitals: List(Hospital)) -> Element(a) {
  html.ul(
    [a.class("lista")],
    list.map(hospitals, fn(hospital) {
      html.li([], [
        parts.link(route.Hospital(hospital.id), "", hospital.name),
        html.span([], [
          html.text(case list.last(hospital.readings), hospital.tracked {
            Ok(reading), _ ->
              int.to_string(reading.percent)
              <> "% en "
              <> say.month(reading.month)
            Error(_), 0 -> "Sin cifra publicada"
            Error(_), 1 -> "Compra una medicina de la lista"
            Error(_), tracked ->
              "Compra " <> int.to_string(tracked) <> " medicinas de la lista"
          }),
        ]),
      ])
    }),
  )
}

// ---------------------------------------------------------------- hospital

pub fn hospital(
  model: Model,
  index: Index,
  hospital: Hospital,
) -> List(Element(Message)) {
  let reading = list.last(hospital.readings)
  let buyer =
    Some(hospital.id) == index.central || Some(hospital.id) == index.company
  [
    html.section([a.class("ficha")], [
      case hospital.readings {
        [] -> parts.empty_niche()
        readings ->
          parts.niche(
            list.map(readings, fn(r) {
              #(say.short_month(r.month), int.to_float(r.percent))
            }),
            list.length(readings) - 1,
          )
      },
      html.div([a.class("ficha-texto")], [
        html.p([a.class("migas")], [
          html.text(network(hospital)),
          case bulletin.find_province(index, hospital.province) {
            Ok(province) ->
              element.fragment([
                html.text(" · "),
                parts.link(route.Province(province.id), "", province.name),
              ])
            Error(_) -> element.none()
          },
        ]),
        parts.heading([html.text(hospital.name)]),
        case reading {
          _ if buyer ->
            html.p([], [
              html.text(
                "Compra para toda la red del Ministerio de Salud y no atiende pacientes. Para anotar una visita o pedir explicaciones, busca tu hospital.",
              ),
            ])
          Ok(reading) ->
            element.fragment([
              html.dl([a.class("cifras")], [
                figure(
                  int.to_string(reading.percent) <> "%",
                  "de abastecimiento en " <> say.month(reading.month),
                ),
              ]),
              html.p([], [html.text(say.change(hospital.readings))]),
              html.p([a.class("nota")], [
                parts.stamp(parts.Official),
                html.text(" "),
                parts.source(index, hospital.source),
              ]),
            ])
          Error(_) ->
            html.p([], [
              html.text(
                "No encontramos ningún porcentaje publicado de este lugar. Se puede pedir por escrito, y tienen diez días para contestar.",
              ),
            ])
        },
        case buyer {
          True -> element.none()
          False ->
            html.p([a.class("acciones")], [
              parts.link(
                route.Tell(hospital.id, ""),
                "placa llena",
                case model.api {
                  "" -> "Anotar mi visita"
                  _ -> "Contar cómo me fue aquí"
                },
              ),
              parts.link(
                route.Ask(hospital.id, ""),
                "placa",
                "Pedir explicaciones por escrito",
              ),
            ])
        },
      ]),
    ]),
    people(
      model,
      fn(tally) { tally.hospital == hospital.id },
      fn(own) { own.0 == hospital.id },
      fn(pair) { medicine_name(index, pair.1) },
      "Lo que encontró la gente en esta farmacia",
    ),
    stopped(hospital),
    contracts(model, index, hospital),
  ]
}

fn network(hospital: Hospital) -> String {
  case hospital.network {
    "MSP" -> "Ministerio de Salud"
    // No está en el catálogo de hospitales: llegó con sus contratos.
    "" -> "Así consta en el SERCOP"
    other -> other
  }
}

/// Primero lo que consta en los contratos y después lo que se deduce de ellos.
fn contracts(
  model: Model,
  index: Index,
  hospital: Hospital,
) -> Element(Message) {
  use entries <- parts.with_entries(model, "hospitals/" <> hospital.id)
  let name = medicine_name(index, _)
  let late = list.filter(entries, fn(entry) { entry.late })
  let supplied = list.filter(entries, fn(entry) { entry.central != None })
  element.fragment([
    html.section([a.class("hoja")], [
      parts.stamp(parts.Official),
      html.h2([], [html.text("Lo último que compró")]),
      case entries {
        [] -> nothing(index, "de este hospital")
        _ -> parts.newest(entries, name, model.today)
      },
      unnamed(hospital),
    ]),
    case supplied {
      [] -> element.none()
      _ ->
        html.section([a.class("hoja")], [
          parts.stamp(parts.Official),
          html.h2([], [html.text("Lo que compró después el Ministerio")]),
          html.p([a.class("aclara")], [
            html.text(
              case supplied {
                [_] ->
                  "Una de las medicinas que compraba este hospital la compró luego "
                _ ->
                  int.to_string(list.length(supplied))
                  <> " de las medicinas que compraba este hospital las compró luego "
              }
              <> "el Ministerio de Salud para su red"
              <> case index.company {
                None -> ". "
                Some(_) -> ", por su matriz o por la empresa pública AIL E.P. "
              }
              <> "Consta la compra, no a qué hospital llegó: eso se puede ",
            ),
            parts.link(route.Ask(hospital.id, ""), "", "pedir por escrito"),
            html.text("."),
          ]),
          parts.supplied(supplied, name, model.today),
        ])
    },
    case late, hospital.habit {
      _, bulletin.Changed(overdue:, usual:) ->
        doubt(due(hospital), [
          html.p([a.class("aclara")], [
            html.text(
              "De "
              <> int.to_string(usual)
              <> " medicinas que compraba seguido, "
              <> int.to_string(overdue)
              <> " pasaron su plazo de siempre. Son demasiadas para señalar una: los contratos no dicen si faltan o si llegan por otra vía."
              <> blind(index),
            ),
          ]),
        ])
      [], _ -> element.none()
      _, _ ->
        doubt(due(hospital), [
          html.p([a.class("aclara")], [
            html.text(
              "Pasó el plazo de siempre y no consta otra compra. No quiere decir que falte: puede quedar en bodega o haber llegado por otra vía."
              <> blind(index),
            ),
          ]),
          parts.overdue(late, name, model.today),
        ])
    },
  ])
}

fn due(hospital: Hospital) -> String {
  case hospital.network {
    "MSP" -> "Lo que no han vuelto a comprar ni el hospital ni el Ministerio"
    _ -> "Lo que no ha vuelto a comprar"
  }
}

fn doubt(title: String, body: List(Element(a))) -> Element(a) {
  html.section([a.class("hoja")], [
    parts.stamp(parts.Estimate),
    html.h2([], [html.text(title)]),
    ..body
  ])
}

fn nothing(index: Index, whose: String) -> Element(a) {
  html.p([a.class("nada")], [
    html.text(case index.kind {
      bulletin.Base ->
        "Los contratos todavía no se han leído. Entran solos con la primera revisión."
      bulletin.Real ->
        "No hay ninguna compra "
        <> whose
        <> " en los contratos públicos de los últimos dos años y medio. Puede haber llegado por otra vía."
    }),
  ])
}

/// Contratos que dicen "medicamentos" y nada más. Se cuentan porque ahí puede estar lo que parece faltar.
fn unnamed(hospital: Hospital) -> Element(a) {
  case hospital.unnamed, hospital.unnamed_on {
    0, _ | _, None -> element.none()
    1, Some(on) ->
      html.p([a.class("nota")], [
        html.text(
          "En el último año firmó además un contrato de medicinas que no dice de cuáles, el "
          <> day.to_spanish(on)
          <> ".",
        ),
      ])
    many, Some(on) ->
      html.p([a.class("nota")], [
        html.text(
          "En el último año firmó además "
          <> int.to_string(many)
          <> " contratos de medicinas que no dicen de cuáles. El último es del "
          <> day.to_spanish(on)
          <> ".",
        ),
      ])
  }
}

/// Desde cuándo corre el plazo si a la fuente le faltan meses.
fn blind(index: Index) -> String {
  case list.reverse(index.gaps) {
    [] -> ""
    [last, ..rest] ->
      " A los datos del SERCOP les faltan las órdenes de "
      <> say.month(last)
      <> case rest {
        [] -> ""
        [_] -> " y de otro mes"
        _ -> " y de otros " <> int.to_string(list.length(rest)) <> " meses"
      }
      <> ". Por eso el plazo se cuenta desde que terminó "
      <> say.month(last)
      <> "."
  }
}

/// Un hospital sin contratos propios no dejó de tener medicinas: dejó de constar aquí.
fn stopped(hospital: Hospital) -> Element(Message) {
  let say = fn(last_on, text) {
    html.section([a.class("hoja")], [
      parts.stamp(parts.Official),
      html.h2([], [
        html.text(
          "No constan contratos propios de medicinas desde el "
          <> day.to_spanish(last_on),
        ),
      ]),
      html.p([a.class("aclara")], [html.text(text)]),
    ])
  }
  case hospital.habit, hospital.last_on {
    bulletin.Quiet, Some(last_on) ->
      say(
        last_on,
        "Los contratos no dicen por qué. Lo que hoy llega a esta farmacia puede venir por otra vía y no constar aquí, así que no señalamos ninguna.",
      )
    bulletin.Central, Some(last_on) ->
      say(
        last_on,
        "Más abajo está qué compró después el Ministerio de Salud para su red, y qué no ha comprado ninguno de los dos.",
      )
    _, _ -> element.none()
  }
}

// ---------------------------------------------------------------- medicina

pub fn medicine(
  model: Model,
  index: Index,
  medicine: Medicine,
) -> List(Element(Message)) {
  [
    html.section([a.class("ficha medicina")], [
      html.div([a.class("ficha-texto")], [
        html.p([a.class("migas")], [
          html.text(
            "En la lista oficial · " <> bulletin.plain_form(medicine.form),
          ),
        ]),
        parts.heading([html.text(medicine.name <> " " <> medicine.strength)]),
        html.p([], [
          html.text(
            "Si te toca hoy, pregunta en la farmacia aunque aquí salga que no se ha vuelto a comprar: puede quedar de la anterior o haber llegado por otra vía.",
          ),
        ]),
        html.p([a.class("acciones")], [
          parts.link(
            route.Tell("", medicine.id),
            "placa llena",
            case model.api {
              "" -> "Anotar mi visita"
              _ -> "Contar si la encontré"
            },
          ),
          parts.link(
            route.Ask("", medicine.id),
            "placa",
            "Pedir explicaciones por escrito",
          ),
        ]),
      ]),
    ]),
    people(
      model,
      fn(tally) { tally.medicine == medicine.id },
      fn(own) { own.1 == medicine.id },
      fn(pair) { hospital_name(index, pair.0) },
      "Dónde la buscó la gente",
    ),
    buyers(model, index, medicine),
  ]
}

fn buyers(model: Model, index: Index, medicine: Medicine) -> Element(Message) {
  use entries <- parts.with_entries(model, "medicines/" <> medicine.id)
  let name = hospital_name(index, _)
  let late = list.filter(entries, fn(entry) { entry.late })
  element.fragment([
    html.section([a.class("hoja")], [
      parts.stamp(parts.Official),
      html.h2([], [html.text("Quién la compró hace poco")]),
      case entries {
        [] -> nothing(index, "de esta medicina")
        _ -> parts.newest(entries, name, model.today)
      },
    ]),
    case late {
      [] -> element.none()
      _ ->
        doubt("Dónde no se ha vuelto a comprar", [
          html.p([a.class("aclara")], [
            html.text(
              "Pasó el plazo de siempre y no consta otra compra, ni del Ministerio en el caso de sus hospitales. No quiere decir que falte: puede quedar en bodega o haber llegado por otra vía."
              <> blind(index),
            ),
          ]),
          parts.overdue(late, name, model.today),
        ])
    },
  ])
}

fn people(
  model: Model,
  about: fn(Tally) -> Bool,
  own: fn(#(String, String)) -> Bool,
  name: fn(#(String, String)) -> Element(Message),
  title: String,
) -> Element(Message) {
  let tallies = dict.values(model.reports) |> list.filter(about)
  let kept = list.filter(model.kept, fn(r) { own(#(r.hospital, r.medicine)) })
  use <- bool.guard(model.api == "" && kept == [], element.none())
  html.section([a.class("hoja")], [
    case model.api {
      "" -> element.none()
      _ -> parts.stamp(parts.People)
    },
    html.h2([], [
      html.text(case model.api {
        "" -> "Lo que anotaste"
        _ -> title
      }),
    ]),
    case tallies, kept {
      [], [] ->
        html.p([a.class("nada")], [
          html.text("Nadie ha contado nada en las últimas tres semanas."),
        ])
      _, _ ->
        html.ul(
          [a.class("avisos"), a.aria_live("polite")],
          list.append(
            list.map(tallies, fn(tally) {
              parts.tally_line(
                name(#(tally.hospital, tally.medicine)),
                tally,
                model.today,
              )
            }),
            list.map(kept, fn(report) {
              parts.kept_line(
                name(#(report.hospital, report.medicine)),
                report,
                model,
              )
            }),
          ),
        )
    },
  ])
}

fn medicine_name(index: Index, id: String) -> Element(a) {
  let name =
    bulletin.find_medicine(index, id)
    |> result.map(bulletin.medicine_label)
  case name, dict.get(index.generics, id) {
    Ok(name), _ -> html.h3([], [parts.link(route.Medicine(id), "", name)])
    // Sin concentración no hay una página a la que llevar: son varias medicinas.
    Error(_), Ok(generic) -> html.h3([], [html.text(generic)])
    Error(_), Error(_) -> html.h3([], [html.text(id)])
  }
}

fn hospital_name(index: Index, id: String) -> Element(a) {
  let name =
    bulletin.find_hospital(index, id)
    |> result.map(fn(h) { h.name })
    |> result.unwrap(id)
  html.h3([], [parts.link(route.Hospital(id), "", name)])
}
