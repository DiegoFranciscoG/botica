//// Cómo sabemos lo que decimos, y qué tan seguido se equivoca el cálculo.

import botica_core/bulletin.{type Bin, type Index, type Model as Forecast}
import botica_core/day
import botica_web/route
import botica_web/say
import botica_web/state.{type Message, type Model as Page}
import botica_web/view/parts
import gleam/bool
import gleam/dict
import gleam/float
import gleam/int
import gleam/list
import gleam/option.{None, Some}
import gleam/result
import lustre/attribute as a
import lustre/element.{type Element}
import lustre/element/html
import lustre/element/svg

pub fn view(page: Page, index: Index) -> List(Element(Message)) {
  [
    html.section([a.class("hoja metodo")], [
      parts.heading([html.text("Cómo sabemos lo que decimos")]),
      stretch("Lo oficial llega tarde y por partes", [
        html.text(
          "El Ministerio de Salud mide el abastecimiento de sus hospitales, pero no lo publica en un portal de datos abiertos. Los porcentajes de aquí vienen de informes internos que sacó la prensa: se copian a mano y cada uno lleva su mes. Dos medios que citan el mismo corte de diciembre de 2025 dan promedios distintos (54% y cerca de 45%), así que tómalos como una idea del tamaño del problema.",
        ),
      ]),
      stretch("Las compras se leen solas", [
        html.text(
          "Cada semana un programa pregunta si hay contratos nuevos en los datos abiertos del SERCOP, que se renuevan más o menos una vez al mes. Si los hay, los lee completos y rehace la página. Si algo sale mal se queda la última lectura buena, y la fecha lo dice.",
        ),
      ]),
      case page.api {
        "" ->
          stretch("Tus visitas son tuyas", [
            html.text(
              "Lo que anotas se guarda en tu navegador: el hospital, la medicina, qué pasó y qué día. Nadie más lo ve y puedes borrarlo. El código trae un servidor para juntar lo que cuentan varias personas; esta copia no lo tiene encendido.",
            ),
          ])
        _ ->
          stretch("La gente cuenta sin decir quién es", [
            html.text(
              "De cada aviso se guarda el hospital, la medicina, qué pasó y qué día. Para no contar dos veces a la misma persona se guarda también una huella de su conexión, hecha de forma que no se puede deshacer ni comparar entre medicinas. Se borra a las tres semanas. Desde una misma conexión cuentan dos personas como mucho, para que nadie pueda llenar esto solo.",
            ),
          ])
      },
      stretch("botica mira cada cuánto se compra", [
        html.text(
          "Los contratos públicos dicen qué compró cada hospital y cuándo. Con tres compras o más se sabe cada cuánto repite y cuándo tocaría la siguiente. Una compra puede ir tarde y quedar medicina en la bodega; por eso no decimos que falta, decimos que no ha vuelto a comprar. Si un hospital lleva seis meses sin contratos propios de medicinas, o se le atrasa casi todo a la vez, no señalamos ninguna.",
        ),
      ]),
      case index.central {
        None -> element.none()
        Some(buyer) ->
          stretch("Lo que compra el Ministerio cuenta para sus hospitales", [
            html.text(
              "En los hospitales, distritos y zonas del Ministerio de Salud se mira también qué compró ",
            ),
            parts.link(route.Hospital(buyer), "", "la matriz"),
            case index.company {
              None -> element.none()
              Some(company) ->
                element.fragment([
                  html.text(" y "),
                  parts.link(route.Hospital(company), "", "AIL E.P."),
                  html.text(
                    ", la empresa pública que el Gobierno creó en mayo de 2026 para abastecer a esa red",
                  ),
                ])
            },
            html.text(
              ". Si alguno compró una medicina después que el hospital, ya no sale como atrasada. El contrato dice cuánto se compró para toda la red y no cuánto le tocó a cada uno.",
            ),
          ])
      },
      case index.gaps {
        [] -> element.none()
        gaps ->
          stretch("A la fuente le faltan meses", [
            html.text(
              "A la copia pública de los contratos le faltan las órdenes de catálogo de "
              <> say.lately(gaps)
              <> ". Los números de orden saltan de un mes al siguiente, o sea que se hicieron y no están. En vez de dar por hecho que un hospital no compró, el plazo empieza a contar cuando termina el último mes que falta.",
            ),
          ])
      },
    ]),
    case index.model {
      Some(forecast) -> exam(forecast)
      None -> no_exam_yet()
    },
    html.section([a.class("hoja metodo")], [
      html.div([a.class("tramo")], [
        html.h2([], [html.text("Lo que botica no sabe")]),
        html.ul([a.class("puntos")], [
          html.li([], [
            html.text(
              "Cuánto hay hoy en una bodega. Ningún hospital lo publica al día.",
            ),
          ]),
          html.li([], [
            html.text(
              "Qué llegó por transferencia o donación, y a qué hospital fue lo que compró el Ministerio.",
            ),
          ]),
          html.li([], [
            html.text(
              "Qué medicina te sirve en lugar de otra. Eso lo decide quien te atiende.",
            ),
          ]),
        ]),
      ]),
      reading(index),
      html.h2([], [html.text("De dónde sale cada cosa")]),
      html.ul(
        [a.class("fuentes")],
        list.map(index.sources, fn(source) {
          html.li([], [
            html.a([a.href(source.url), a.rel("noopener")], [
              html.text(source.title),
            ]),
            html.span([], [html.text(source.publisher)]),
          ])
        }),
      ),
      html.p([a.class("nota")], [
        html.text(
          "Boletín armado el "
          <> day.to_spanish(index.generated_on)
          <> case index.purchases_to {
            Some(newest) ->
              ", con compras hasta el "
              <> day.to_spanish(newest)
              <> ". Última revisión: "
              <> day.to_spanish(index.checked_on)
              <> "."
            None -> ", todavía sin compras."
          },
        ),
      ]),
    ]),
  ]
}

fn stretch(title: String, text: List(Element(a))) -> Element(a) {
  html.div([a.class("tramo")], [
    html.h2([], [html.text(title)]),
    html.p([], text),
  ])
}

/// Qué pasó con cada renglón de los contratos. Lo que se deja fuera también se cuenta.
fn reading(index: Index) -> Element(a) {
  let count = fn(key) { dict.get(index.reading, key) |> result.unwrap(0) }
  let line = fn(number, text) {
    use <- bool.guard(number == 0, element.none())
    html.li([], [
      html.strong([], [html.text(say.thousands(number))]),
      html.text(" " <> text),
    ])
  }
  case count("kept") {
    0 -> element.none()
    kept ->
      html.div([a.class("tramo")], [
        html.h2([], [html.text("Qué se leyó en los contratos")]),
        html.ul([a.class("puntos")], [
          line(
            count("items"),
            "renglones con código de producto farmacéutico o sin código, de todas las entidades del Estado.",
          ),
          line(
            kept,
            "eran medicinas de la lista oficial y son los que se usan.",
          ),
          line(
            count("not_in_the_list"),
            "son medicinas que compró una entidad de salud y no están en la lista oficial.",
          ),
          line(
            count("unnamed"),
            "dicen “medicamentos” y no de cuáles, ni en el renglón ni en el título del proceso.",
          ),
          line(
            count("supplies") + count("not_a_medicine"),
            "los compró una entidad de salud y no son medicinas: guantes, reactivos, útiles.",
          ),
          line(
            count("which_strength"),
            "nombran una medicina sin decir la concentración. Se muestran así, con el nombre a secas, y no entran en los plazos.",
          ),
          line(
            count("bad_date") + count("no_quantity"),
            "traían una fecha imposible o venían sin cantidad.",
          ),
        ]),
      ])
  }
}

fn no_exam_yet() -> Element(a) {
  html.section([a.class("examen")], [
    html.div([], [
      parts.stamp(parts.Estimate),
      html.h2([], [html.text("El cálculo de riesgo todavía no da examen.")]),
      html.p([], [
        html.text(
          "Hay un cálculo que estima cuántas compras atrasadas seguirán sin llegar en tres meses. Primero se leen los contratos, después se prueba con fechas que no ha visto, y solo si acierta más que contar los días aparece en la página.",
        ),
      ]),
    ]),
  ])
}

fn exam(model: Forecast) -> Element(a) {
  let #(title, meaning) = case model.published {
    True -> #(
      "Le gana a la regla simple por "
        <> say.decimal(model.skill *. 100.0)
        <> "%.",
      " Sirve para ordenar por dónde preguntar primero, no para asegurar nada.",
    )
    False -> #(
      "El cálculo de riesgo no pasó el examen, así que no se muestra.",
      " Se vuelve a examinar solo cada vez que entran contratos nuevos.",
    )
  }
  html.section([a.class("examen")], [
    html.div([], [
      parts.stamp(parts.Estimate),
      html.h2([], [html.text(title)]),
      html.p([], [
        html.text(
          "El cálculo estima cuántas compras atrasadas seguirán sin llegar en tres meses. La regla simple es contar los días de retraso.",
        ),
        case model.cases {
          0 -> element.none()
          cases ->
            html.text(
              " El examen se hizo con "
              <> say.thousands(cases)
              <> " casos de "
              <> say.thousands(model.hospitals)
              <> " entidades, de fechas que el cálculo no había visto. La diferencia está entre "
              <> say.decimal(model.skill_low *. 100.0)
              <> "% y "
              <> say.decimal(model.skill_high *. 100.0)
              <> "%.",
            )
        },
        html.text(meaning),
      ]),
      case model.reasons {
        [] -> element.none()
        reasons ->
          html.ul(
            [a.class("puntos")],
            list.map(reasons, fn(reason) { html.li([], [html.text(reason)]) }),
          )
      },
    ]),
    case model.calibration {
      [] -> element.none()
      bins -> calibration(bins)
    },
  ])
}

/// Lo que dijo frente a lo que pasó. Sobre la diagonal, el cálculo dijo la verdad.
fn calibration(bins: List(Bin)) -> Element(a) {
  let n = fn(value) { float.to_string(float.to_precision(value, 1)) }
  let x = fn(share: Float) { 40.0 +. share *. 280.0 }
  let y = fn(share: Float) { 300.0 -. share *. 280.0 }
  let most = list.fold(bins, 1, fn(most, bin) { int.max(most, bin.cases) })
  html.figure([], [
    svg.svg([a.attribute("viewBox", "0 0 330 340"), a.aria_hidden(True)], [
      svg.path([a.class("eje"), a.attribute("d", "M40 20V300H320")]),
      svg.path([a.class("diagonal"), a.attribute("d", "M40 300 320 20")]),
      svg.text([a.attribute("x", "40"), a.attribute("y", "322")], "0"),
      svg.text(
        [
          a.attribute("x", "320"),
          a.attribute("y", "322"),
          a.attribute("text-anchor", "end"),
        ],
        "dijo 100",
      ),
      svg.text(
        [
          a.attribute("x", "46"),
          a.attribute("y", "30"),
        ],
        "pasó 100",
      ),
      ..list.map(bins, fn(bin) {
        let assert Ok(share) =
          float.square_root(int.to_float(bin.cases) /. int.to_float(most))
        svg.circle([
          a.attribute("cx", n(x(bin.said))),
          a.attribute("cy", n(y(bin.happened))),
          a.attribute("r", n(4.0 +. share *. 18.0)),
        ])
      })
    ]),
    html.figcaption([], [
      html.text(
        "Cada círculo junta casos parecidos; el grande tiene más. Cerca de la raya, lo que dijo el cálculo es lo que terminó pasando.",
      ),
    ]),
    html.table([], [
      html.thead([], [
        html.tr([], [
          html.th([a.scope("col")], [html.text("Dijo")]),
          html.th([a.scope("col")], [html.text("Pasó")]),
          html.th([a.scope("col")], [html.text("Casos")]),
        ]),
      ]),
      html.tbody(
        [],
        list.map(bins, fn(bin) {
          html.tr([], [
            html.td([], [html.text(say.percent(bin.said *. 100.0) <> "%")]),
            html.td([], [html.text(say.percent(bin.happened *. 100.0) <> "%")]),
            html.td([], [html.text(say.thousands(bin.cases))]),
          ])
        }),
      ),
    ]),
  ])
}
