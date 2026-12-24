import botica_server/bulletin_shelf
import gleam/erlang/process
import gleam/list
import gleam/string
import simplifile
import support

const folder = "build/percha"

fn ids(name) {
  list.map(bulletin_shelf.take(name).hospitals, fn(h) { h.id })
}

/// Espera hasta que `ready` se cumpla, un par de segundos como mucho.
fn wait(tries: Int, ready: fn() -> Bool) -> Bool {
  case ready() {
    True -> True
    False if tries > 0 -> {
      process.sleep(50)
      wait(tries - 1, ready)
    }
    False -> False
  }
}

pub fn a_new_bulletin_enters_without_restarting_test() {
  use db <- support.database
  let path = folder <> "/index.json"
  let assert Ok(text) = simplifile.read("test/fixtures/site_index.json")
  let assert Ok(_) = simplifile.create_directory_all(folder)
  let assert Ok(_) = simplifile.write(path, "{")
  let name = process.new_name("percha")
  let assert Ok(_) = bulletin_shelf.start(name, db, path, support.index(), 20)

  // Uno roto no reemplaza al que ya funciona.
  process.sleep(100)
  assert ids(name) == ["hospital-uno", "hospital-dos"]

  // La fecha de un archivo se guarda en segundos.
  process.sleep(1100)
  let assert Ok(_) =
    simplifile.write(
      path,
      string.replace(text, "hospital-dos", "hospital-tres"),
    )
  assert wait(40, fn() { ids(name) == ["hospital-uno", "hospital-tres"] })
}

pub fn it_explains_what_it_cannot_read_test() {
  let assert Error(reason) = bulletin_shelf.read("no-hay.json")
  assert string.contains(reason, "no se pudo leer no-hay.json")
}
