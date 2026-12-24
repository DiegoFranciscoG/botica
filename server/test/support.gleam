//// Base de datos real para las pruebas. Hace falta BOTICA_TEST_DB_URL apuntando a un PostgreSQL
//// que se pueda vaciar.

import botica_core/bulletin.{type Index}
import botica_server/store
import envoy
import gleam/erlang/process
import gleam/json
import gleam/list
import gleam/otp/static_supervisor as supervisor
import pog
import simplifile

pub fn index() -> Index {
  let assert Ok(text) = simplifile.read("test/fixtures/site_index.json")
  let assert Ok(index) = json.parse(text, bulletin.index_decoder())
  index
}

/// Abre una conexión con las tablas recién hechas y sin avisos.
pub fn database(check: fn(pog.Connection) -> Nil) -> Nil {
  let pool = process.new_name("botica_test")
  let assert Ok(url) = envoy.get("BOTICA_TEST_DB_URL")
    as "Estas pruebas necesitan BOTICA_TEST_DB_URL (ver README)"
  let assert Ok(config) = pog.url_config(pool, url)
  let assert Ok(supervisor) =
    supervisor.new(supervisor.OneForOne)
    |> supervisor.add(pog.supervised(pog.pool_size(config, 6)))
    |> supervisor.start
  let db = pog.named_connection(pool)
  let assert Ok(_) = drop(db, 20)
  let assert Ok(["001_reports.sql"]) = store.migrate(db, "priv/migrations")
  let assert Ok(_) = store.sync(db, index())
  check(db)
  process.send_exit(supervisor.pid)
}

fn drop(db: pog.Connection, tries: Int) -> Result(Nil, pog.QueryError) {
  let outcome =
    list.try_each(
      ["report", "hospital", "medicine", "schema_migration"],
      fn(table) {
        pog.query("drop table if exists " <> table) |> pog.execute(db)
      },
    )
  case outcome {
    Error(pog.ConnectionUnavailable) if tries > 0 -> {
      process.sleep(100)
      drop(db, tries - 1)
    }
    _ -> outcome
  }
}
