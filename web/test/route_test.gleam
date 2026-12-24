import botica_web/route.{
  Ask, Home, Hospital, Lost, Medicine, Method, Province, Tell,
}
import gleam/list
import gleam/string

pub fn there_and_back_test() {
  [
    Home,
    Province("azuay"),
    Hospital("vicente-corral-moscoso"),
    Medicine("losartan-solido-oral-50-mg"),
    Tell("", ""),
    Tell("h", ""),
    Tell("", "m"),
    Ask("", ""),
    Ask("h", "m"),
    Method,
  ]
  |> list.each(fn(route) {
    assert route.parse(string.drop_start(route.href(route), 1)) == route
  })
}

pub fn unknown_test() {
  assert route.parse("") == Home
  assert route.parse("/nada") == Lost
  assert route.parse("contenido") == Lost
}
