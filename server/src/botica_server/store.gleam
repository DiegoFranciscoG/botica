//// Todo lo que toca PostgreSQL. Cada consulta va con parámetros.

import botica_core/bulletin.{type Index}
import botica_core/day.{type Day}
import botica_core/report.{type Report, type Tally}
import botica_server/privacy.{type Keys}
import gleam/dynamic/decode
import gleam/int
import gleam/list
import gleam/result
import gleam/string
import gleam/time/calendar
import pog
import simplifile

pub type StoreError {
  QueryFailed(pog.QueryError)
  MigrationFailed(String)
}

fn run(
  query: pog.Query(a),
  db: pog.Connection,
) -> Result(pog.Returned(a), StoreError) {
  pog.execute(query, db) |> result.map_error(QueryFailed)
}

/// Días como los entiende PostgreSQL.
fn date(value: Day) -> pog.Value {
  let #(year, month, day) = day.to_calendar(value)
  let assert Ok(month) = calendar.month_from_int(month)
  pog.calendar_date(calendar.Date(year:, month:, day:))
}

fn date_decoder() -> decode.Decoder(Day) {
  // La base devuelve la distancia en días a 1970: un entero, sin zonas ni formatos.
  decode.map(decode.int, day.from_number)
}

// ---------------------------------------------------------------- migraciones

/// Aplica en orden los archivos .sql que falten, cada uno en su transacción.
pub fn migrate(
  db: pog.Connection,
  folder: String,
) -> Result(List(String), StoreError) {
  use _ <- result.try(
    pog.query(
      "create table if not exists schema_migration (
         name text primary key, applied_at timestamptz not null default now())",
    )
    |> run(db),
  )
  use files <- result.try(
    simplifile.read_directory(folder)
    |> result.map_error(fn(error) {
      MigrationFailed(folder <> ": " <> simplifile.describe_error(error))
    }),
  )
  files
  |> list.filter(string.ends_with(_, ".sql"))
  |> list.sort(string.compare)
  |> list.try_map(apply(db, folder, _))
  |> result.map(list.flatten)
}

fn apply(
  db: pog.Connection,
  folder: String,
  name: String,
) -> Result(List(String), StoreError) {
  use sql <- result.try(
    simplifile.read(folder <> "/" <> name)
    |> result.map_error(fn(error) {
      MigrationFailed(name <> ": " <> simplifile.describe_error(error))
    }),
  )
  pog.transaction(db, fn(tx) {
    // Dos servidores que arrancan juntos esperan turno aquí.
    use _ <- result.try(
      pog.query("select pg_advisory_xact_lock(720261224)::text") |> run(tx),
    )
    use done <- result.try(
      pog.query("select 1 from schema_migration where name = $1")
      |> pog.parameter(pog.text(name))
      |> run(tx),
    )
    case done.count {
      0 -> {
        use _ <- result.try(
          statements(sql) |> list.try_each(fn(s) { pog.query(s) |> run(tx) }),
        )
        use _ <- result.try(
          pog.query("insert into schema_migration (name) values ($1)")
          |> pog.parameter(pog.text(name))
          |> run(tx),
        )
        Ok([name])
      }
      _ -> Ok([])
    }
  })
  |> result.map_error(transaction_error)
}

fn transaction_error(error: pog.TransactionError(StoreError)) -> StoreError {
  case error {
    pog.TransactionQueryError(error) -> QueryFailed(error)
    pog.TransactionRolledBack(error) -> error
  }
}

/// Separa un archivo en sentencias. Los comentarios ocupan líneas completas y ninguna sentencia
/// lleva punto y coma dentro.
pub fn statements(sql: String) -> List(String) {
  sql
  |> string.split("\n")
  |> list.filter(fn(line) { !string.starts_with(string.trim(line), "--") })
  |> string.join("\n")
  |> string.split(";")
  |> list.map(string.trim)
  |> list.filter(fn(statement) { statement != "" })
}

// ---------------------------------------------------------------- listas del boletín

pub fn sync(db: pog.Connection, index: Index) -> Result(Nil, StoreError) {
  let hospitals = list.map(index.hospitals, fn(h) { #(h.id, h.name) })
  let medicines =
    list.map(index.medicines, fn(m) { #(m.id, bulletin.medicine_label(m)) })
  use _ <- result.try(
    pog.query(
      "insert into hospital (id, name) select * from unnest($1::text[], $2::text[])
       on conflict (id) do update set name = excluded.name where hospital.name <> excluded.name",
    )
    |> pair_parameters(hospitals)
    |> run(db),
  )
  pog.query(
    "insert into medicine (id, name) select * from unnest($1::text[], $2::text[])
     on conflict (id) do update set name = excluded.name where medicine.name <> excluded.name",
  )
  |> pair_parameters(medicines)
  |> run(db)
  |> result.replace(Nil)
}

fn pair_parameters(
  query: pog.Query(a),
  pairs: List(#(String, String)),
) -> pog.Query(a) {
  let #(ids, names) = list.unzip(pairs)
  query
  |> pog.parameter(pog.array(pog.text, ids))
  |> pog.parameter(pog.array(pog.text, names))
}

// ---------------------------------------------------------------- avisos

/// Desde una misma conexión cuentan dos personas como mucho. Como hacen falta tres para publicar,
/// nadie llega solo por más que cambie de navegador.
pub const people_per_origin = 2

pub type Saved {
  Saved(Tally)
  /// Ya hay dos personas distintas desde esa conexión para ese hospital y esa medicina.
  OriginFull
}

/// Guarda un aviso. Si la misma persona ya había avisado de esa medicina en ese hospital, el nuevo
/// reemplaza al anterior, salvo que hable de una visita más vieja.
pub fn save(
  db: pog.Connection,
  report: Report,
  keys: Keys,
  today: Day,
) -> Result(Saved, StoreError) {
  let stored =
    pog.transaction(db, fn(tx) {
      // Un turno por hospital y medicina, para que dos envíos a la vez no pasen los dos el conteo.
      use _ <- result.try(
        pog.query(
          "select pg_advisory_xact_lock(hashtextextended($1 || ' ' || $2, 0))::text",
        )
        |> pog.parameter(pog.text(report.hospital))
        |> pog.parameter(pog.text(report.medicine))
        |> run(tx),
      )
      use others <- result.try(
        pog.query(
          "select 1 from report
           where hospital_id = $1 and medicine_id = $2 and origin_key = $3 and reporter_key <> $4",
        )
        |> pog.parameter(pog.text(report.hospital))
        |> pog.parameter(pog.text(report.medicine))
        |> pog.parameter(pog.bytea(keys.origin))
        |> pog.parameter(pog.bytea(keys.reporter))
        |> run(tx),
      )
      case others.count >= people_per_origin {
        True -> Ok(False)
        False -> insert(tx, report, keys, today) |> result.replace(True)
      }
    })
    |> result.map_error(transaction_error)
  use stored <- result.try(stored)
  case stored {
    False -> Ok(OriginFull)
    True -> {
      use tallies <- result.map(tallies(
        db,
        today,
        hospital: report.hospital,
        medicine: report.medicine,
      ))
      case tallies {
        [tally, ..] -> Saved(tally)
        [] ->
          Saved(report.Waiting(
            hospital: report.hospital,
            medicine: report.medicine,
            needed: report.threshold,
          ))
      }
    }
  }
}

fn insert(
  tx: pog.Connection,
  report: Report,
  keys: Keys,
  today: Day,
) -> Result(pog.Returned(Nil), StoreError) {
  pog.query(
    "insert into report
       (hospital_id, medicine_id, outcome, visited_on, reporter_key, origin_key, created_on)
     values ($1, $2, $3, $4, $5, $6, $7)
     on conflict (hospital_id, medicine_id, reporter_key) do update
     set outcome = excluded.outcome, visited_on = excluded.visited_on,
         created_on = excluded.created_on
     where excluded.visited_on >= report.visited_on",
  )
  |> pog.parameter(pog.text(report.hospital))
  |> pog.parameter(pog.text(report.medicine))
  |> pog.parameter(pog.text(report.outcome_to_string(report.outcome)))
  |> pog.parameter(date(report.visited_on))
  |> pog.parameter(pog.bytea(keys.reporter))
  |> pog.parameter(pog.bytea(keys.origin))
  |> pog.parameter(date(today))
  |> run(tx)
}

const tally_sql =
  "
  select hospital_id, medicine_id,
         count(*) filter (where outcome = 'missing')::int,
         count(*) filter (where outcome = 'partial')::int,
         count(*) filter (where outcome = 'found')::int,
         max(visited_on) - date '1970-01-01'
  from report
  where visited_on > $1::date - $2::int and visited_on <= $1::date
    and ($3 = '' or hospital_id = $3) and ($4 = '' or medicine_id = $4)
  group by hospital_id, medicine_id
  order by max(visited_on) desc, count(*) desc, hospital_id, medicine_id
  limit $5"

/// Conteos vigentes. Un texto vacío no filtra.
pub fn tallies(
  db: pog.Connection,
  today: Day,
  hospital hospital: String,
  medicine medicine: String,
) -> Result(List(Tally), StoreError) {
  let decoder = {
    use hospital <- decode.field(0, decode.string)
    use medicine <- decode.field(1, decode.string)
    use missing <- decode.field(2, decode.int)
    use partial <- decode.field(3, decode.int)
    use found <- decode.field(4, decode.int)
    use last_visit <- decode.field(5, date_decoder())
    decode.success(report.tally(
      hospital,
      medicine,
      missing,
      partial,
      found,
      last_visit,
    ))
  }
  pog.query(tally_sql)
  |> pog.parameter(date(today))
  |> pog.parameter(pog.int(report.window_days))
  |> pog.parameter(pog.text(hospital))
  |> pog.parameter(pog.text(medicine))
  |> pog.parameter(pog.int(1000))
  |> pog.returning(decoder)
  |> run(db)
  |> result.map(fn(returned) { returned.rows })
}

/// Borra las huellas de los avisos que ya no cuentan. Devuelve cuántas borró.
pub fn forget(db: pog.Connection, today: Day) -> Result(Int, StoreError) {
  pog.query(
    "update report set reporter_key = null, origin_key = null
     where reporter_key is not null and visited_on <= $1::date - $2::int",
  )
  |> pog.parameter(date(today))
  |> pog.parameter(pog.int(report.window_days))
  |> run(db)
  |> result.map(fn(returned) { returned.count })
}

pub fn healthy(db: pog.Connection) -> Bool {
  pog.query("select 1") |> pog.timeout(1500) |> run(db) |> result.is_ok
}

pub fn describe(error: StoreError) -> String {
  case error {
    MigrationFailed(reason) -> "migración: " <> reason
    QueryFailed(pog.ConnectionUnavailable) -> "la base no responde"
    QueryFailed(pog.QueryTimeout) -> "la consulta tardó demasiado"
    QueryFailed(pog.ConstraintViolated(constraint:, ..)) ->
      "la base rechazó el dato (" <> constraint <> ")"
    QueryFailed(pog.PostgresqlError(code:, name:, ..)) ->
      "PostgreSQL " <> code <> " " <> name
    QueryFailed(pog.UnexpectedArgumentCount(expected:, got:)) ->
      "parámetros: " <> int.to_string(got) <> " de " <> int.to_string(expected)
    QueryFailed(pog.UnexpectedArgumentType(expected:, got:)) ->
      "tipo de parámetro: " <> got <> " en lugar de " <> expected
    QueryFailed(pog.UnexpectedResultType(_)) -> "respuesta con otra forma"
  }
}
