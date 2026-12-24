import gleam/list
import gleam/string

/// Un informe de caída como el de la conexión a la base, con la contraseña en el estado.
@external(erlang, "log_test_ffi", "crash_report")
fn crash_report(password: String) -> String

@external(erlang, "log_test_ffi", "plain_line")
fn plain_line(text: String) -> String

pub fn crash_reports_do_not_show_the_password_test() {
  let shown = crash_report("contraseña-secreta")
  assert !string.contains(shown, "contraseña-secreta")
  assert string.contains(shown, "undef")
}

pub fn other_lines_pass_test() {
  assert string.contains(plain_line("todo bien"), "todo bien")
}

@external(erlang, "log_test_ffi", "reasons")
fn reasons() -> List(String)

pub fn every_kind_of_report_is_shortened_test() {
  let lines = reasons()
  assert !list.any(lines, string.contains(_, "secreto"))
  let assert [shutdown, crash, ..] = lines
  assert string.contains(shutdown, "shutdown")
  assert string.contains(crash, "badmatch")
}
