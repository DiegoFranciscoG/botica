//// Lo que la página sabe en cada momento y cómo cambia.

import botica_core/bulletin.{type Buyer, type Entry, type Index}
import botica_core/day.{type Day}
import botica_core/letter.{type Letter, Letter}
import botica_core/report.{type Outcome, type Report, type Tally, Report}
import botica_core/search
import botica_web/browser
import botica_web/picker.{type Choice, type Picker, Choice}
import botica_web/route.{type Route}
import botica_web/say
import gleam/bool
import gleam/dict.{type Dict}
import gleam/dynamic/decode
import gleam/http/response.{type Response}
import gleam/json
import gleam/list
import gleam/option.{type Option, None, Some}
import gleam/order
import gleam/pair
import gleam/result
import lustre/effect.{type Effect}
import rsvp

pub type Load(a) {
  Loading
  Loaded(a)
  Failed
}

pub type Model {
  Model(
    today: Day,
    route: Route,
    index: Load(Index),
    /// Compras por archivo del boletín: "hospitals/…" o "medicines/…".
    entries: Dict(String, Load(List(Entry))),
    vital: Bool,
    search: Picker,
    /// Vacío si esta copia no tiene servidor.
    api: String,
    reports: Dict(#(String, String), Tally),
    /// Avisos guardados solo en este navegador, cuando no hay servidor.
    /// También guarda copia de los que sí se enviaron: la carta los cita con su fecha.
    kept: List(Report),
    tell: Tell,
    ask: Ask,
  )
}

pub type Choosing {
  Choosing(picker: Picker, id: String)
}

pub type Tell {
  Tell(
    hospital: Choosing,
    medicine: Choosing,
    outcome: Option(Outcome),
    visited_on: Day,
    status: Status,
  )
}

pub type Status {
  Writing
  Sending
  Sent(Tally)
  KeptHere
  Refused(String)
}

pub type Ask {
  Ask(
    hospital: Choosing,
    medicine: Choosing,
    name: String,
    document: String,
    contact: String,
    /// La carta cita lo que ya se sabe: visitas anotadas, última compra y abastecimiento.
    evidence: Bool,
    copied: Option(Bool),
  )
}

pub type Field {
  Name
  Document
  Contact
}

pub type Message {
  HashChanged(String)
  SkipPressed
  IndexArrived(Result(Index, rsvp.Error(String)))
  EntriesArrived(String, Result(List(Entry), rsvp.Error(String)))
  ReportsArrived(Result(List(Tally), rsvp.Error(String)))
  ReportHeard(String)
  MeasureChosen(vital: Bool)
  Searched(picker.Message)
  TellHospital(picker.Message)
  TellMedicine(picker.Message)
  OutcomeChosen(Outcome)
  DateChosen(String)
  TellSubmitted
  TellAnswered(Report, Result(Response(String), rsvp.Error(String)))
  TellAgain
  KeptCleared
  AskHospital(picker.Message)
  AskMedicine(picker.Message)
  EvidenceChosen(Bool)
  LetterTyped(Field, String)
  PrintPressed
  CopyPressed
  Copied(Bool)
}

const kept_key = "botica.avisos"

const nobody = Choosing(picker: picker.Picker("", False, 0), id: "")

pub fn init(_: Nil) -> #(Model, Effect(Message)) {
  let api = browser.api_base()
  let kept =
    json.parse(
      browser.read_local(kept_key),
      decode.list(report.report_decoder()),
    )
    |> result.unwrap([])
  let model = start(browser.today(), browser.hash(), api, kept)
  #(
    model,
    effect.batch([
      browser.on_hash_change(HashChanged),
      rsvp.get(
        "./bulletin/index.json",
        rsvp.expect_json(bulletin.index_decoder(), IndexArrived),
      ),
      case api {
        "" -> effect.none()
        _ ->
          effect.batch([
            rsvp.get(
              api <> "/api/v1/reports",
              rsvp.expect_json(
                decode.at(["reports"], decode.list(report.tally_decoder())),
                ReportsArrived,
              ),
            ),
            browser.listen(api <> "/api/v1/reports/stream", ReportHeard),
          ])
      },
    ]),
  )
}

pub fn start(
  today: Day,
  hash: String,
  api: String,
  kept: List(Report),
) -> Model {
  Model(
    today:,
    route: route.parse(hash),
    index: Loading,
    entries: dict.new(),
    vital: False,
    search: picker.new(""),
    api:,
    reports: dict.new(),
    kept:,
    tell: Tell(nobody, nobody, None, today, Writing),
    ask: Ask(nobody, nobody, "", "", "", True, None),
  )
}

pub fn update(model: Model, message: Message) -> #(Model, Effect(Message)) {
  case message {
    HashChanged(hash) -> {
      let model = Model(..model, route: route.parse(hash)) |> prefill
      let #(model, load) = load_entries(model)
      #(
        model,
        effect.batch([
          load,
          browser.set_title(title(model)),
          browser.go_to_heading(),
        ]),
      )
    }
    SkipPressed -> #(model, browser.go_to_heading())
    IndexArrived(Ok(index)) -> {
      let model = Model(..model, index: Loaded(index)) |> prefill
      let #(model, load) = load_entries(model)
      #(model, effect.batch([load, browser.set_title(title(model))]))
    }
    IndexArrived(Error(_)) -> #(Model(..model, index: Failed), effect.none())
    EntriesArrived(file, answer) -> {
      let load = case answer {
        Ok(entries) -> Loaded(entries)
        Error(_) -> Failed
      }
      let entries = dict.insert(model.entries, file, load)
      #(Model(..model, entries:), effect.none())
    }
    ReportsArrived(Ok(tallies)) -> #(
      list.fold(tallies, model, remember),
      effect.none(),
    )
    ReportsArrived(Error(_)) -> #(model, effect.none())
    ReportHeard(text) ->
      case json.parse(text, report.tally_decoder()) {
        Ok(tally) -> #(remember(model, tally), effect.none())
        Error(_) -> #(model, effect.none())
      }
    MeasureChosen(vital:) -> #(Model(..model, vital:), effect.none())
    Searched(message) ->
      case
        picker.update(model.search, message, choices(model, search_choices))
      {
        #(_, Some(choice)) -> #(
          Model(..model, search: picker.new("")),
          browser.go(choice.id),
        )
        #(search, None) -> #(Model(..model, search:), effect.none())
      }
    TellHospital(message) ->
      telling(model, fn(tell) {
        Tell(
          ..tell,
          hospital: choose(
            tell.hospital,
            message,
            choices(model, hospital_choices),
          ),
        )
      })
    TellMedicine(message) ->
      telling(model, fn(tell) {
        Tell(
          ..tell,
          medicine: choose(
            tell.medicine,
            message,
            choices(model, medicine_choices),
          ),
        )
      })
    OutcomeChosen(outcome) ->
      telling(model, fn(tell) { Tell(..tell, outcome: Some(outcome)) })
    DateChosen(text) ->
      telling(model, fn(tell) {
        case day.parse(text) {
          Ok(visited_on) -> Tell(..tell, visited_on:)
          Error(_) -> tell
        }
      })
    TellSubmitted -> submit(model)
    TellAnswered(report, answer) -> answered(model, report, answer)
    TellAgain ->
      telling(model, fn(tell) {
        Tell(..tell, medicine: nobody, outcome: None, status: Writing)
      })
    KeptCleared -> #(
      Model(..model, kept: []),
      browser.write_local(kept_key, "[]"),
    )
    AskHospital(message) -> {
      let #(model, _) =
        asking(model, fn(ask) {
          Ask(
            ..ask,
            hospital: choose(
              ask.hospital,
              message,
              choices(model, hospital_choices),
            ),
          )
        })
      load_entries(model)
    }
    EvidenceChosen(evidence) -> asking(model, fn(ask) { Ask(..ask, evidence:) })
    AskMedicine(message) ->
      asking(model, fn(ask) {
        Ask(
          ..ask,
          medicine: choose(
            ask.medicine,
            message,
            choices(model, medicine_choices),
          ),
        )
      })
    LetterTyped(field, text) ->
      asking(model, fn(ask) {
        case field {
          Name -> Ask(..ask, name: text)
          Document -> Ask(..ask, document: text)
          Contact -> Ask(..ask, contact: text)
        }
      })
    PrintPressed -> #(model, browser.print())
    CopyPressed -> #(
      model,
      browser.copy(letter.to_text(to_letter(model)), Copied),
    )
    Copied(copied) -> #(
      Model(..model, ask: Ask(..model.ask, copied: Some(copied))),
      effect.none(),
    )
  }
}

fn telling(model: Model, change: fn(Tell) -> Tell) -> #(Model, Effect(a)) {
  let tell = change(model.tell)
  let status = case tell.status {
    Refused(_) -> Writing
    other -> other
  }
  #(Model(..model, tell: Tell(..tell, status:)), effect.none())
}

fn asking(model: Model, change: fn(Ask) -> Ask) -> #(Model, Effect(a)) {
  #(Model(..model, ask: Ask(..change(model.ask), copied: None)), effect.none())
}

fn choose(
  choosing: Choosing,
  message: picker.Message,
  choices: fn(String) -> List(Choice),
) -> Choosing {
  let #(picker, chosen) = picker.update(choosing.picker, message, choices)
  let id = case chosen, message {
    Some(choice), _ -> choice.id
    None, picker.Typed(_) -> ""
    None, _ -> choosing.id
  }
  Choosing(picker:, id:)
}

fn choices(
  model: Model,
  find: fn(Index, String) -> List(Choice),
) -> fn(String) -> List(Choice) {
  case model.index {
    Loaded(index) -> find(index, _)
    _ -> fn(_) { [] }
  }
}

// ---------------------------------------------------------------- avisos

fn submit(model: Model) -> #(Model, Effect(Message)) {
  let tell = model.tell
  let refuse = fn(reason) {
    #(
      Model(..model, tell: Tell(..tell, status: Refused(reason))),
      effect.none(),
    )
  }
  case tell.hospital.id, tell.medicine.id, tell.outcome {
    "", _, _ -> refuse("Falta elegir el hospital de la lista.")
    _, "", _ -> refuse("Falta elegir la medicina de la lista.")
    _, _, None -> refuse("Falta decir qué pasó en la farmacia.")
    hospital, medicine, Some(outcome) ->
      case report.check_visit(tell.visited_on, model.today) {
        Error(rejection) -> refuse(report.explain(rejection))
        Ok(visited_on) -> {
          let report = Report(hospital:, medicine:, outcome:, visited_on:)
          case model.api {
            "" -> keep(model, report, KeptHere)
            api -> #(
              Model(..model, tell: Tell(..tell, status: Sending)),
              rsvp.post(
                api <> "/api/v1/reports",
                report.report_to_json(report),
                rsvp.expect_any_response(TellAnswered(report, _)),
              ),
            )
          }
        }
      }
  }
}

/// Guarda la visita en el navegador. Sin servidor, no sale de ahí.
fn keep(
  model: Model,
  report: Report,
  status: Status,
) -> #(Model, Effect(Message)) {
  let others =
    list.filter(model.kept, fn(old) {
      Report(..old, outcome: report.outcome) != report
    })
  let kept = [report, ..others]
  #(
    Model(..model, kept:, tell: Tell(..model.tell, status:)),
    browser.write_local(
      kept_key,
      json.to_string(json.array(kept, report.report_to_json)),
    ),
  )
}

fn answered(
  model: Model,
  report: Report,
  answer: Result(Response(String), rsvp.Error(String)),
) -> #(Model, Effect(Message)) {
  let status = case answer {
    Ok(response) if response.status == 201 ->
      case json.parse(response.body, report.tally_decoder()) {
        Ok(tally) -> Sent(tally)
        Error(_) -> Refused("El servidor respondió algo que no entendimos.")
      }
    Ok(response) ->
      json.parse(response.body, decode.at(["detail"], decode.string))
      |> result.unwrap("El servidor no aceptó el aviso. Intenta en un rato.")
      |> Refused
    Error(_) ->
      Refused(
        "No llegamos al servidor. Tu aviso sigue escrito aquí: intenta cuando tengas señal.",
      )
  }
  case status {
    Sent(tally) -> keep(remember(model, tally), report, status)
    _ -> #(Model(..model, tell: Tell(..model.tell, status:)), effect.none())
  }
}

fn remember(model: Model, tally: Tally) -> Model {
  let reports =
    dict.insert(model.reports, #(tally.hospital, tally.medicine), tally)
  Model(..model, reports:)
}

// ---------------------------------------------------------------- compras

/// Trae las compras de la página abierta. El boletín dice cuántas hay: si son cero, no se pide nada.
fn load_entries(model: Model) -> #(Model, Effect(Message)) {
  let hospital = fn(index, id) {
    bulletin.find_hospital(index, id)
    |> result.map(fn(h) { #("hospitals/" <> id, h.tracked) })
  }
  let medicine = fn(index, id) {
    bulletin.find_medicine(index, id)
    |> result.map(fn(m) { #("medicines/" <> id, m.tracked) })
  }
  let wanted = case model.index, model.route {
    Loaded(index), route.Hospital(id) -> [hospital(index, id)]
    Loaded(index), route.Medicine(id) -> [medicine(index, id)]
    // La carta cita la última compra del hospital elegido y la del Ministerio, si es de su red.
    Loaded(index), route.Ask(..) -> [
      hospital(index, model.ask.hospital.id),
      medicine(index, model.ask.medicine.id),
    ]
    _, _ -> []
  }
  use #(model, sent), #(file, tracked) <- list.fold(result.values(wanted), #(
    model,
    effect.none(),
  ))
  let #(model, next) = load_file(model, file, tracked)
  #(model, effect.batch([sent, next]))
}

fn load_file(
  model: Model,
  file: String,
  tracked: Int,
) -> #(Model, Effect(Message)) {
  let put = fn(file, load) {
    Model(..model, entries: dict.insert(model.entries, file, load))
  }
  case tracked {
    0 -> #(put(file, Loaded([])), effect.none())
    _ ->
      case dict.get(model.entries, file) {
        Ok(Loaded(_)) | Ok(Loading) -> #(model, effect.none())
        _ -> #(
          put(file, Loading),
          rsvp.get(
            "./bulletin/" <> file <> ".json",
            rsvp.expect_json(bulletin.entries_decoder(), EntriesArrived(file, _)),
          ),
        )
      }
  }
}

// ---------------------------------------------------------------- listas para elegir

/// "Avisar" y "Pedir" llegan con el hospital o la medicina ya puestos si se viene de su página.
fn prefill(model: Model) -> Model {
  case model.route, model.index {
    route.Tell(hospital, medicine), Loaded(index) -> {
      let tell = case model.tell.status {
        Sent(_) | KeptHere ->
          Tell(..model.tell, medicine: nobody, outcome: None, status: Writing)
        _ -> model.tell
      }
      Model(
        ..model,
        tell: Tell(
          ..tell,
          hospital: put_hospital(index, hospital, tell.hospital),
          medicine: put_medicine(index, medicine, tell.medicine),
        ),
      )
    }
    route.Ask(hospital, medicine), Loaded(index) ->
      Model(
        ..model,
        ask: Ask(
          ..model.ask,
          hospital: put_hospital(index, hospital, model.ask.hospital),
          medicine: put_medicine(index, medicine, model.ask.medicine),
        ),
      )
    _, _ -> model
  }
}

fn put_hospital(index: Index, id: String, current: Choosing) -> Choosing {
  bulletin.find_hospital(index, id)
  |> result.map(fn(h) { Choosing(picker.new(h.name), h.id) })
  |> result.unwrap(current)
}

fn put_medicine(index: Index, id: String, current: Choosing) -> Choosing {
  bulletin.find_medicine(index, id)
  |> result.map(fn(m) { Choosing(picker.new(bulletin.medicine_label(m)), m.id) })
  |> result.unwrap(current)
}

pub fn hospital_choices(index: Index, query: String) -> List(Choice) {
  search.best(
    index.hospitals,
    query,
    6,
    fn(h) { h.name <> " " <> h.city },
    fn(h) {
      // Los hospitales del catálogo van antes que los centros y distritos con nombre parecido.
      case h.network {
        "" -> 0
        _ -> 1
      }
    },
  )
  |> list.map(fn(h) { Choice(h.id, h.name, place(index, h)) })
}

pub fn medicine_choices(index: Index, query: String) -> List(Choice) {
  search.best(index.medicines, query, 7, bulletin.medicine_label, fn(m) {
    m.tracked
  })
  |> list.map(fn(m) {
    Choice(m.id, bulletin.medicine_label(m), bulletin.plain_form(m.form))
  })
}

/// El buscador de la portada junta las tres cosas; el id de cada resultado es su dirección.
pub fn search_choices(index: Index, query: String) -> List(Choice) {
  let provinces =
    search.best(index.provinces, query, 2, fn(p) { p.name }, fn(_) { 0 })
    |> list.map(fn(p) {
      Choice(route.href(route.Province(p.id)), p.name, "Provincia")
    })
  let hospitals =
    hospital_choices(index, query)
    |> list.take(3)
    |> list.map(fn(c) { Choice(..c, id: route.href(route.Hospital(c.id))) })
  let medicines =
    medicine_choices(index, query)
    |> list.map(fn(c) { Choice(..c, id: route.href(route.Medicine(c.id))) })
  list.flatten([provinces, hospitals, medicines]) |> list.take(8)
}

pub fn place(index: Index, hospital: bulletin.Hospital) -> String {
  let province =
    bulletin.find_province(index, hospital.province)
    |> result.map(fn(p) { p.name })
    |> result.unwrap("")
  case hospital.city {
    "" -> province
    city if city == province -> city
    city -> city <> ", " <> province
  }
}

// ---------------------------------------------------------------- carta y títulos

pub fn to_letter(model: Model) -> Letter {
  let ask = model.ask
  let city = case model.index {
    Loaded(index) ->
      bulletin.find_hospital(index, ask.hospital.id)
      |> result.map(fn(h) { h.city })
      |> result.unwrap("")
    _ -> ""
  }
  Letter(
    hospital: ask.hospital.picker.text,
    city:,
    medicine: ask.medicine.picker.text,
    name: ask.name,
    document: ask.document,
    contact: ask.contact,
    date: model.today,
    evidence: case ask.evidence {
      True -> evidence(model)
      False -> letter.no_evidence
    },
  )
}

/// Lo que se sabe de la medicina y el hospital elegidos en la carta.
pub fn evidence(model: Model) -> letter.Evidence {
  let #(hospital, medicine) = #(model.ask.hospital.id, model.ask.medicine.id)
  let visits =
    list.filter(model.kept, fn(r) {
      r.hospital == hospital
      && r.medicine == medicine
      && r.outcome != report.Found
    })
  // Muchos contratos dan solo el nombre de la medicina: también cuentan, y la carta lo aclara.
  let generic = case model.index {
    Loaded(index) ->
      bulletin.find_medicine(index, medicine)
      |> result.map(fn(m) { m.generic })
      |> result.unwrap(medicine)
    _ -> medicine
  }
  let purchase = case dict.get(model.entries, "hospitals/" <> hospital) {
    Ok(Loaded(entries)) ->
      list.filter(entries, fn(e) { e.id == medicine || e.id == generic })
      |> list.max(fn(x, y) { day.compare(x.last_on, y.last_on) })
      |> result.map(cite)
      |> option.from_result
    _ -> None
  }
  let central =
    central_purchase(model, hospital, medicine)
    |> option.from_result
    |> option.then(fn(bought) {
      let newer = case purchase {
        Some(own) ->
          day.compare({ bought.1 }.bought_on, own.bought_on) == order.Gt
        None -> True
      }
      case newer {
        True -> Some(bought)
        False -> None
      }
    })
  let official = case model.index {
    Loaded(index) ->
      bulletin.find_hospital(index, hospital)
      |> result.try(fn(h) { list.last(h.readings) })
      |> result.map(fn(r) { #(r.percent, say.month(r.month)) })
      |> option.from_result
    _ -> None
  }
  letter.Evidence(
    visits: list.map(visits, fn(r) { r.visited_on }) |> list.sort(day.compare),
    partly: list.any(visits, fn(r) { r.outcome == report.Partial }),
    purchase:,
    central:,
    official:,
  )
}

/// La última compra de esa medicina para la red del Ministerio, si el hospital es de ella.
fn central_purchase(
  model: Model,
  hospital: String,
  medicine: String,
) -> Result(#(Buyer, letter.Purchase), Nil) {
  use index <- result.try(case model.index {
    Loaded(index) -> Ok(index)
    _ -> Error(Nil)
  })
  use place <- result.try(bulletin.find_hospital(index, hospital))
  let buyers =
    option.values([
      option.map(index.central, pair.new(_, bulletin.Ministry)),
      option.map(index.company, pair.new(_, bulletin.Company)),
    ])
  use <- bool.guard(
    place.network != "MSP" || list.key_find(buyers, place.id) != Error(Nil),
    Error(Nil),
  )
  use entries <- result.try(
    case dict.get(model.entries, "medicines/" <> medicine) {
      Ok(Loaded(entries)) -> Ok(entries)
      _ -> Error(Nil)
    },
  )
  list.filter_map(entries, fn(e) {
    list.key_find(buyers, e.id) |> result.map(fn(by) { #(by, cite(e)) })
  })
  |> list.max(fn(x, y) { day.compare({ x.1 }.bought_on, { y.1 }.bought_on) })
}

fn cite(e: bulletin.Entry) -> letter.Purchase {
  letter.Purchase(
    process: e.process,
    bought_on: e.last_on,
    units: option.map(e.units, say.thousands),
    unclear: e.unclear,
  )
}

pub fn title(model: Model) -> String {
  let named = fn(name) { name <> " · botica" }
  let found = fn(find: fn(Index) -> Result(String, Nil)) {
    case model.index {
      Loaded(index) ->
        named(result.unwrap(find(index), "Este casillero no existe"))
      _ -> "botica"
    }
  }
  case model.route {
    route.Home -> "botica: qué medicinas faltan en los hospitales públicos"
    route.Province(id) -> {
      use index <- found
      bulletin.find_province(index, id) |> result.map(fn(p) { p.name })
    }
    route.Hospital(id) -> {
      use index <- found
      bulletin.find_hospital(index, id) |> result.map(fn(h) { h.name })
    }
    route.Medicine(id) -> {
      use index <- found
      bulletin.find_medicine(index, id) |> result.map(bulletin.medicine_label)
    }
    route.Tell(..) -> named("Contar cómo me fue")
    route.Ask(..) -> named("Pedir explicaciones")
    route.Method -> named("Cómo sabemos")
    route.Lost -> named("Este casillero no existe")
  }
}

pub fn entry_files(model: Model) -> List(#(String, Load(List(Entry)))) {
  dict.to_list(model.entries)
}

pub fn compare_days(x: Day, y: Day) -> order.Order {
  day.compare(x, y)
}
