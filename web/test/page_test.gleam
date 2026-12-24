//// La página entera sin navegador: se le pasan mensajes y se mira qué dibuja.

import botica_core/bulletin.{type Index}
import botica_core/day
import botica_core/report.{Confirmed, Missing, Report}
import botica_web/picker.{Choice, Chosen}
import botica_web/state.{
  AskMedicine, HashChanged, IndexArrived, LetterTyped, MeasureChosen, Name,
  OutcomeChosen, ReportHeard, ReportsArrived, TellAnswered, TellHospital,
  TellMedicine, TellSubmitted,
}
import botica_web/view
import gleam/http/response
import gleam/json
import gleam/list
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
  assert says(page, "Ninguna provincia llega a la mitad.")
  let page = simulate.message(page, MeasureChosen(vital: True))
  assert says(page, "Solo Chimborazo y Pastaza pasan de la mitad.")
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

pub fn a_real_hospital_never_shows_invented_purchases_test() {
  let page = open("/hospital/" <> hospital, "")
  assert says(page, "Hospital Vicente Corral Moscoso")
  assert says(page, "44%")
  assert says(page, "Bajó 17 puntos")
  assert says(page, "inventarlas sería acusar")
  list.each(index().hospitals, fn(h) {
    assert h.sample || h.tracked == 0
  })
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
  assert says(page, "Guardado en este navegador.")
  assert simulate.model(page).kept
    == [Report(hospital, losartan, Missing, today())]
  let page = simulate.message(page, HashChanged("/hospital/" <> hospital))
  assert says(page, "Contaste que no había.")
  assert says(page, "Solo se ve en este navegador")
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

pub fn the_method_page_admits_its_error_test() {
  let page = open("/como-sabemos", "")
  assert says(page, "Le gana a la regla simple por")
  assert says(page, "compras inventadas")
}

pub fn searching_test() {
  let find = fn(query) {
    state.search_choices(index(), query) |> list.map(fn(c) { c.text })
  }
  let assert ["Losartán 50 mg", ..] = find("losartan")
  let assert ["Manabí", ..] = find("manabi")
  assert list.contains(find("portoviejo"), "Hospital Verdi Cevallos Balda")
}
