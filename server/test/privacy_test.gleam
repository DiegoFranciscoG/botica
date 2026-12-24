import botica_server/privacy.{Visitor}
import gleam/bit_array

const secret = "clave-de-pruebas-con-mas-de-32-letras"

fn keys(visitor, hospital, medicine) {
  privacy.keys(secret, visitor, hospital, medicine)
}

pub fn same_person_same_pair_test() {
  let ana = Visitor("10.0.0.1", "Firefox")
  assert keys(ana, "h1", "m1") == keys(ana, "h1", "m1")
  assert bit_array.byte_size(keys(ana, "h1", "m1").reporter) == 32
}

pub fn same_person_cannot_be_followed_test() {
  let ana = Visitor("10.0.0.1", "Firefox")
  let a = keys(ana, "h1", "m1")
  let b = keys(ana, "h1", "m2")
  let c = keys(ana, "h2", "m1")
  assert a.reporter != b.reporter && a.reporter != c.reporter
  assert a.origin != b.origin && a.origin != c.origin
}

pub fn two_people_on_one_connection_test() {
  let ana = keys(Visitor("10.0.0.1", "Firefox"), "h1", "m1")
  let luis = keys(Visitor("10.0.0.1", "Safari"), "h1", "m1")
  assert ana.reporter != luis.reporter
  assert ana.origin == luis.origin
}

pub fn parts_do_not_run_together_test() {
  assert keys(Visitor("1", "2"), "ab", "c")
    != keys(Visitor("1", "2"), "a", "bc")
}

pub fn another_secret_test() {
  let ana = Visitor("10.0.0.1", "Firefox")
  assert privacy.keys("otra", ana, "h1", "m1") != keys(ana, "h1", "m1")
}

pub fn network_test() {
  assert privacy.network("190.15.128.4") == "190.15.128.4"
  assert privacy.network("::ffff:190.15.128.4") == "190.15.128.4"
  assert privacy.network("2800:0BF0:0a1:22:aaaa:1:2:3") == "2800:bf0:a1:22"
  assert privacy.network("2800:bf0::1") == "2800:bf0:0:0"
  assert privacy.network("::1") == "0:0:0:0"
}
