import json
from datetime import date

import pytest

import ejemplo
from botica import bulletin, cli

TODAY = date(2026, 12, 24)


@pytest.fixture(scope="module")
def built(tmp_path_factory, sample_file, catalogs):
    target = tmp_path_factory.mktemp("boletin")
    return target, bulletin.build([sample_file], catalogs, target, TODAY)


def entries_of(target, folder, key):
    return json.loads((target / folder / f"{key}.json").read_text(encoding="utf-8"))


def test_what_comes_in_the_repository_has_no_examples(catalogs):
    """El boletín que ve la gente antes de la primera lectura: catálogos y cifras oficiales, nada más."""
    folder = catalogs.parent / "web" / "public" / "bulletin"
    index = json.loads((folder / "index.json").read_text(encoding="utf-8"))
    assert index["kind"] == "base"
    assert index["purchases_to"] is None and index["model"] is None
    assert [p.name for p in folder.iterdir()] == ["index.json"]
    assert all(h["tracked"] == 0 for h in index["hospitals"])
    assert "muestra" not in json.dumps(index, ensure_ascii=False).lower()


def test_the_repository_copy_is_up_to_date(catalogs, tmp_path):
    folder = catalogs.parent / "web" / "public" / "bulletin"
    kept = json.loads((folder / "index.json").read_text(encoding="utf-8"))
    assert bulletin.base(catalogs, tmp_path, date.fromisoformat(kept["generated_on"])) == kept


def test_files_and_index_agree(built):
    target, index = built
    assert json.loads((target / "index.json").read_text(encoding="utf-8")) == index
    for folder in ("hospitals", "medicines"):
        for item in index[folder]:
            path = target / folder / f"{item['id']}.json"
            assert path.exists() == (item["tracked"] > 0)
            if item["tracked"]:
                assert len(entries_of(target, folder, item["id"])) == item["tracked"]


def test_entries(built):
    target, index = built
    for item in index["hospitals"]:
        if not item["tracked"]:
            continue
        entries = entries_of(target, "hospitals", item["id"])
        assert sum(e["late"] for e in entries) == item["late"]
        for e in entries:
            assert e["process"].startswith("SIE-MUESTRA-") and e["units"] > 0
            if e["every_days"] is None:
                assert e["purchases"] < bulletin.MIN_PURCHASES
                assert e["due_on"] is None and not e["late"] and e["risk"] is None
            assert e["risk"] is None or (e["risk"] % 5 == 0 and 0 <= e["risk"] <= 100)


def test_the_front_page_gets_one_purchase_per_place(built):
    target, index = built
    recent = index["recent"]
    assert len({r["hospital"] for r in recent}) == len(recent) == bulletin.RECENT
    assert [r["bought_on"] for r in recent] == sorted((r["bought_on"] for r in recent), reverse=True)
    assert recent[0]["bought_on"] == index["purchases_to"]
    for r in recent:
        entry = next(e for e in entries_of(target, "hospitals", r["hospital"]) if e["id"] == r["medicine"])
        assert (entry["last_on"], entry["units"], entry["process"]) == (
            r["bought_on"],
            r["units"],
            r["process"],
        )


def test_two_purchases_do_not_make_a_habit(tmp_path, catalogs, process, write_lines):
    lines = [
        process(ocid=f"ocds-5wno2w-CE-{i}-9", awarded=day, released=day, quantity=units)
        for i, (day, units) in enumerate([("2026-01-10", 500), ("2026-06-10", 700), ("2026-06-10", 900)])
    ]
    bulletin.build([write_lines(*lines)], catalogs, tmp_path / "b", TODAY)
    (entry,) = entries_of(tmp_path / "b", "hospitals", "vicente-corral-moscoso")
    assert entry == {
        "id": "losartan-solido-oral-50-mg",
        "last_on": "2026-06-10",
        "units": 900,
        "process": "CE-2",
        "purchases": 2,
        "every_days": None,
        "due_on": None,
        "late": False,
        "risk": None,
        "unclear": False,
        "central": None,
    }


def test_a_lot_is_not_one_unit(tmp_path, catalogs, process, write_lines):
    """Las subastas anotan "1" por el lote completo; en catálogo, 1 sí es una unidad."""
    lines = [
        process(ocid="ocds-5wno2w-SIE-HVCM-1-9", awarded="2026-06-10", released="2026-06-10", quantity=1),
        process(
            ocid="ocds-5wno2w-CE-1-9",
            awarded="2026-06-10",
            released="2026-06-10",
            quantity=1,
            description="Enalapril, Sólido oral, 10 mg",
            cpc=None,
        ),
    ]
    index = bulletin.build([write_lines(*lines)], catalogs, tmp_path / "b", TODAY)
    entries = entries_of(tmp_path / "b", "hospitals", "vicente-corral-moscoso")
    assert {e["process"]: e["units"] for e in entries} == {"SIE-HVCM-1": None, "CE-1": 1}
    assert index["recent"][0]["units"] in (None, 1)


LOSARTAN = "losartan-solido-oral-50-mg"
HABIT = ("2025-01-10", "2025-04-10", "2025-07-10", "2025-10-10")


def orders(process, days, **changes):
    return [process(ocid=f"ocds-5wno2w-CE-{d}-9", awarded=d, released=d, **changes) for d in days]


def test_a_place_that_keeps_buying_can_be_late(tmp_path, catalogs, process, write_lines):
    other = {"description": "Enalapril, Sólido oral, 10 mg", "cpc": None}
    lines = orders(process, HABIT) + orders(process, ["2026-06-10"], **other)
    index = bulletin.build([write_lines(*lines)], catalogs, tmp_path / "b", TODAY)
    place = next(h for h in index["hospitals"] if h["id"] == "vicente-corral-moscoso")
    assert (place["habit"], place["late"], place["last_on"]) == ("holds", 1, "2026-06-10")
    late = [e for e in entries_of(tmp_path / "b", "hospitals", place["id"]) if e["late"]]
    assert [e["id"] for e in late] == [LOSARTAN]


def test_a_place_that_stopped_buying_is_not_late(tmp_path, catalogs, process, write_lines):
    """El Ministerio compra ahora por sus hospitales: sin contratos propios no se deduce nada."""
    elsewhere = {"buyer": "HOSPITAL DE MUESTRA CAPULI"}
    lines = orders(process, HABIT) + orders(process, ["2026-06-10"], **elsewhere)
    index = bulletin.build([write_lines(*lines)], catalogs, tmp_path / "b", TODAY)
    place = next(h for h in index["hospitals"] if h["id"] == "vicente-corral-moscoso")
    assert (place["habit"], place["late"], place["last_on"]) == ("quiet", 0, "2025-10-10")
    (entry,) = entries_of(tmp_path / "b", "hospitals", place["id"])
    assert entry["every_days"] and entry["due_on"] is None and not entry["late"]


def test_when_nearly_everything_is_late_the_habit_changed(
    tmp_path, catalogs, process, write_lines, medicines
):
    named = [m for m in medicines if m.form == "Sólido oral" and "/" not in m.strength][:12]
    lines = []
    for i, m in enumerate(named):
        days = [f"{d[:-2]}{i + 1:02d}" for d in HABIT]
        changes = {"description": m.name, "cpc": m.cpcs[0]}
        lines += [process(ocid=f"ocds-5wno2w-CE-{i}-{d}-9", awarded=d, released=d, **changes) for d in days]
    lines += orders(process, ["2026-06-10"], description="Calcio cloruro dihidrato", cpc="3526074494")
    lines += orders(process, ["2026-06-11"], buyer="HOSPITAL DE MUESTRA CAPULI")
    index = bulletin.build([write_lines(*lines)], catalogs, tmp_path / "b", TODAY)
    place = next(h for h in index["hospitals"] if h["id"] == "vicente-corral-moscoso")
    assert (place["habit"], place["usual"], place["overdue"], place["late"]) == ("changed", 12, 12, 0)


MISSING = ["2025-10", "2026-01"]


@pytest.fixture
def missing_months(monkeypatch):
    monkeypatch.setattr("botica.ocds.missing_months", lambda orders: MISSING)


def test_a_month_the_source_lacks_is_not_a_delay(tmp_path, catalogs, process, write_lines, missing_months):
    """Pudo comprar en enero, que la fuente no trae: el plazo corre desde febrero y vence en mayo."""
    other = {"description": "Enalapril, Sólido oral, 10 mg", "cpc": None}
    days = ("2025-01-10", "2025-04-10", "2025-07-10")
    for last, late in (("2026-03-20", False), ("2026-10-20", True)):
        lines = orders(process, days) + orders(process, [last], **other)
        index = bulletin.build([write_lines(*lines)], catalogs, tmp_path / "b", TODAY)
        assert index["gaps"] == MISSING
        entries = entries_of(tmp_path / "b", "hospitals", "vicente-corral-moscoso")
        entry = next(e for e in entries if e["id"] == LOSARTAN)
        assert entry["late"] is late
        assert entry["due_on"] > "2026-03-31" and entry["last_on"] == "2025-07-10"


def test_the_last_missing_day():
    assert bulletin.gap_end([], TODAY) is None
    assert bulletin.gap_end(["2025-12", "2025-04"], TODAY) == date(2025, 12, 31)
    assert bulletin.gap_end(["2026-02"], TODAY) == date(2026, 2, 28)


MINISTRY = {"buyer": "MINISTERIO DE SALUD PUBLICA MATRIZ", "region": "PICHINCHA", "ruc": "1760001120001"}


def test_what_the_ministry_bought_is_not_missing(tmp_path, catalogs, process, write_lines):
    """Al hospital le tocaba comprar dos medicinas y el Ministerio compró una."""
    other = {"description": "Enalapril, Sólido oral, 10 mg", "cpc": None}
    lines = orders(process, HABIT) + [
        process(ocid=f"ocds-5wno2w-CE-E{d}-9", awarded=d, released=d, **other) for d in HABIT
    ]
    lines += [process(ocid="ocds-5wno2w-CE-M-9", awarded="2026-06-10", released="2026-06-10", **MINISTRY)]
    index = bulletin.build([write_lines(*lines)], catalogs, tmp_path / "b", TODAY)
    assert index["central"] == {"network": "MSP", "hospital": MINISTRY["ruc"], "company": None}
    place = next(h for h in index["hospitals"] if h["id"] == "vicente-corral-moscoso")
    # Hace ocho meses que no firma contratos propios, pero ya se sabe quién compra por él.
    assert (place["habit"], place["late"], place["covered"]) == ("central", 1, 1)
    entries = {e["id"]: e for e in entries_of(tmp_path / "b", "hospitals", place["id"])}
    assert entries[LOSARTAN]["central"] == {
        "on": "2026-06-10",
        "units": 1000,
        "process": "CE-M",
        "medicine": LOSARTAN,
        "company": False,
    }
    assert not entries[LOSARTAN]["late"] and entries["enalapril-solido-oral-10-mg"]["late"]


COMPANY = {
    "buyer": "EMPRESA PUBLICA DE ABASTECIMIENTO, INFRAESTRUCTURA Y LOGISTICA EN SALUD AIL E.P.",
    "region": "PICHINCHA",
    "ruc": "1768000000001",
}


def test_the_supply_company_buys_for_the_ministry_too(tmp_path, catalogs, process, write_lines):
    """Desde 2026 la red del Ministerio la abastece también una empresa pública."""
    lines = orders(process, HABIT)
    for day, buyer in (("2026-05-10", MINISTRY), ("2026-06-10", COMPANY)):
        lines += [process(ocid=f"ocds-5wno2w-CE-{buyer['ruc']}-9", awarded=day, released=day, **buyer)]
    index = bulletin.build([write_lines(*lines)], catalogs, tmp_path / "b", TODAY)
    assert index["central"]["company"] == COMPANY["ruc"]
    (entry,) = entries_of(tmp_path / "b", "hospitals", "vicente-corral-moscoso")
    assert (entry["central"]["on"], entry["central"]["company"]) == ("2026-06-10", True)
    company = next(h for h in index["hospitals"] if h["id"] == COMPANY["ruc"])
    assert company["name"].endswith("Logística en Salud AIL E.P.") and company["habit"] == "holds"


def test_the_ministry_does_not_buy_for_other_networks(tmp_path, catalogs, process, write_lines):
    iess = {"buyer": "HOSPITAL DE ESPECIALIDADES JOSE CARRASCO ARTEAGA"}
    lines = orders(process, HABIT, **iess)
    lines += [process(ocid="ocds-5wno2w-CE-M-9", awarded="2026-06-10", released="2026-06-10", **MINISTRY)]
    index = bulletin.build([write_lines(*lines)], catalogs, tmp_path / "b", TODAY)
    place = next(h for h in index["hospitals"] if h["id"] == "jose-carrasco-arteaga")
    assert (place["habit"], place["covered"]) == ("quiet", 0)


def test_contracts_that_do_not_say_what_they_bought_are_counted(tmp_path, catalogs, process, write_lines):
    group = {"cpc": "352600011", "description": "MEDICAMENTOS PARA USOS TERAPEUTICOS O PROFILACTICOS"}
    lines = orders(process, HABIT) + orders(process, ["2025-05-02", "2026-05-02", "2026-06-10"], **group)
    lines += orders(process, ["2026-06-11"], buyer="HOSPITAL DE MUESTRA CAPULI")
    index = bulletin.build([write_lines(*lines)], catalogs, tmp_path / "b", TODAY)
    place = next(h for h in index["hospitals"] if h["id"] == "vicente-corral-moscoso")
    assert (place["unnamed"], place["unnamed_on"], place["last_on"]) == (2, "2026-06-10", "2026-06-10")
    assert index["reading"]["unnamed"] == 3
    unplaced = json.loads((tmp_path / "b" / "unplaced.json").read_text(encoding="utf-8"))
    assert unplaced == {"unnamed": [[group["description"], 3]]}


def test_a_purchase_without_the_strength_counts(tmp_path, catalogs, process, write_lines):
    """Compró "Paracetamol" a secas: no se sabe cuál, pero ya no se puede decir que no compró."""
    tablets = {"description": "Paracetamol, Sólido oral, 500 mg", "cpc": None}
    vague = {"description": "PARACETAMOL", "cpc": None}
    lines = orders(process, HABIT, **tablets) + orders(process, ["2026-06-10"], **vague)
    lines += orders(process, ["2026-06-11"], buyer="HOSPITAL DE MUESTRA CAPULI")
    index = bulletin.build([write_lines(*lines)], catalogs, tmp_path / "b", TODAY)
    assert index["reading"]["which_strength"] == 1
    entries = {e["id"]: e for e in entries_of(tmp_path / "b", "hospitals", "vicente-corral-moscoso")}
    assert not entries["paracetamol-solido-oral-500-mg"]["late"]
    assert entries["paracetamol"]["unclear"] and entries["paracetamol"]["last_on"] == "2026-06-10"
    assert {"id": "paracetamol", "name": "Paracetamol"} in index["generics"]
    for medicine in ("paracetamol-solido-oral-500-mg", "paracetamol-liquido-parenteral-10-mg-ml"):
        assert "CE-2026-06-10" in {e["process"] for e in entries_of(tmp_path / "b", "medicines", medicine)}


def test_the_cabinet_has_one_place_per_province(built):
    _, index = built
    assert len(index["provinces"]) == 24
    for shape, columns, rows in (("wide", 6, 4), ("tall", 4, 6)):
        spots = {tuple(p[shape]) for p in index["provinces"]}
        assert spots == {(c, r) for c in range(1, columns + 1) for r in range(1, rows + 1)}


def test_every_figure_has_a_source(built):
    _, index = built
    provinces = {p["id"] for p in index["provinces"]}
    sources = {s["id"] for s in index["sources"]}
    assert all(p["source"] in sources and len(p["month"]) == 7 for p in index["provinces"])
    for h in index["hospitals"]:
        assert h["province"] in provinces, h["id"]
        assert not h["readings"] or h["source"] in sources, h["id"]


def test_without_the_model_there_is_no_risk(tmp_path, catalogs, medicines):
    path = ejemplo.write(ejemplo.generate(medicines, signal=False), tmp_path / "azar.jsonl.gz")
    index = bulletin.build([path], catalogs, tmp_path / "b", TODAY)
    assert not index["model"]["published"]
    for file in (tmp_path / "b" / "hospitals").glob("*.json"):
        assert all(e["risk"] is None for e in json.loads(file.read_text(encoding="utf-8")))


def test_empty_files(tmp_path, catalogs, write_lines):
    with pytest.raises(SystemExit, match="ninguna compra"):
        bulletin.build([write_lines("{}")], catalogs, tmp_path / "b", TODAY)


def test_orders(tmp_path, catalogs, sample_file, capsys):
    base = ["--catalogs", str(catalogs), "--target", str(tmp_path / "b"), "--today", "2026-12-24"]
    folder = ["--folder", str(tmp_path / "d")]
    with pytest.raises(SystemExit):
        cli.main(["build", *base, *folder])
    assert "no hay archivos" in capsys.readouterr().err
    cli.main(["base", *base])
    assert "sin compras" in capsys.readouterr().out
    (tmp_path / "d").mkdir()
    (tmp_path / "d" / "2026.jsonl.gz").write_bytes(sample_file.read_bytes())
    cli.main(["build", *base, *folder])
    assert "Se publica la estimación." in capsys.readouterr().out
