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
    }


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
