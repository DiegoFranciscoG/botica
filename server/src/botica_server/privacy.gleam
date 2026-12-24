//// Cómo se cuenta gente sin saber quién es.
////
//// Las huellas salen de una función de un solo sentido con una clave que solo tiene el servidor.
//// Como incluyen el hospital y la medicina, no sirven para seguir a nadie: dos avisos de la misma
//// persona sobre medicinas distintas tienen huellas que no se parecen en nada.

import gleam/bit_array
import gleam/crypto
import gleam/int
import gleam/list
import gleam/string

pub type Visitor {
  /// `network` es la dirección IPv4, o la mitad de red de una IPv6.
  Visitor(network: String, agent: String)
}

pub type Keys {
  Keys(reporter: BitArray, origin: BitArray)
}

pub fn visitor(address: String, agent: String) -> Visitor {
  Visitor(network: network(address), agent:)
}

pub fn keys(
  secret: String,
  visitor: Visitor,
  hospital: String,
  medicine: String,
) -> Keys {
  let origin = [visitor.network, hospital, medicine]
  Keys(
    reporter: digest(secret, ["persona", visitor.agent, ..origin]),
    origin: digest(secret, ["conexion", ..origin]),
  )
}

fn digest(secret: String, parts: List(String)) -> BitArray {
  // El largo va delante de cada parte: así "a" y "bc" nunca se confunden con "ab" y "c".
  let message =
    parts
    |> list.map(fn(part) {
      int.to_string(string.code_unit_size(part)) <> ":" <> part
    })
    |> string.concat
  crypto.hmac(
    bit_array.from_string(message),
    crypto.Sha256,
    bit_array.from_string(secret),
  )
}

/// Un teléfono con IPv6 cambia de dirección cuando quiere, pero no de red: se usan los primeros 64
/// bits. Las IPv4 escritas como IPv6 ("::ffff:10.0.0.1") vuelven a su forma corta.
pub fn network(address: String) -> String {
  let address = string.lowercase(string.trim(address))
  case string.contains(address, ":") {
    False -> address
    True ->
      case string.split(address, ":") |> list.last {
        Ok(last) ->
          case string.contains(last, ".") {
            True -> last
            False -> string.join(list.take(expand(address), 4), ":")
          }
        Error(_) -> address
      }
  }
}

fn expand(address: String) -> List(String) {
  let groups = fn(text) {
    string.split(text, ":") |> list.filter(fn(group) { group != "" })
  }
  let full = case string.split_once(address, "::") {
    Error(_) -> groups(address)
    Ok(#(left, right)) -> {
      let left = groups(left)
      let right = groups(right)
      let gap = 8 - list.length(left) - list.length(right)
      list.flatten([left, list.repeat("0", int.max(gap, 0)), right])
    }
  }
  list.map(full, fn(group) {
    case drop_zeros(group) {
      "" -> "0"
      short -> short
    }
  })
}

fn drop_zeros(group: String) -> String {
  case group {
    "0" <> rest -> drop_zeros(rest)
    _ -> group
  }
}
