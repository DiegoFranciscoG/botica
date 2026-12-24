//// Configuración por variables de entorno. Si falta un secreto, el servidor no arranca.

import envoy
import gleam/int
import gleam/result
import gleam/string

pub type Config {
  Config(
    port: Int,
    interface: String,
    secret: String,
    database: Database,
    /// Carpeta con la página ya construida y el boletín.
    site: String,
    /// Origen desde el que otra copia de la página puede enviar avisos, o vacío.
    allowed_origin: String,
    /// Solo detrás de un proxy propio: la IP se toma del último salto de X-Forwarded-For.
    trust_proxy: Bool,
  )
}

pub type Database {
  Database(
    host: String,
    port: Int,
    name: String,
    user: String,
    password: String,
    ssl: Bool,
  )
}

pub fn load() -> Result(Config, String) {
  use secret <- result.try(required("BOTICA_SECRET"))
  use secret <- result.try(case string.length(secret) >= 32 {
    True -> Ok(secret)
    False -> Error("BOTICA_SECRET debe tener al menos 32 caracteres")
  })
  use password <- result.try(required("BOTICA_DB_PASSWORD"))
  use port <- result.try(number("PORT", 8000))
  use db_port <- result.try(number("BOTICA_DB_PORT", 5432))
  use trust_proxy <- result.try(flag("BOTICA_TRUST_PROXY", False))
  use ssl <- result.try(flag("BOTICA_DB_SSL", False))
  use allowed_origin <- result.try(case optional("BOTICA_ALLOWED_ORIGIN", "") {
    "*" -> Error("BOTICA_ALLOWED_ORIGIN debe ser un origen concreto, no *")
    origin -> Ok(origin)
  })
  Ok(Config(
    port:,
    interface: optional("BOTICA_INTERFACE", "127.0.0.1"),
    secret:,
    database: Database(
      host: optional("BOTICA_DB_HOST", "127.0.0.1"),
      port: db_port,
      name: optional("BOTICA_DB_NAME", "botica"),
      user: optional("BOTICA_DB_USER", "botica"),
      password:,
      ssl:,
    ),
    site: optional("BOTICA_SITE", "../web/dist"),
    allowed_origin:,
    trust_proxy:,
  ))
}

fn required(name: String) -> Result(String, String) {
  case envoy.get(name) {
    Ok(value) if value != "" -> Ok(value)
    _ -> Error("Falta la variable " <> name)
  }
}

fn optional(name: String, default: String) -> String {
  case envoy.get(name) {
    Ok(value) if value != "" -> value
    _ -> default
  }
}

fn number(name: String, default: Int) -> Result(Int, String) {
  case optional(name, "") {
    "" -> Ok(default)
    text ->
      int.parse(text)
      |> result.replace_error(name <> " debe ser un número")
  }
}

fn flag(name: String, default: Bool) -> Result(Bool, String) {
  case optional(name, "") {
    "" -> Ok(default)
    "true" -> Ok(True)
    "false" -> Ok(False)
    _ -> Error(name <> " debe ser true o false")
  }
}
