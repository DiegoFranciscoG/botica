//// Direcciones de la página. Van detrás de # para que funcionen también sin servidor.

import gleam/string

pub type Route {
  Home
  Province(id: String)
  Hospital(id: String)
  Medicine(id: String)
  /// Contar una visita; los textos vacíos quedan por elegir.
  Tell(hospital: String, medicine: String)
  /// Pedir explicaciones por escrito.
  Ask(hospital: String, medicine: String)
  Method
  Lost
}

pub fn parse(hash: String) -> Route {
  case string.split(hash, "/") {
    [""] | ["", ""] -> Home
    ["", "provincia", id] -> Province(id)
    ["", "hospital", id] -> Hospital(id)
    ["", "medicina", id] -> Medicine(id)
    ["", "avisar"] -> Tell("", "")
    ["", "avisar", hospital, medicine] -> Tell(open(hospital), open(medicine))
    ["", "pedir"] -> Ask("", "")
    ["", "pedir", hospital, medicine] -> Ask(open(hospital), open(medicine))
    ["", "como-sabemos"] -> Method
    _ -> Lost
  }
}

pub fn href(route: Route) -> String {
  case route {
    Home | Lost -> "#/"
    Province(id) -> "#/provincia/" <> id
    Hospital(id) -> "#/hospital/" <> id
    Medicine(id) -> "#/medicina/" <> id
    Tell("", "") -> "#/avisar"
    Tell(hospital, medicine) ->
      "#/avisar/" <> close(hospital) <> "/" <> close(medicine)
    Ask("", "") -> "#/pedir"
    Ask(hospital, medicine) ->
      "#/pedir/" <> close(hospital) <> "/" <> close(medicine)
    Method -> "#/como-sabemos"
  }
}

/// Un hueco se escribe "_" en la dirección.
fn close(id: String) -> String {
  case id {
    "" -> "_"
    _ -> id
  }
}

fn open(id: String) -> String {
  case id {
    "_" -> ""
    _ -> id
  }
}
