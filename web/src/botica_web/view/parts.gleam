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
import gleam/option.{type Option, None, Some}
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

/// "Losartán 50 mg en Hospital Vicente Corral Moscoso", con sus dos enlaces.
pub fn pair_name(
  index: Index,
  hospital: String,
  medicine: String,
) -> Element(a) {
  let hospital_name =
    bulletin.find_hospital(index, hospital)
    |> result.map(fn(h) { h.name })
    |> result.unwrap(hospital)
  let medicine_name =
    bulletin.find_medicine(index, medicine)
    |> result.map(bulletin.medicine_label)
    |> result.unwrap(medicine)
  html.h3([], [
    link(route.Medicine(medicine), "", medicine_name),
    html.text(" en "),
    link(route.Hospital(hospital), "", hospital_name),
  ])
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

/// Una visita de quien está mirando.
pub fn kept_line(name: Element(a), report: Report, model: Model) -> Element(a) {
  let what = case report.outcome {
    report.Missing -> "No había."
    report.Partial -> "Te dieron una parte."
    report.Found -> "Te la dieron completa."
  }
  html.li([a.class("aviso propio")], [
    name,
    html.p([], [html.text(what)]),
    html.small([], [
      html.text(
        "Fuiste el "
        <> day.to_spanish(report.visited_on)
        <> case model.api {
          "" -> ". Solo lo ves tú, en este navegador."
          _ -> ". Lo contaste tú."
        },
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

// ---------------------------------------------------------------- fecha de los datos

/// Pasados estos días sin una revisión buena, la página avisa que algo dejó de funcionar.
const stale_after = 15

/// De cuándo son las compras que se están viendo.
pub fn dateline(index: Index, today: Day) -> Element(a) {
  let #(strong, text) = case index.kind, index.purchases_to {
    bulletin.Real, Some(newest) -> {
      let checked = ago(index.checked_on, today)
      case day.between(index.checked_on, today) > stale_after {
        True -> #(
          "Estas compras pueden estar viejas.",
          " Llegan hasta el "
            <> day.to_spanish(newest)
            <> " y la última revisión que salió bien fue "
            <> checked
            <> ".",
        )
        False -> #(
          "Compras públicas hasta el " <> day.to_spanish(newest) <> ".",
          " Revisadas " <> checked <> "; se revisan solas cada semana.",
        )
      }
    }
    _, _ -> #(
      "Aquí todavía no hay compras.",
      " Entran solas con la primera lectura de los contratos públicos.",
    )
  }
  html.p([a.class("estado")], [
    html.strong([], [html.text(strong)]),
    html.text(text),
  ])
}

// ---------------------------------------------------------------- compras

/// Cuántas compras se ven sin abrir el resto.
const at_a_glance = 6

/// Muestra las compras cuando llegan, o por qué no están.
pub fn with_entries(
  model: Model,
  file: String,
  show: fn(List(Entry)) -> Element(Message),
) -> Element(Message) {
  case entries(model, file) {
    Loading -> html.p([a.class("espera")], [html.text("Trayendo las compras…")])
    Failed ->
      html.p([a.class("espera")], [
        html.text("No se pudieron traer las compras. Recarga la página."),
      ])
    Loaded(entries) -> show(entries)
  }
}

pub fn entries(model: Model, file: String) -> Load(List(Entry)) {
  case list.key_find(state.entry_files(model), file) {
    Ok(load) -> load
    Error(_) -> Loading
  }
}

/// La última compra de cada una, de la más nueva a la más vieja.
pub fn newest(
  entries: List(Entry),
  name: fn(String) -> Element(Message),
  today: Day,
) -> Element(Message) {
  let lines =
    list.sort(entries, fn(x, y) { day.compare(y.last_on, x.last_on) })
    |> list.map(fn(entry) {
      html.li([], [
        name(entry.id),
        html.p([], [
          html.text(
            bought(entry.units, entry.last_on, today)
            <> case entry.unclear {
              True -> " El contrato no dice la concentración."
              False -> ""
            },
          ),
        ]),
        html.p([a.class("proceso")], [html.text(entry.process)]),
      ])
    })
  folded(lines)
}

/// Las primeras a la vista y el resto detrás de un botón.
fn folded(lines: List(Element(Message))) -> Element(Message) {
  let #(first, rest) = list.split(lines, at_a_glance)
  element.fragment([
    html.ul([a.class("compras oficiales")], first),
    case rest {
      [] -> element.none()
      _ ->
        html.details([], [
          html.summary([], [
            html.text(case rest {
              [_] -> "Ver una más"
              _ -> "Ver " <> int.to_string(list.length(rest)) <> " más"
            }),
          ]),
          html.ul([a.class("compras oficiales")], rest),
        ])
    },
  ])
}

/// Lo que se compró para la red después de la última compra del hospital, de lo más nuevo a lo más viejo.
pub fn supplied(
  entries: List(Entry),
  name: fn(String) -> Element(Message),
  today: Day,
) -> Element(Message) {
  list.filter_map(entries, fn(entry) {
    use supply <- result.map(option.to_result(entry.central, Nil))
    #(entry, supply)
  })
  |> list.sort(fn(x, y) { day.compare({ y.1 }.on, { x.1 }.on) })
  |> list.map(fn(pair) {
    let #(entry, supply) = pair
    html.li([], [
      name(entry.id),
      html.p([], [
        html.text(
          bought(supply.units, supply.on, today)
          <> case supply.by {
            bulletin.Ministry -> ""
            bulletin.Company -> " Lo compró AIL E.P."
          }
          <> case entry.unclear || supply.medicine == entry.id {
            True -> ""
            False -> " El contrato no dice la concentración."
          }
          <> " La última del hospital fue el "
          <> day.to_spanish(entry.last_on)
          <> ".",
        ),
      ]),
      html.p([a.class("proceso")], [html.text(supply.process)]),
    ])
  })
  |> folded
}

pub fn bought(units: Option(Int), on: Day, today: Day) -> String {
  case units {
    None -> "Sin cantidad detallada, el "
    Some(1) -> "1 unidad, el "
    Some(units) -> say.thousands(units) <> " unidades, el "
  }
  <> day.to_spanish(on)
  <> " ("
  <> ago(on, today)
  <> ")."
}

/// Las que pasaron su plazo de siempre sin otra compra.
pub fn overdue(
  entries: List(Entry),
  name: fn(String) -> Element(Message),
  today: Day,
) -> Element(Message) {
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

pub fn purchase_sentence(entry: Entry, today: Day) -> String {
  let last = "La última fue el " <> day.to_spanish(entry.last_on) <> "."
  case entry.every_days, entry.due_on {
    Some(days), Some(due_on) -> {
      let habit = "Suele comprar cada " <> every(days) <> ". " <> last
      case day.between(due_on, today) {
        gap if entry.late && gap > 1 ->
          habit <> " Tocaba otra hace " <> day.duration(gap) <> "."
        gap if gap < 0 ->
          habit <> " La próxima tocaría en " <> day.duration(-gap) <> "."
        _ -> habit <> " Toca por estos días."
      }
    }
    _, _ -> last
  }
}

fn every(days: Int) -> String {
  case day.duration(days) {
    "1 meses" | "30 días" -> "mes"
    other -> other
  }
}
