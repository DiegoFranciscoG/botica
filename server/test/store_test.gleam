import botica_core/day.{type Day}
import botica_core/report.{Confirmed, Found, Missing, Partial, Report, Waiting}
import botica_server/privacy.{Visitor}
import botica_server/store.{OriginFull, Saved}
import gleam/dynamic/decode
import gleam/erlang/process
import gleam/int
import gleam/list
import pog
import support

const hospital = "hospital-uno"

const losartan = "losartan-solido-oral-50-mg"

fn today() -> Day {
  let assert Ok(day) = day.parse("2026-12-24")
  day
}

fn send(db, network, agent, outcome, days_ago) {
  let visited_on = day.add(today(), -days_ago)
  let keys =
    privacy.keys("secreto", Visitor(network, agent), hospital, losartan)
  store.save(
    db,
    Report(hospital:, medicine: losartan, outcome:, visited_on:),
    keys,
    today(),
  )
}

pub fn reports_test_() {
  Timeout(30, fn() {
    use db <- support.database

    // Con dos personas todavía no se dice qué contaron.
    assert send(db, "10.0.0.1", "a", Missing, 0)
      == Ok(Saved(Waiting(hospital:, medicine: losartan, needed: 2)))
    assert send(db, "10.0.0.2", "a", Missing, 3)
      == Ok(Saved(Waiting(hospital:, medicine: losartan, needed: 1)))

    // La misma persona corrige lo que dijo: sigue siendo una.
    assert send(db, "10.0.0.1", "a", Partial, 0)
      == Ok(Saved(Waiting(hospital:, medicine: losartan, needed: 1)))

    // Un aviso de una visita más vieja no pisa al nuevo.
    let assert Ok(_) = send(db, "10.0.0.1", "a", Found, 9)

    assert send(db, "10.0.0.3", "a", Missing, 1)
      == Ok(
        Saved(Confirmed(
          hospital:,
          medicine: losartan,
          missing: 2,
          partial: 1,
          found: 0,
          last_visit: today(),
        )),
      )

    // Otro hospital no se mezcla.
    let assert Ok([]) =
      store.tallies(db, today(), hospital: "hospital-dos", medicine: "")
    let assert Ok([_]) = store.tallies(db, today(), hospital: "", medicine: "")

    // A las tres semanas deja de contar y se borran las huellas, no el aviso.
    let later = day.add(today(), report.window_days)
    let assert Ok([]) = store.tallies(db, later, hospital:, medicine: losartan)
    assert store.forget(db, later) == Ok(3)
    assert store.forget(db, later) == Ok(0)
    assert keys_left(db) == 0

    // Las migraciones no se repiten.
    assert store.migrate(db, "priv/migrations") == Ok([])
  })
}

pub fn one_connection_never_confirms_alone_test_() {
  Timeout(30, fn() {
    use db <- support.database
    let me = process.new_subject()
    // Veinte navegadores distintos desde la misma conexión, todos a la vez.
    let agents = list.repeat(Nil, 20) |> list.index_map(fn(_, i) { i })
    list.each(agents, fn(i) {
      process.spawn(fn() {
        process.send(me, send(db, "10.0.0.9", int.to_string(i), Missing, 0))
      })
    })
    let answers =
      list.map(agents, fn(_) {
        let assert Ok(Ok(answer)) = process.receive(me, 10_000)
        answer
      })
    assert list.count(answers, fn(answer) { answer == OriginFull }) == 18
    assert store.tallies(db, today(), hospital:, medicine: losartan)
      == Ok([Waiting(hospital:, medicine: losartan, needed: 1)])
  })
}

pub fn the_database_refuses_what_the_lists_do_not_have_test_() {
  Timeout(30, fn() {
    use db <- support.database
    let keys = privacy.keys("secreto", Visitor("10.0.0.1", "a"), "x", losartan)
    let outcome =
      store.save(
        db,
        Report("no-existe", losartan, Missing, today()),
        keys,
        today(),
      )
    let assert Error(error) = outcome
    assert store.describe(error)
      == "la base rechazó el dato (report_hospital_id_fkey)"
  })
}

pub fn statements_test() {
  assert store.statements(
      "-- nota; con punto y coma\ncreate a;\n\n create b ;\n",
    )
    == ["create a", "create b"]
}

fn keys_left(db) -> Int {
  let decoder = {
    use count <- decode.field(0, decode.int)
    decode.success(count)
  }
  let assert Ok(pog.Returned(rows: [count], ..)) =
    pog.query(
      "select count(*)::int from report where reporter_key is not null or origin_key is not null",
    )
    |> pog.returning(decoder)
    |> pog.execute(db)
  count
}

/// EUnit da cinco segundos por prueba; las de base de datos piden más.
pub type Slow {
  Timeout(seconds: Int, check: fn() -> Nil)
}
