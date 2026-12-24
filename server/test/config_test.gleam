import botica_server/config
import envoy
import gleam/list

const names = [
  "BOTICA_SECRET", "BOTICA_DB_PASSWORD", "PORT", "BOTICA_TRUST_PROXY",
  "BOTICA_ALLOWED_ORIGIN",
]

/// Pone variables, corre la prueba y deja el entorno como estaba.
fn with(values: List(#(String, String)), check: fn() -> Nil) -> Nil {
  let before = list.map(names, fn(name) { #(name, envoy.get(name)) })
  list.each(names, envoy.unset)
  list.each(values, fn(pair) { envoy.set(pair.0, pair.1) })
  check()
  list.each(before, fn(pair) {
    case pair.1 {
      Ok(value) -> envoy.set(pair.0, value)
      Error(_) -> envoy.unset(pair.0)
    }
  })
}

const long = "una-clave-de-pruebas-de-mas-de-32-letras"

pub fn config_test() {
  use <- with([])
  assert config.load() == Error("Falta la variable BOTICA_SECRET")

  envoy.set("BOTICA_SECRET", "corta")
  assert config.load()
    == Error("BOTICA_SECRET debe tener al menos 32 caracteres")

  envoy.set("BOTICA_SECRET", long)
  assert config.load() == Error("Falta la variable BOTICA_DB_PASSWORD")

  envoy.set("BOTICA_DB_PASSWORD", "x")
  let assert Ok(loaded) = config.load()
  assert loaded.port == 8000 && !loaded.trust_proxy

  envoy.set("BOTICA_ALLOWED_ORIGIN", "*")
  assert config.load()
    == Error("BOTICA_ALLOWED_ORIGIN debe ser un origen concreto, no *")

  envoy.unset("BOTICA_ALLOWED_ORIGIN")
  envoy.set("BOTICA_TRUST_PROXY", "quizás")
  assert config.load() == Error("BOTICA_TRUST_PROXY debe ser true o false")

  envoy.set("BOTICA_TRUST_PROXY", "true")
  envoy.set("PORT", "ocho mil")
  assert config.load() == Error("PORT debe ser un número")
}
