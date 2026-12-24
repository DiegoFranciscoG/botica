import botica_core/search

const names = [
  #("Ácido fólico 1 mg", 5),
  #("Ácido fólico 5 mg", 9),
  #("Losartán 50 mg", 3),
  #("Hierro + ácido fólico", 20),
  #("Paracetamol 500 mg", 8),
  #("Paracetamol 120 mg/5 mL, jarabe o gotas", 2),
]

fn find(query) {
  search.best(names, query, 3, fn(n) { n.0 }, fn(n) { n.1 })
}

pub fn without_accents_test() {
  assert find("losartan") == [#("Losartán 50 mg", 3)]
  assert find("LOSARTÁN 50") == [#("Losartán 50 mg", 3)]
}

pub fn what_starts_the_same_goes_first_test() {
  assert find("acido folico")
    == [
      #("Ácido fólico 5 mg", 9),
      #("Ácido fólico 1 mg", 5),
      #("Hierro + ácido fólico", 20),
    ]
}

pub fn every_word_counts_test() {
  assert find("paracetamol jarabe")
    == [#("Paracetamol 120 mg/5 mL, jarabe o gotas", 2)]
  assert find("paracetamol losartan") == []
  assert find("  ") == []
}

pub fn limit_test() {
  assert search.best([1, 2, 3], "a", 2, fn(_) { "a" }, fn(n) { n }) == [3, 2]
}
