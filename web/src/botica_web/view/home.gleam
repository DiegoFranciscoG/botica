//// La portada: la percha vacía, el mueble de las provincias y la proporción de lo que falta.

import botica_core/bulletin.{type Index, type Province}
import botica_core/report
import botica_web/picker
import botica_web/route
import botica_web/say
import botica_web/state.{
  type Message, type Model, Loaded, MeasureChosen, Searched,
}
import botica_web/view/parts
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/order
import lustre/attribute as a
import lustre/element.{type Element}
import lustre/element/html
import lustre/event

/// Cajas de paracetamol de 500 mg al 31 de agosto de 2025 y las que hacían falta (Primicias, 29 de
/// octubre de 2025).
const had = 822

const needed = 4_300_000

pub fn view(model: Model) -> List(Element(Message)) {
  [
    shelf(model),
    case model.index {
      Loaded(index) ->
        element.fragment([
          parts.dateline(index, model.today),
          cabinet(model, index),
          proportion(index),
          recent(model, index),
          people(model, index),
          origins(model),
        ])
      state.Loading ->
        html.p([a.class("espera")], [html.text("Abriendo el mueble…")])
      state.Failed ->
        html.p([a.class("espera")], [
          html.text("No se pudo abrir el boletín. Recarga la página."),
        ])
    },
  ]
}

fn shelf(model: Model) -> Element(Message) {
  let #(choices, empty) = case model.index {
    Loaded(index) -> #(
      state.search_choices(index, model.search.text),
      "No está en la lista oficial. Prueba con el nombre genérico.",
    )
    _ -> #([], "Un momento, se está abriendo la lista.")
  }
  html.section([a.class("percha")], [
    html.picture([], [
      html.source([
        a.attribute("media", "(max-width: 760px)"),
        a.attribute(
          "srcset",
          "portada/alto-720.webp 720w, portada/alto-1080.webp 1080w",
        ),
        a.attribute("sizes", "100vw"),
        a.width(1080),
        a.height(1858),
      ]),
      html.img([
        a.src("portada/ancho-1440.webp"),
        a.attribute(
          "srcset",
          "portada/ancho-1440.webp 1440w, portada/ancho-2400.webp 2400w",
        ),
        a.attribute("sizes", "100vw"),
        a.width(2400),
        a.height(1350),
        a.attribute("fetchpriority", "high"),
        a.alt(
          "Una percha de botica con frascos de porcelana. En el lugar del paracetamol solo quedan los círculos limpios que dejaron los frascos en el polvo.",
        ),
      ]),
    ]),
    html.div([a.class("hueco")], [
      parts.heading([html.text("Aquí iba el paracetamol.")]),
      html.p([], [
        html.text(
          "El 31 de agosto de 2025 el Ministerio de Salud tenía 822 cajas. Necesitaba 4,3 millones.",
        ),
      ]),
    ]),
    html.div([a.class("rotulo-buscar")], [
      html.label([a.for("buscar")], [html.text("¿Qué medicina te falta a ti?")]),
      picker.view(model.search, id: "buscar", choices:, empty:, attributes: [
        a.placeholder("losartán, insulina, Portoviejo"),
      ])
        |> element.map(Searched),
    ]),
  ])
}

// ---------------------------------------------------------------- mueble

fn cabinet(model: Model, index: Index) -> Element(Message) {
  let value = fn(province: Province) {
    case model.vital {
      True -> province.vital
      False -> province.essential
    }
  }
  html.section([a.class("mueble"), a.aria_labelledby("mueble-titulo")], [
    html.header([], [
      html.h2([a.id("mueble-titulo")], [
        html.text(say.cabinet_headline(index.provinces, value)),
      ]),
      html.div(
        [a.class("medida"), a.role("group"), a.aria_label("Qué medicinas")],
        [
          measure("Esenciales", !model.vital, False),
          measure("Vitales", model.vital, True),
        ],
      ),
      html.p([], [
        html.text(case model.vital {
          True ->
            "Cada frasco llega hasta donde llega el abastecimiento de medicinas vitales, las que mantienen a alguien con vida."
          False ->
            "Cada frasco llega hasta donde llega el abastecimiento de medicinas esenciales, las de las enfermedades más comunes."
        }),
        html.text(case list.first(index.provinces) {
          Ok(province) ->
            " Corte de "
            <> say.month(province.month)
            <> ", el último que encontramos."
          Error(_) -> ""
        }),
      ]),
    ]),
    html.ul(
      [a.class("casilleros")],
      index.provinces
        |> list.sort(fn(x, y) {
          // El orden del teclado es el del mueble ancho: de izquierda a derecha y de arriba abajo.
          int.compare(x.wide.1, y.wide.1)
          |> order.break_tie(int.compare(x.wide.0, y.wide.0))
        })
        |> list.map(cubby(_, value)),
    ),
    html.p([a.class("pie-mueble")], [
      parts.stamp(parts.Official),
      html.span([], [
        html.text("Informe interno del Ministerio de Salud, publicado por "),
        case list.first(index.provinces) {
          Ok(province) -> parts.source(index, province.source)
          Error(_) -> element.none()
        },
        html.text(". Las provincias están puestas más o menos como en el mapa."),
      ]),
    ]),
  ])
}

fn measure(text: String, chosen: Bool, vital: Bool) -> Element(Message) {
  html.button(
    [
      a.type_("button"),
      a.class("placa"),
      a.aria_pressed(case chosen {
        True -> "true"
        False -> "false"
      }),
      event.on_click(MeasureChosen(vital:)),
    ],
    [html.text(text)],
  )
}

fn cubby(province: Province, value: fn(Province) -> Float) -> Element(Message) {
  let percent = value(province)
  html.li(
    [
      a.style("--ancho", place(province.wide)),
      a.style("--alto", place(province.tall)),
    ],
    [
      html.a([a.href(route.href(route.Province(province.id)))], [
        parts.jar(percent),
        html.span([a.class("etiqueta")], [
          html.span([], [html.text(province.name)]),
          html.b([], [
            html.text(say.percent(percent)),
            html.span([a.class("oculto")], [html.text(" por ciento")]),
          ]),
        ]),
      ]),
    ],
  )
}

fn place(spot: #(Int, Int)) -> String {
  int.to_string(spot.1) <> " / " <> int.to_string(spot.0)
}

// ---------------------------------------------------------------- proporción

/// Las dos áreas están en la misma escala: el cuadrito mide lo que mide 822 frente a 4,3 millones.
fn proportion(index: Index) -> Element(Message) {
  let assert Ok(side) =
    float.square_root(int.to_float(had) /. int.to_float(needed))
  html.section(
    [a.class("proporcion"), a.style("--lado", float.to_string(side))],
    [
      html.div([a.class("falta")], [
        html.h2([], [
          html.text("Todo este rosado son las cajas que hacían falta."),
        ]),
        html.p([a.class("habia")], [
          html.i([a.class("cuadrito")], []),
          html.text("Este cuadrito son las que había."),
        ]),
      ]),
      html.p([a.class("nota")], [
        html.text(
          say.thousands(had)
          <> " cajas de paracetamol de 500 mg contra "
          <> say.thousands(needed)
          <> ", dibujadas a la misma escala. Lo publicó ",
        ),
        parts.source(index, "primicias-cajas"),
        html.text("."),
      ]),
    ],
  )
}

// ---------------------------------------------------------------- compras

/// Solo existe cuando hay compras leídas.
fn recent(model: Model, index: Index) -> Element(Message) {
  case index.recent {
    [] -> element.none()
    recent ->
      html.section([a.class("hoja llegadas")], [
        parts.stamp(parts.Official),
        html.h2([], [html.text("Lo último que se compró")]),
        html.ul(
          [a.class("compras oficiales")],
          list.map(recent, fn(one) {
            html.li([], [
              parts.pair_name(index, one.hospital, one.medicine),
              html.p([], [
                html.text(parts.bought(one.units, one.bought_on, model.today)),
              ]),
              html.p([a.class("proceso")], [html.text(one.process)]),
            ])
          }),
        ),
        html.p([a.class("nota")], [
          html.text(
            "Una compra no es una entrega: entre el contrato y la farmacia pueden pasar semanas. ",
          ),
          parts.source(index, "sercop-ocds"),
        ]),
      ])
  }
}

// ---------------------------------------------------------------- gente

fn people(model: Model, index: Index) -> Element(Message) {
  let confirmed =
    dict.values(model.reports)
    |> list.filter_map(fn(tally) {
      case tally {
        report.Confirmed(last_visit:, ..) -> Ok(#(last_visit, tally))
        report.Waiting(..) -> Error(Nil)
      }
    })
    |> list.sort(fn(x, y) { state.compare_days(y.0, x.0) })
    |> list.take(6)
    |> list.map(fn(pair) { pair.1 })
  let #(question, why, action) = case model.api {
    "" -> #(
      "¿No te la dieron? Anótalo.",
      "La fecha y lo que te contestaron se olvidan rápido. Anotado queda en tu navegador, nadie más lo ve, y la carta al hospital lo pone por ti.",
      "Anotar mi visita",
    )
    _ -> #(
      "¿Saliste de la farmacia con la receta entera?",
      "El Ministerio mide cada varios meses. Quien sabe si hoy hay una medicina es quien acaba de pedirla.",
      "Contar cómo me fue",
    )
  }
  html.section([a.class("ventanilla")], [
    html.div([], [
      case model.api {
        "" -> element.none()
        _ -> parts.stamp(parts.People)
      },
      html.h2([], [html.text(question)]),
      html.p([], [html.text(why)]),
      parts.link(route.Tell("", ""), "placa llena", action),
    ]),
    case confirmed, model.kept, model.api {
      [], [], "" ->
        html.p([a.class("nada")], [
          html.text("Todavía no has anotado ninguna visita."),
        ])
      [], [], _ ->
        html.p([a.class("nada")], [
          html.text(
            "Todavía no hay tres personas que coincidan en un hospital y una medicina. Con tres avisos aparece aquí.",
          ),
        ])
      _, _, _ ->
        html.ul(
          [a.class("avisos"), a.aria_live("polite")],
          list.append(
            list.map(confirmed, fn(tally) {
              parts.tally_line(
                parts.pair_name(index, tally.hospital, tally.medicine),
                tally,
                model.today,
              )
            }),
            list.map(model.kept |> list.take(3), fn(own) {
              parts.kept_line(
                parts.pair_name(index, own.hospital, own.medicine),
                own,
                model,
              )
            }),
          ),
        )
    },
  ])
}

// ---------------------------------------------------------------- de dónde sale

fn origins(model: Model) -> Element(a) {
  html.section([a.class("origenes")], [
    html.h2([], [html.text("Cada dato dice de quién es.")]),
    html.ol([], [
      html.li([a.class("oficial")], [
        parts.stamp(parts.Official),
        html.p([], [
          html.text(
            "Lo dijo el Ministerio o está en un contrato público. Lleva fecha, porque un porcentaje de hace seis meses no cuenta lo que pasa hoy.",
          ),
        ]),
      ]),
      case model.api {
        "" -> element.none()
        _ ->
          html.li([a.class("gente")], [
            parts.stamp(parts.People),
            html.p([], [
              html.text(
                "Tres personas distintas pasaron por la misma farmacia y contaron lo que les dieron. A las tres semanas deja de contar.",
              ),
            ]),
          ])
      },
      html.li([a.class("calculo")], [
        parts.stamp(parts.Estimate),
        html.p([], [
          html.text(
            "Cada cuánto compra un hospital sale de sus contratos anteriores, y de ahí cuándo tocaría la siguiente. Que ya tocara no prueba que falte: dice por dónde preguntar.",
          ),
        ]),
      ]),
    ]),
    parts.link(route.Method, "seguir", "Ver cómo se calcula y qué no sabemos"),
  ])
}
