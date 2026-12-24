//// Páginas de provincia, hospital y medicina.

import botica_core/bulletin.{
  type Hospital, type Index, type Medicine, type Province,
}
import botica_core/report.{type Tally}
import botica_web/route
import botica_web/say
import botica_web/state.{type Message, type Model}
import botica_web/view/parts
import gleam/dict
import gleam/int
import gleam/list
import gleam/order
import gleam/result
import lustre/attribute as a
import lustre/element.{type Element}
import lustre/element/html

// ---------------------------------------------------------------- provincia

pub fn province(index: Index, province: Province) -> List(Element(Message)) {
  let #(sample, real) =
    index.hospitals
    |> list.filter(fn(h) { h.province == province.id })
    |> list.sort(by_reading)
    |> list.partition(fn(h) { h.sample })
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
              "Es la provincia mejor abastecida en esenciales, y aun así no llega a la mitad."
            1 -> "Solo una provincia está mejor en esenciales."
            _ ->
              "Hay "
              <> int.to_string(better)
              <> " provincias mejor abastecidas en esenciales."
          }),
        ]),
        html.p([a.class("nota")], [
          html.text(
            "Abastecimiento de la dirección provincial del Ministerio de Salud, corte de febrero de 2026. ",
          ),
          parts.source(index, "primicias-provincias"),
        ]),
      ]),
    ]),
    html.section([a.class("hoja")], [
      html.h2([], [html.text("Hospitales de " <> province.name)]),
      hospital_list(real),
      case sample {
        [] -> element.none()
        _ ->
          html.details([], [
            html.summary([], [
              html.text(
                "Ver "
                <> case sample {
                  [_] -> "el hospital inventado"
                  _ ->
                    "los "
                    <> int.to_string(list.length(sample))
                    <> " hospitales inventados"
                }
                <> " de la muestra",
              ),
            ]),
            hospital_list(sample),
          ])
      },
    ]),
  ]
}

fn by_reading(x: Hospital, y: Hospital) -> order.Order {
  int.compare(last_percent(y), last_percent(x))
  |> order.break_tie(int.compare(y.late, x.late))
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
            Error(_), tracked ->
              int.to_string(hospital.late)
              <> " de "
              <> int.to_string(tracked)
              <> " compras van tarde"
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
          html.text(network(hospital) <> " · "),
          case bulletin.find_province(index, hospital.province) {
            Ok(province) ->
              parts.link(route.Province(province.id), "", province.name)
            Error(_) -> element.none()
          },
        ]),
        parts.heading([html.text(hospital.name)]),
        case reading {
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
          Error(_) if hospital.sample ->
            html.p([], [
              html.text(
                "Este hospital no existe. Sirve para enseñar cómo se ve uno con compras cargadas.",
              ),
            ])
          Error(_) ->
            html.p([], [
              html.text(
                "No encontramos ninguna cifra publicada de este hospital. Se puede pedir por escrito, y tienen diez días para contestar.",
              ),
            ])
        },
        html.p([a.class("acciones")], [
          parts.link(
            route.Tell(hospital.id, ""),
            "placa llena",
            "Contar cómo me fue aquí",
          ),
          parts.link(
            route.Ask(hospital.id, ""),
            "placa",
            "Pedir explicaciones por escrito",
          ),
        ]),
      ]),
    ]),
    people(
      model,
      fn(tally) { tally.hospital == hospital.id },
      fn(own) { own.0 == hospital.id },
      fn(pair) { medicine_name(index, pair.1) },
      "Lo que encontró la gente en esta farmacia",
    ),
    html.section([a.class("hoja")], [
      parts.stamp(parts.Estimate),
      html.h2([], [html.text("Compras que ya tocaban")]),
      parts.purchases(
        model,
        "hospitals/" <> hospital.id,
        fn(id) { medicine_name(index, id) },
        [no_purchases(index, "de este hospital")],
      ),
    ]),
  ]
}

fn network(hospital: Hospital) -> String {
  case hospital.network {
    "MSP" -> "Ministerio de Salud"
    "IESS" -> "IESS"
    "" -> "Hospital inventado"
    other -> other
  }
}

fn no_purchases(index: Index, whose: String) -> Element(a) {
  html.p([], [
    html.text(case index.kind {
      bulletin.Sample ->
        "Esta copia de muestra no trae compras "
        <> whose
        <> ": inventarlas sería acusar a alguien de algo que no pasó."
      bulletin.Real ->
        "No hay suficientes compras "
        <> whose
        <> " en los datos abiertos para saber cada cuánto compra."
    }),
  ])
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
            "Si te toca hoy, pregunta en la farmacia aunque aquí salga que una compra va tarde: puede quedar de la anterior.",
          ),
        ]),
        html.p([a.class("acciones")], [
          parts.link(
            route.Tell("", medicine.id),
            "placa llena",
            "Contar si la encontré",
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
    html.section([a.class("hoja")], [
      parts.stamp(parts.Estimate),
      html.h2([], [html.text("Hospitales donde ya tocaba comprarla")]),
      parts.purchases(
        model,
        "medicines/" <> medicine.id,
        fn(id) { hospital_name(index, id) },
        [no_purchases(index, "de esta medicina")],
      ),
    ]),
  ]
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
  html.section([a.class("hoja")], [
    parts.stamp(parts.People),
    html.h2([], [html.text(title)]),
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
                model.today,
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
    |> result.unwrap(id)
  html.h3([], [parts.link(route.Medicine(id), "", name)])
}

fn hospital_name(index: Index, id: String) -> Element(a) {
  let name =
    bulletin.find_hospital(index, id)
    |> result.map(fn(h) { h.name })
    |> result.unwrap(id)
  html.h3([], [parts.link(route.Hospital(id), "", name)])
}
