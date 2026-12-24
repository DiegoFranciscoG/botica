//// Cómo sabemos lo que decimos, y qué tan seguido se equivoca el cálculo.

import botica_core/bulletin.{type Bin, type Index, type Model as Forecast}
import botica_core/day
import botica_web/say
import botica_web/state.{type Message}
import botica_web/view/parts
import gleam/float
import gleam/int
import gleam/list
import lustre/attribute as a
import lustre/element.{type Element}
import lustre/element/html
import lustre/element/svg

pub fn view(index: Index) -> List(Element(Message)) {
  [
    html.section([a.class("hoja metodo")], [
      parts.heading([html.text("Cómo sabemos lo que decimos")]),
      stretch("Lo oficial llega tarde y por partes", [
        html.text(
          "El Ministerio de Salud mide el abastecimiento de sus hospitales, pero no mantiene una página donde consultarlo. Lo que hay aquí viene de informes suyos que publicó la prensa, cada uno con su fecha. Dos medios que citan el mismo corte de diciembre de 2025 dan promedios distintos (54% y cerca de 45%), así que tómalos como una idea del tamaño del problema.",
        ),
      ]),
      stretch("La gente cuenta sin decir quién es", [
        html.text(
          "De cada aviso se guarda el hospital, la medicina, qué pasó y qué día. Para no contar dos veces a la misma persona se guarda también una huella de su conexión, hecha de forma que no se puede deshacer ni comparar entre medicinas. Se borra a las tres semanas. Desde una misma conexión cuentan dos personas como mucho, para que nadie pueda llenar esto solo.",
        ),
      ]),
      stretch("botica mira cada cuánto se compra", [
        html.text(
          "Los contratos públicos dicen qué compró cada hospital y cuándo. Con eso se sabe cada cuánto repite una compra y cuándo tocaría la siguiente. Después se busca en la historia de todos los hospitales qué pasó en casos parecidos: de ahí sale el “75 de cada 100”. Una compra puede ir tarde y quedar medicina en la bodega; por eso no decimos que falta, decimos que ya tocaba.",
        ),
      ]),
    ]),
    forecast(index, index.model),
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
              "Qué llegó por transferencia, donación o compra centralizada a nombre de otra entidad.",
            ),
          ]),
          html.li([], [
            html.text(
              "Qué medicina te sirve en lugar de otra. Eso lo decide quien te atiende.",
            ),
          ]),
        ]),
      ]),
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
          <> ", con compras hasta el "
          <> day.to_spanish(index.purchases_to)
          <> ".",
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

fn forecast(index: Index, model: Forecast) -> Element(a) {
  html.section([a.class("examen")], [
    html.div([], [
      parts.stamp(parts.Estimate),
      html.h2([], [
        html.text(case model.published {
          True ->
            "Le gana a la regla simple por "
            <> say.decimal(model.skill *. 100.0)
            <> "%."
          False -> "Todavía no acierta lo suficiente, así que no se muestra."
        }),
      ]),
      case index.kind {
        bulletin.Sample ->
          html.p([], [
            html.strong([], [
              html.text(
                "Este resultado es con compras inventadas. Con las reales puede salir otro, y si no pasa el examen el cálculo no se muestra.",
              ),
            ]),
          ])
        bulletin.Real -> element.none()
      },
      html.p([], [
        html.text(
          "La regla simple es contar los días de retraso. El examen se hizo con "
          <> say.thousands(model.cases)
          <> " casos de "
          <> int.to_string(model.hospitals)
          <> " hospitales, de fechas que el cálculo no había visto. La ventaja está entre "
          <> say.decimal(model.skill_low *. 100.0)
          <> "% y "
          <> say.decimal(model.skill_high *. 100.0)
          <> "%, y es pequeña: sirve para ordenar por dónde preguntar primero, no para asegurar nada.",
        ),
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
    calibration(model.calibration),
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
