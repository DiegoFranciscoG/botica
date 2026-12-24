//// Marco de la página: cabecera, contenido según la dirección y pie.

import botica_core/bulletin.{type Index}
import botica_web/route
import botica_web/state.{type Message, type Model, Failed, Loaded, Loading}
import botica_web/view/ask
import botica_web/view/home
import botica_web/view/method
import botica_web/view/parts
import botica_web/view/place
import botica_web/view/tell
import lustre/attribute as a
import lustre/element.{type Element}
import lustre/element/html
import lustre/event

pub fn page(model: Model) -> Element(Message) {
  let class = case model.route {
    route.Home -> "portada"
    _ -> "interior"
  }
  html.div([a.class(class)], [
    html.a(
      [
        a.class("saltar"),
        a.href("#contenido"),
        event.on_click(state.SkipPressed) |> event.prevent_default,
      ],
      [html.text("Ir al contenido")],
    ),
    header(model),
    html.main([a.id("contenido")], case model.route {
      route.Home -> home.view(model)
      _ -> inner(model)
    }),
    footer(),
  ])
}

fn inner(model: Model) -> List(Element(Message)) {
  case model.index {
    Loading -> [html.p([a.class("espera")], [html.text("Abriendo el mueble…")])]
    Failed -> [
      html.p([a.class("espera")], [
        html.text("No se pudo abrir el boletín. Recarga la página."),
      ]),
    ]
    Loaded(index) ->
      case content(model, index) {
        Ok(content) -> [parts.dateline(index, model.today), ..content]
        Error(Nil) -> [lost()]
      }
  }
}

fn content(model: Model, index: Index) -> Result(List(Element(Message)), Nil) {
  case model.route {
    route.Home | route.Lost -> Error(Nil)
    route.Province(id) ->
      case bulletin.find_province(index, id) {
        Ok(province) -> Ok(place.province(index, province))
        Error(_) -> Error(Nil)
      }
    route.Hospital(id) ->
      case bulletin.find_hospital(index, id) {
        Ok(hospital) -> Ok(place.hospital(model, index, hospital))
        Error(_) -> Error(Nil)
      }
    route.Medicine(id) ->
      case bulletin.find_medicine(index, id) {
        Ok(medicine) -> Ok(place.medicine(model, index, medicine))
        Error(_) -> Error(Nil)
      }
    route.Tell(..) -> Ok(tell.view(model, index))
    route.Ask(..) -> Ok(ask.view(model, index))
    route.Method -> Ok(method.view(model, index))
  }
}

fn lost() -> Element(a) {
  html.section([a.class("ficha")], [
    parts.empty_niche(),
    html.div([a.class("ficha-texto")], [
      parts.heading([html.text("Este casillero no existe")]),
      html.p([], [
        html.text("La dirección cambió o le falta un pedazo."),
      ]),
      parts.link(route.Home, "placa llena", "Volver al mueble"),
    ]),
  ])
}

fn header(model: Model) -> Element(a) {
  let item = fn(to, text, here) {
    html.a(
      [
        a.href(route.href(to)),
        case here {
          True -> a.aria_current("page")
          False -> a.none()
        },
      ],
      [html.text(text)],
    )
  }
  let notice = case model.api {
    "" -> "Anotar visita"
    _ -> "Avisar"
  }
  html.header([a.class("rotulo")], [
    html.a([a.href("#/"), a.class("marca")], [html.text("botica")]),
    html.nav([a.aria_label("Secciones")], [
      item(route.Tell("", ""), notice, case model.route {
        route.Tell(..) -> True
        _ -> False
      }),
      item(route.Ask("", ""), "Pedir explicaciones", case model.route {
        route.Ask(..) -> True
        _ -> False
      }),
      item(route.Method, "Cómo sabemos", model.route == route.Method),
    ]),
  ])
}

fn footer() -> Element(a) {
  html.footer([], [
    html.p([], [
      html.text(
        "botica no es del Ministerio de Salud ni del IESS. Si te sientes mal y no consigues tu medicina, no esperes una respuesta de esta página: llama al 911. Para una cita, la línea del Ministerio es el 171.",
      ),
    ]),
    html.p([], [
      html.text("Contratos: SERCOP y Open Contracting Partnership, "),
      html.a([a.href("https://creativecommons.org/licenses/by/3.0/ec/")], [
        html.text("CC BY 3.0 EC"),
      ]),
      html.text(". Hecho en Cuenca por Diego Granda, con el "),
      html.a([a.href("https://github.com/DiegoFranciscoG/botica")], [
        html.text("código abierto"),
      ]),
      html.text("."),
    ]),
  ])
}
