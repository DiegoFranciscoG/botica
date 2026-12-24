//// Piezas que se repiten: rótulos, frascos, tirillas de avisos y de compras.

import botica_core/bulletin.{type Entry, type Index}
import botica_core/day.{type Day}
import botica_core/report.{type Report, type Tally}
import botica_web/route.{type Route}
import botica_web/say
import botica_web/state.{
  type Load, type Message, type Model, Failed, Loaded, Loading,
}
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import lustre/attribute as a
import lustre/element.{type Element}
import lustre/element/html

/// De dónde sale un dato. Cada clase tiene su color en toda la página.
pub type Origin {
  Official
  People
  Estimate
}

pub fn stamp(origin: Origin) -> Element(a) {
  let #(class, text) = case origin {
    Official -> #("sello oficial", "Oficial")
    People -> #("sello gente", "Lo cuenta la gente")
    Estimate -> #("sello calculo", "Lo calcula botica")
  }
  html.span([a.class(class)], [html.text(text)])
}

pub fn link(to: Route, class: String, text: String) -> Element(a) {
  html.a([a.href(route.href(to)), a.class(class)], [html.text(text)])
}

/// El título de cada página recibe el foco al llegar.
pub fn heading(children: List(Element(a))) -> Element(a) {
  html.h1([a.tabindex(-1)], children)
}

pub fn jar(percent: Float) -> Element(a) {
  html.img([
    a.src(say.jar(percent)),
    a.alt(""),
    a.width(440),
    a.height(501),
    a.attribute("decoding", "async"),
  ])
}

/// Frascos con rótulo, uno al lado del otro. En pantallas anchas se ve solo el principal.
pub fn niche(jars: List(#(String, Float)), main: Int) -> Element(a) {
  html.div(
    [a.class("nicho")],
    list.index_map(jars, fn(entry, index) {
      html.figure(
        [
          a.class(case index == main {
            True -> "principal"
            False -> ""
          }),
        ],
        [
          jar(entry.1),
          html.figcaption([a.class("etiqueta")], [
            html.span([], [html.text(entry.0)]),
            html.b([], [html.text(say.percent(entry.1))]),
          ]),
        ],
      )
    }),
  )
}

pub fn empty_niche() -> Element(a) {
  html.div([a.class("nicho vacante")], [empty_shelf()])
}

fn empty_shelf() -> Element(a) {
  html.img([
    a.src("mueble/sin-dato.webp"),
    a.alt(""),
    a.width(440),
    a.height(501),
  ])
}

/// Enlace a la fuente, con su fecha.
pub fn source(index: Index, id: String) -> Element(a) {
  case bulletin.find_source(index, id) {
    Error(_) -> element.none()
    Ok(source) ->
      html.a([a.href(source.url), a.rel("noopener"), a.class("fuente")], [
        html.text(source.publisher <> ", " <> published(source.published_on)),
      ])
  }
}

fn published(text: String) -> String {
  day.parse(text) |> result.map(day.to_spanish) |> result.unwrap(text)
}

// ---------------------------------------------------------------- avisos

pub fn tally_line(name: Element(a), tally: Tally, today: Day) -> Element(a) {
  html.li([a.class("aviso")], [
    name,
    html.p([], [html.text(report.sentence(tally))]),
    case tally {
      report.Waiting(..) -> element.none()
      report.Confirmed(last_visit:, ..) ->
        html.small([], [html.text("Última visita: " <> ago(last_visit, today))])
    },
  ])
}

pub fn kept_line(name: Element(a), report: Report, today: Day) -> Element(a) {
  let what = case report.outcome {
    report.Missing -> "Contaste que no había."
    report.Partial -> "Contaste que te dieron una parte."
    report.Found -> "Contaste que sí te la dieron."
  }
  html.li([a.class("aviso propio")], [
    name,
    html.p([], [html.text(what)]),
    html.small([], [
      html.text(
        "Fuiste "
        <> ago(report.visited_on, today)
        <> ". Solo se ve en este navegador.",
      ),
    ]),
  ])
}

pub fn ago(then: Day, today: Day) -> String {
  case day.between(then, today) {
    0 -> "hoy"
    1 -> "ayer"
    days -> "hace " <> day.duration(days)
  }
}

// ---------------------------------------------------------------- compras

pub fn purchases(
  model: Model,
  file: String,
  name: fn(String) -> Element(Message),
  nothing: List(Element(Message)),
) -> Element(Message) {
  case entries(model, file) {
    Loading -> html.p([a.class("espera")], [html.text("Trayendo las compras…")])
    Failed ->
      html.p([a.class("espera")], [
        html.text("No se pudieron traer las compras. Recarga la página."),
      ])
    Loaded([]) -> html.div([a.class("nada")], nothing)
    Loaded(entries) -> {
      let #(late, on_time) = list.partition(entries, fn(e) { e.late })
      html.div([], [
        table(late, name, model.today),
        case on_time {
          [] -> element.none()
          _ ->
            html.details([], [
              html.summary([], [
                html.text("Ver " <> count(list.length(on_time)) <> " a tiempo"),
              ]),
              table(on_time, name, model.today),
            ])
        },
      ])
    }
  }
}

fn count(number: Int) -> String {
  case number {
    1 -> "la compra que va"
    _ -> "las " <> int.to_string(number) <> " que van"
  }
}

pub fn entries(model: Model, file: String) -> Load(List(Entry)) {
  case list.key_find(state.entry_files(model), file) {
    Ok(load) -> load
    Error(_) -> Loading
  }
}

fn table(
  entries: List(Entry),
  name: fn(String) -> Element(Message),
  today: Day,
) -> Element(Message) {
  case entries {
    [] -> html.p([a.class("nada")], [html.text("Ninguna compra va tarde.")])
    _ ->
      html.ul(
        [a.class("compras")],
        list.map(entries, fn(entry) {
          html.li([], [
            name(entry.id),
            html.p([], [html.text(purchase_sentence(entry, today))]),
            case entry.risk {
              None -> element.none()
              Some(risk) ->
                html.p([a.class("riesgo")], [
                  html.strong([], [html.text(int.to_string(risk))]),
                  html.text(
                    " de cada 100 casos así seguían sin compra tres meses después.",
                  ),
                ])
            },
          ])
        }),
      )
  }
}

pub fn purchase_sentence(entry: Entry, today: Day) -> String {
  let habit =
    "Se compra cada "
    <> every(entry.every_days)
    <> " y la última fue el "
    <> day.to_spanish(entry.last_on)
    <> "."
  case entry.late, day.between(entry.due_on, today) {
    True, gap if gap > 1 ->
      habit <> " Tocaba otra hace " <> day.duration(gap) <> "."
    _, gap if gap < 0 ->
      habit <> " La próxima tocaría en " <> day.duration(-gap) <> "."
    _, _ -> habit <> " Toca por estos días."
  }
}

fn every(days: Int) -> String {
  case day.duration(days) {
    "1 meses" | "30 días" -> "mes"
    other -> other
  }
}
