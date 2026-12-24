//// La página entera sin navegador: se le pasan mensajes y se mira qué dibuja.

import botica_core/bulletin.{
  type Entry, type Index, Bought, Entry, Hospital, Index, Model as Forecast,
  Supply,
}
import botica_core/day
import botica_core/report.{Confirmed, Missing, Report}
import botica_web/picker.{Choice, Chosen}
import botica_web/state.{
  AskMedicine, EntriesArrived, EvidenceChosen, HashChanged, IndexArrived,
  KeptCleared, LetterTyped, MeasureChosen, Name, OutcomeChosen, ReportHeard,
  ReportsArrived, TellAnswered, TellHospital, TellMedicine, TellSubmitted,
}
import botica_web/view
import gleam/dict
import gleam/http/response
import gleam/json
import gleam/list
import gleam/option.{None, Some}
import gleam/string
import lustre
import lustre/dev/query
import lustre/dev/simulate
import lustre/effect
import lustre/element
import rsvp

@external(javascript, "./fixture_ffi.mjs", "read")
fn read(path: String) -> String

const losartan = "losartan-solido-oral-50-mg"

const hospital = "vicente-corral-moscoso"

fn index() -> Index {
  let assert Ok(index) =
    json.parse(read("public/bulletin/index.json"), bulletin.index_decoder())
  index
}

fn today() {
  let assert Ok(day) = day.parse("2026-12-24")
  day
}

fn open(hash: String, api: String) {
  lustre.application(
    init: fn(_) { #(state.start(today(), hash, api, []), effect.none()) },
    update: state.update,
    view: view.page,
  )
  |> simulate.start(Nil)
  |> simulate.message(IndexArrived(Ok(index())))
}

/// El mismo boletín con dos compras de un hospital que no existe. Solo vive en esta prueba.
fn with_purchases(change: fn(Index) -> Index) -> Index {
  let base = index()
  let invented =
    Hospital(
      "prueba",
      "Hospital de Prueba",
      "",
      "azuay",
      "",
      "",
      [],
      1,
      2,
      Some(day.add(today(), -20)),
      bulletin.Holds,
      0,
      0,
      None,
    )
  Index(
    ..base,
    kind: bulletin.Real,
    checked_on: day.add(today(), -3),
    purchases_to: Some(day.add(today(), -20)),
    hospitals: [invented, ..base.hospitals],
    recent: [
      Bought(
        "prueba",
        losartan,
        day.add(today(), -20),
        Some(1200),
        "CE-PRUEBA-1",
      ),
    ],
    reading: dict.from_list([#("items", 5000), #("kept", 40)]),
    model: Some(forecast(False)),
  )
  |> change
}

fn forecast(published: Bool) {
  Forecast(
    published:,
    reasons: ["La ventaja no es clara."],
    test_from: "2024-03-31",
    test_to: "2026-06-30",
    cases: 1500,
    hospitals: 90,
    base_rate: 0.6,
    brier_model: 0.2,
    brier_rule: 0.21,
    skill: 0.048,
    skill_low: 0.01,
    skill_high: 0.08,
    calibration_error: 0.02,
    calibration: [],
  )
}

fn entries() -> List(Entry) {
  let on = day.add(today(), _)
  [
    Entry(
      losartan,
      on(-20),
      Some(1200),
      "CE-PRUEBA-1",
      2,
      None,
      None,
      False,
      None,
      False,
      None,
    ),
    Entry(
      "paracetamol-solido-oral-500-mg",
      on(-400),
      Some(90_000),
      "SIE-PRUEBA-2",
      5,
      Some(200),
      Some(on(-200)),
      True,
      Some(70),
      False,
      None,
    ),
  ]
}

fn text(page) -> String {
  element.to_readable_string(simulate.view(page))
}

fn says(page, fragment: String) -> Bool {
  string.contains(text(page), fragment)
}

pub fn the_cabinet_test() {
  let page = open("", "")
  let cubbies = query.element(query.class("casilleros"))
  let assert Ok(_) = query.find(in: simulate.view(page), matching: cubbies)
  assert says(page, "Aquí iba el paracetamol.")
  assert says(page, "Solo Pastaza pasa de la mitad.")
  assert says(page, "Corte de junio de 2026")
  assert says(page, "Aquí todavía no hay compras.")
  assert !says(page, "Lo último que se compró")
  let page = simulate.message(page, MeasureChosen(vital: True))
  assert says(page, "4 provincias pasan de la mitad.")
}

pub fn while_it_loads_and_when_it_fails_test() {
  let model = state.start(today(), "/como-sabemos", "", [])
  assert string.contains(
    element.to_readable_string(view.page(model)),
    "Abriendo el mueble",
  )
  let #(model, _) = state.update(model, IndexArrived(Error(rsvp.NetworkError)))
  assert string.contains(
    element.to_readable_string(view.page(model)),
    "No se pudo abrir el boletín",
  )
}

pub fn before_the_first_reading_nothing_is_made_up_test() {
  let page = open("/hospital/" <> hospital, "")
  assert says(page, "Hospital Vicente Corral Moscoso")
  assert says(page, "44%")
  assert says(page, "Bajó 17 puntos")
  assert says(page, "Los contratos todavía no se han leído.")
  assert says(open("/como-sabemos", ""), "todavía no da examen")
  assert index().kind == bulletin.Base
  assert list.all(index().hospitals, fn(h) { h.tracked == 0 })
}

fn open_real(hash: String, index: Index) {
  open(hash, "") |> simulate.message(IndexArrived(Ok(index)))
}

pub fn real_purchases_test() {
  let real = with_purchases(fn(index) { index })
  let page = open_real("", real)
  assert says(page, "Compras públicas hasta el 4 de diciembre de 2026.")
  assert says(page, "Revisadas hace 3 días")
  assert says(page, "Lo último que se compró")
  assert says(page, "1.200 unidades, el 4 de diciembre de 2026 (hace 20 días).")

  let page = simulate.message(page, HashChanged("/hospital/prueba"))
  assert says(page, "Trayendo las compras…")
  let page =
    simulate.message(page, EntriesArrived("hospitals/prueba", Ok(entries())))
  assert says(page, "Lo último que compró")
  assert says(page, "CE-PRUEBA-1")
  assert says(page, "Lo que no ha vuelto a comprar")
  assert says(page, "Tocaba otra hace")
  assert says(page, "de cada 100 casos así")
  assert says(page, "Así consta en el SERCOP")
}

fn with_habit(habit, last_on) {
  with_purchases(fn(index) {
    let assert [invented, ..rest] = index.hospitals
    Index(..index, hospitals: [Hospital(..invented, habit:, last_on:), ..rest])
  })
}

pub fn a_hospital_that_stopped_buying_is_not_blamed_test() {
  let not_late = list.map(entries(), fn(e) { Entry(..e, late: False) })
  let show = fn(habit) {
    open_real(
      "/hospital/prueba",
      with_habit(habit, Some(day.add(today(), -506))),
    )
    |> simulate.message(EntriesArrived("hospitals/prueba", Ok(not_late)))
  }
  let quiet = show(bulletin.Quiet)
  assert says(
    quiet,
    "No constan contratos propios de medicinas desde el 5 de agosto de 2025",
  )
  // Los contratos no dicen por qué dejó de comprar, así que la página tampoco.
  assert says(quiet, "Los contratos no dicen por qué.")
  assert !says(quiet, "centralizada")
  assert !says(quiet, "Lo que no ha vuelto a comprar")

  let changed = show(bulletin.Changed(overdue: 45, usual: 60))
  assert says(changed, "De 60 medicinas que compraba seguido, 45 pasaron")
  assert !says(changed, "Tocaba otra hace")
}

pub fn what_the_ministry_bought_is_shown_apart_test() {
  let bought =
    Supply(
      day.add(today(), -40),
      Some(1_200_000),
      "CE-MATRIZ-9",
      losartan,
      bulletin.Ministry,
    )
  let real =
    with_purchases(fn(index) {
      let assert [invented, ..rest] = index.hospitals
      let matrix =
        Hospital(..invented, id: "matriz", name: "La Matriz", network: "MSP")
      let ours =
        Hospital(
          ..invented,
          network: "MSP",
          habit: bulletin.Central,
          last_on: Some(day.add(today(), -506)),
          covered: 1,
          unnamed: 3,
          unnamed_on: Some(day.add(today(), -60)),
        )
      Index(
        ..index,
        hospitals: [ours, matrix, ..rest],
        central: Some("matriz"),
        gaps: [
          "2025-12",
          "2026-01",
        ],
      )
    })
  let assert [first, late] = entries()
  let list = [Entry(..first, central: Some(bought)), late]
  let page =
    open_real("/hospital/prueba", real)
    |> simulate.message(EntriesArrived("hospitals/prueba", Ok(list)))
  assert says(page, "Lo que compró después el Ministerio")
  assert says(page, "CE-MATRIZ-9")
  assert says(page, "1.200.000 unidades, el 14 de noviembre de 2026")
  assert says(
    page,
    "Lo que no han vuelto a comprar ni el hospital ni el Ministerio",
  )
  assert says(page, "3 contratos de medicinas que no dicen de cuáles")
  assert says(page, "les faltan las órdenes de enero de 2026")
  assert says(
    simulate.message(page, HashChanged("/como-sabemos")),
    "diciembre de 2025; enero de 2026",
  )

  // La carta pregunta por la compra del Ministerio y a dónde fue.
  let row =
    Entry(..first, id: "matriz", process: "CE-MATRIZ-9", last_on: bought.on)
  let page =
    page
    |> simulate.message(HashChanged("/pedir/prueba/" <> losartan))
    |> simulate.message(EntriesArrived("medicines/" <> losartan, Ok([row])))
  // La del hospital es más nueva: la del Ministerio ya no explica nada.
  assert !says(page, "CE-MATRIZ-9")
  let page =
    simulate.message(
      page,
      EntriesArrived(
        "hospitals/prueba",
        Ok([
          Entry(..first, last_on: day.add(today(), -300)),
        ]),
      ),
    )
  assert says(page, "CE-MATRIZ-9")
  assert says(page, "se asignaron a este hospital")
}

pub fn the_supply_company_is_named_test() {
  let bought =
    Supply(
      day.add(today(), -40),
      Some(300),
      "CE-AIL-9",
      "losartan",
      bulletin.Company,
    )
  let real =
    with_purchases(fn(index) {
      let assert [invented, ..rest] = index.hospitals
      let ours = Hospital(..invented, network: "MSP")
      let matrix = Hospital(..ours, id: "matriz", name: "La Matriz")
      let company = Hospital(..ours, id: "ail", name: "AIL E.P.", network: "")
      Index(
        ..index,
        hospitals: [ours, matrix, company, ..rest],
        central: Some("matriz"),
        company: Some("ail"),
      )
    })
  let assert [first, ..] = entries()
  let old = Entry(..first, last_on: day.add(today(), -300))
  let list = [Entry(..old, central: Some(bought))]
  let page =
    open_real("/hospital/prueba", real)
    |> simulate.message(EntriesArrived("hospitals/prueba", Ok(list)))
  assert says(page, "por su matriz o por la empresa pública AIL E.P.")
  // El contrato de AIL E.P. dice "Losartán" y nada más.
  assert says(page, "Lo compró AIL E.P. El contrato no dice la concentración.")
  let buyer = simulate.message(page, HashChanged("/hospital/ail"))
  assert says(buyer, "Compra para toda la red del Ministerio de Salud")
  assert !says(buyer, "Anotar mi visita")
  assert says(
    simulate.message(page, HashChanged("/como-sabemos")),
    "para abastecer a esa red",
  )

  // En la carta manda la compra más nueva de las dos.
  let row = fn(id, process, days) {
    Entry(..first, id:, process:, last_on: day.add(today(), 0 - days))
  }
  let rows = [row("matriz", "CE-MATRIZ-9", 90), row("ail", "CE-AIL-9", 40)]
  let page =
    page
    |> simulate.message(HashChanged("/pedir/prueba/" <> losartan))
    |> simulate.message(EntriesArrived("medicines/" <> losartan, Ok(rows)))
  assert says(page, "CE-AIL-9")
  assert !says(page, "CE-MATRIZ-9")
  assert says(page, "de la compra de AIL E.P. se asignaron")
}

pub fn a_contract_without_details_says_so_test() {
  let vague = [
    Entry(
      "losartan",
      day.add(today(), -9),
      None,
      "SIE-PRUEBA-3",
      1,
      None,
      None,
      False,
      None,
      True,
      None,
    ),
    ..entries()
  ]
  let real =
    with_purchases(fn(index) {
      Index(..index, generics: dict.from_list([#("losartan", "Losartán")]))
    })
  let page =
    open_real("/hospital/prueba", real)
    |> simulate.message(EntriesArrived("hospitals/prueba", Ok(vague)))
  assert says(page, "Sin cantidad detallada, el 15 de diciembre de 2026")
  assert says(page, "El contrato no dice la concentración.")

  // La carta usa la más nueva, aunque el contrato dé solo el nombre.
  let page =
    page
    |> simulate.message(HashChanged("/pedir/prueba/" <> losartan))
    |> simulate.message(EntriesArrived("hospitals/prueba", Ok(vague)))
  assert says(page, "SIE-PRUEBA-3")
  assert says(page, "No detalla la cantidad.")
}

pub fn an_old_reading_says_so_test() {
  let old =
    with_purchases(fn(index) {
      Index(..index, checked_on: day.add(today(), -40))
    })
  assert says(open_real("", old), "Estas compras pueden estar viejas.")
}

pub fn an_address_that_does_not_exist_test() {
  assert says(open("/hospital/no-hay", ""), "Este casillero no existe")
  assert says(open("/otra-cosa", ""), "Este casillero no existe")
}

fn fill(page) {
  page
  |> simulate.message(
    TellHospital(
      Chosen(Choice(hospital, "Hospital Vicente Corral Moscoso", "")),
    ),
  )
  |> simulate.message(
    TellMedicine(Chosen(Choice(losartan, "Losartán 50 mg", ""))),
  )
  |> simulate.message(OutcomeChosen(Missing))
}

pub fn the_report_asks_for_what_is_missing_test() {
  let page = open("/avisar", "") |> simulate.message(TellSubmitted)
  assert says(page, "Falta elegir el hospital")
  let page = open("/avisar/" <> hospital <> "/_", "")
  let page = simulate.message(page, TellSubmitted)
  assert says(page, "Falta elegir la medicina")
  let page =
    open("/avisar/" <> hospital <> "/" <> losartan, "")
    |> simulate.message(TellSubmitted)
  assert says(page, "Falta decir qué pasó")
}

pub fn without_a_server_it_stays_here_test() {
  let page = open("/avisar", "") |> fill |> simulate.message(TellSubmitted)
  assert says(page, "Anotado.")
  assert simulate.model(page).kept
    == [Report(hospital, losartan, Missing, today())]
  let page = simulate.message(page, HashChanged("/hospital/" <> hospital))
  assert says(page, "No había.")
  assert says(page, "Solo lo ves tú, en este navegador.")
  let page = simulate.message(page, HashChanged("/avisar"))
  assert says(page, "Tus visitas")
  let page = simulate.message(page, KeptCleared)
  assert !says(page, "Tus visitas")
}

pub fn with_a_server_test() {
  let page =
    open("/avisar", "https://botica.example")
    |> fill
    |> simulate.message(TellSubmitted)
  assert says(page, "Enviando…")
  let report = Report(hospital, losartan, Missing, today())
  let answer = fn(status, body) {
    TellAnswered(report, Ok(response.new(status) |> response.set_body(body)))
  }
  let full = simulate.message(page, answer(409, "{\"detail\":\"Ya hay dos.\"}"))
  assert says(full, "Ya hay dos.")
  let odd = simulate.message(page, answer(502, "<html>"))
  assert says(odd, "El servidor no aceptó el aviso")
  let offline =
    simulate.message(page, TellAnswered(report, Error(rsvp.NetworkError)))
  assert says(offline, "No llegamos al servidor")
  let tally =
    report.tally(hospital, losartan, 3, 0, 1, today())
    |> report.tally_to_json
    |> json.to_string
  let done = simulate.message(page, answer(201, tally))
  assert says(done, "Gracias. Ya cuenta.")
  assert says(done, "3 de 4 personas no la encontraron.")
}

pub fn live_news_test() {
  let tally = Confirmed(hospital, losartan, 3, 0, 0, today())
  let page =
    open("", "https://botica.example")
    |> simulate.message(ReportsArrived(Ok([])))
  assert says(page, "Todavía no hay tres personas")
  let news = tally |> report.tally_to_json |> json.to_string
  let page = simulate.message(page, ReportHeard(news))
  assert says(page, "3 de 3 personas no la encontraron.")
  assert says(page, "Última visita: hoy")
  assert simulate.message(page, ReportHeard("nada")) |> says("3 de 3")
}

pub fn the_letter_test() {
  let page =
    open("/pedir/" <> hospital <> "/_", "")
    |> simulate.message(
      AskMedicine(Chosen(Choice(losartan, "Losartán 50 mg", ""))),
    )
    |> simulate.message(LetterTyped(Name, "Rosa Quizhpi"))
  assert says(page, "Cuenca, 24 de diciembre de 2026")
  assert says(page, "Gerencia del Hospital Vicente Corral Moscoso")
  assert says(page, "Yo, Rosa Quizhpi, con cédula ____")
}

pub fn the_letter_tells_what_is_known_test() {
  let real = with_purchases(fn(index) { index })
  let page =
    open_real("/pedir/prueba/" <> losartan, real)
    |> simulate.message(EntriesArrived("hospitals/prueba", Ok(entries())))
  assert says(page, "es el proceso CE-PRUEBA-1, del 4 de diciembre de 2026")
  assert says(page, "Contar en la carta lo que ya se sabe")
  let page = simulate.message(page, EvidenceChosen(False))
  assert !says(page, "CE-PRUEBA-1")

  let page =
    open("/avisar", "")
    |> fill
    |> simulate.message(TellSubmitted)
    |> simulate.message(HashChanged("/pedir/" <> hospital <> "/" <> losartan))
  assert says(page, "el 24 de diciembre de 2026 y no había.")
  assert says(page, "era de 44% en diciembre de 2025")
}

pub fn the_method_page_admits_its_error_test() {
  let page = fn(change) { open_real("/como-sabemos", with_purchases(change)) }
  let failed = page(fn(index) { index })
  assert says(failed, "no pasó el examen, así que no se muestra")
  assert says(failed, "La ventaja no es clara.")
  assert says(failed, "1.500 casos de 90 entidades")
  assert says(failed, "eran medicinas de la lista oficial")
  let passed = page(fn(index) { Index(..index, model: Some(forecast(True))) })
  assert says(passed, "Le gana a la regla simple por 4,8%.")
}

pub fn searching_test() {
  let find = fn(query) {
    state.search_choices(index(), query) |> list.map(fn(c) { c.text })
  }
  assert list.contains(find("losartan"), "Losartán 50 mg")
  let assert ["Manabí", ..] = find("manabi")
  assert list.contains(find("portoviejo"), "Hospital Verdi Cevallos Balda")
}
