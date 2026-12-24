import botica_web/state
import botica_web/view
import lustre

pub fn main() -> Nil {
  let app = lustre.application(state.init, state.update, view.page)
  let assert Ok(_) = lustre.start(app, "#app", Nil)
  Nil
}
