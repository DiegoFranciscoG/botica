import botica_web/picker.{Choice, Chosen, Closed, Entered, Moved, Picker, Typed}
import gleam/list
import gleam/option.{None, Some}
import gleam/string

const all = [
  Choice("losartan-50", "Losartán 50 mg", "tabletas"),
  Choice("losartan-100", "Losartán 100 mg", "tabletas"),
  Choice("loratadina", "Loratadina 10 mg", "tabletas"),
]

fn find(text) {
  list.filter(all, fn(c) { string.starts_with(c.text, text) })
}

fn after(messages) {
  list.fold(messages, #(picker.new(""), None), fn(state, message) {
    picker.update(state.0, message, find)
  })
}

pub fn typing_opens_the_list_test() {
  assert after([Typed("Lo")]) == #(Picker("Lo", True, 0), None)
  assert after([Typed("Lo"), Typed("")]) == #(Picker("", False, 0), None)
  assert after([Typed("Lo"), Closed]) == #(Picker("Lo", False, 0), None)
}

pub fn arrows_go_around_test() {
  let active = fn(messages) { after([Typed("Lo"), ..messages]).0.active }
  assert active([Moved(1)]) == 1
  assert active([Moved(-1)]) == 2
  assert active([Moved(1), Moved(1), Moved(1)]) == 0
  assert after([Typed("nada"), Moved(1)]) == #(Picker("nada", True, 0), None)
}

pub fn enter_uses_what_is_written_now_test() {
  // Todo seguido, sin que la pantalla alcance a dibujar en medio.
  let assert [_, second, third] = all
  assert after([Typed("Los"), Moved(1), Entered])
    == #(Picker("Losartán 100 mg", False, 0), Some(second))
  assert after([Typed("Los"), Moved(1), Typed("Lor"), Entered]).1 == Some(third)
  assert after([Typed("Los"), Closed, Entered]).1 == None
  assert after([Typed("nada"), Entered]).1 == None
}

pub fn choosing_with_the_finger_test() {
  let assert [first, ..] = all
  assert after([Typed("Los"), Chosen(first)])
    == #(Picker("Losartán 50 mg", False, 0), Some(first))
}
