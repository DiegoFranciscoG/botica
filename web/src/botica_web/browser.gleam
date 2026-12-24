//// Efectos del navegador.

import botica_core/day.{type Day}
import lustre/effect.{type Effect}

pub fn today() -> Day {
  day.from_number(do_today())
}

@external(javascript, "./browser_ffi.mjs", "today")
fn do_today() -> Int

@external(javascript, "./browser_ffi.mjs", "hash")
pub fn hash() -> String

@external(javascript, "./browser_ffi.mjs", "apiBase")
pub fn api_base() -> String

@external(javascript, "./browser_ffi.mjs", "readLocal")
pub fn read_local(key: String) -> String

@external(javascript, "./browser_ffi.mjs", "onHashChange")
fn do_on_hash_change(dispatch: fn(String) -> Nil) -> Nil

pub fn on_hash_change(to_message: fn(String) -> message) -> Effect(message) {
  use dispatch <- effect.from
  do_on_hash_change(fn(hash) { dispatch(to_message(hash)) })
}

@external(javascript, "./browser_ffi.mjs", "setHash")
fn do_set_hash(hash: String) -> Nil

pub fn go(hash: String) -> Effect(message) {
  use _ <- effect.from
  do_set_hash(hash)
}

@external(javascript, "./browser_ffi.mjs", "setTitle")
fn do_set_title(title: String) -> Nil

pub fn set_title(title: String) -> Effect(message) {
  use _ <- effect.from
  do_set_title(title)
}

@external(javascript, "./browser_ffi.mjs", "goToHeading")
fn do_go_to_heading() -> Nil

pub fn go_to_heading() -> Effect(message) {
  use _, _ <- effect.after_paint
  do_go_to_heading()
}

@external(javascript, "./browser_ffi.mjs", "printPage")
fn do_print() -> Nil

pub fn print() -> Effect(message) {
  use _ <- effect.from
  do_print()
}

@external(javascript, "./browser_ffi.mjs", "copy")
fn do_copy(text: String, done: fn(Bool) -> Nil) -> Nil

pub fn copy(text: String, to_message: fn(Bool) -> message) -> Effect(message) {
  use dispatch <- effect.from
  do_copy(text, fn(copied) { dispatch(to_message(copied)) })
}

@external(javascript, "./browser_ffi.mjs", "writeLocal")
fn do_write_local(key: String, value: String) -> Nil

pub fn write_local(key: String, value: String) -> Effect(message) {
  use _ <- effect.from
  do_write_local(key, value)
}

@external(javascript, "./browser_ffi.mjs", "listen")
fn do_listen(url: String, on_report: fn(String) -> Nil) -> Nil

pub fn listen(
  url: String,
  to_message: fn(String) -> message,
) -> Effect(message) {
  use dispatch <- effect.from
  do_listen(url, fn(data) { dispatch(to_message(data)) })
}
