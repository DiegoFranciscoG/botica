//// Un buscador con lista: se escribe, se baja con las flechas y se elige con Enter o con el dedo.

import gleam/dynamic/decode
import gleam/int
import gleam/list
import gleam/option.{type Option, None, Some}
import lustre/attribute.{type Attribute} as a
import lustre/element.{type Element}
import lustre/element/html
import lustre/event

pub type Picker {
  Picker(text: String, open: Bool, active: Int)
}

pub type Choice {
  Choice(id: String, text: String, detail: String)
}

pub type Message {
  Typed(String)
  /// Flechas: +1 baja, -1 sube y 0 solo abre la lista.
  Moved(Int)
  Entered
  Chosen(Choice)
  Closed
}

pub fn new(text: String) -> Picker {
  Picker(text:, open: False, active: 0)
}

/// Devuelve también lo elegido, si con este mensaje se eligió algo.
///
/// La lista se calcula aquí con lo que hay escrito en este momento, no con lo que estaba dibujado:
/// quien escribe rápido aprieta Enter antes de que la pantalla se entere.
pub fn update(
  picker: Picker,
  message: Message,
  choices: fn(String) -> List(Choice),
) -> #(Picker, Option(Choice)) {
  case message {
    Typed(text) -> #(Picker(text:, open: text != "", active: 0), None)
    Moved(step) ->
      case list.length(choices(picker.text)) {
        0 -> #(picker, None)
        count -> #(
          Picker(
            ..picker,
            open: True,
            active: { picker.active + step + count } % count,
          ),
          None,
        )
      }
    Entered ->
      case picker.open, list.drop(choices(picker.text), picker.active) {
        True, [choice, ..] -> #(new(choice.text), Some(choice))
        _, _ -> #(picker, None)
      }
    Chosen(choice) -> #(new(choice.text), Some(choice))
    Closed -> #(Picker(..picker, open: False), None)
  }
}

pub fn view(
  picker: Picker,
  id id: String,
  choices choices: List(Choice),
  empty empty: String,
  attributes attributes: List(Attribute(Message)),
) -> Element(Message) {
  let open = picker.open && picker.text != ""
  let list_id = id <> "-lista"
  let option_id = fn(index) { id <> "-" <> int.to_string(index) }
  html.div([a.class("buscador")], [
    html.input([
      a.id(id),
      a.type_("text"),
      a.role("combobox"),
      a.value(picker.text),
      a.autocomplete("off"),
      a.attribute("autocapitalize", "none"),
      a.attribute("spellcheck", "false"),
      a.aria_autocomplete("list"),
      a.aria_controls(list_id),
      a.aria_expanded(open),
      case open && choices != [] {
        True -> a.aria_activedescendant(option_id(picker.active))
        False -> a.none()
      },
      event.on_input(Typed),
      event.on_blur(Closed),
      event.advanced("keydown", keys(picker)),
      ..attributes
    ]),
    html.ul(
      [
        a.id(list_id),
        a.role("listbox"),
        a.aria_label("Resultados"),
        a.hidden(!open),
      ],
      case open, choices {
        False, _ -> []
        True, [] -> [
          html.li([a.class("vacio"), a.role("option"), a.aria_disabled(True)], [
            html.text(empty),
          ]),
        ]
        True, _ ->
          list.index_map(choices, fn(choice, index) {
            html.li(
              [
                a.id(option_id(index)),
                a.role("option"),
                a.aria_selected(index == picker.active),
                // mousedown y no click: el clic le quita el foco al campo y cierra la lista antes.
                event.on("mousedown", decode.success(Chosen(choice)))
                  |> event.prevent_default,
              ],
              [
                html.span([], [html.text(choice.text)]),
                html.small([], [html.text(choice.detail)]),
              ],
            )
          })
      },
    ),
  ])
}

fn keys(picker: Picker) -> decode.Decoder(event.Handler(Message)) {
  let handle = fn(message) {
    decode.success(event.handler(
      message,
      prevent_default: True,
      stop_propagation: False,
    ))
  }
  use key <- decode.field("key", decode.string)
  case key, picker.open {
    "ArrowDown", True -> handle(Moved(1))
    "ArrowDown", False -> handle(Moved(0))
    "ArrowUp", True -> handle(Moved(-1))
    "Escape", True -> handle(Closed)
    // Enter elige de la lista; el formulario se envía con su botón.
    "Enter", _ -> handle(Entered)
    _, _ -> decode.failure(event.handler(Closed, False, False), "Key")
  }
}
