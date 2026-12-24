import json
from datetime import date

import pytest

from botica import bulletin, cli, sample


@pytest.fixture(scope="module")
def built(tmp_path_factory, sample_file, catalogs):
    target = tmp_path_factory.mktemp("boletin")
    index = bulletin.build([sample_file], catalogs, target, "sample", date(2026, 12, 24))
    return target, index


def test_real_hospitals_get_nothing_invented(built):
    _, index = built
    for hospital in index["hospitals"]:
        assert hospital["sample"] or hospital["tracked"] == 0
        assert hospital["sample"] == hospital["name"].startswith("Hospital de Muestra")


def test_files_and_index_agree(built):
    target, index = built
    assert json.loads((target / "index.json").read_text(encoding="utf-8")) == index
    for folder in ("hospitals", "medicines"):
        for item in index[folder]:
            path = target / folder / f"{item['id']}.json"
            assert path.exists() == (item["tracked"] > 0)
            if item["tracked"]:
                assert len(json.loads(path.read_text(encoding="utf-8"))) == item["tracked"]


def test_entries(built):
    target, index = built
    for item in index["hospitals"]:
        if not item["tracked"]:
            continue
        entries = json.loads((target / "hospitals" / f"{item['id']}.json").read_text(encoding="utf-8"))
        assert sum(e["late"] for e in entries) == item["late"]
        for e in entries:
            assert date.fromisoformat(e["due_on"]) > date.fromisoformat(e["last_on"])
            assert e["risk"] is None or (e["risk"] % 5 == 0 and 0 <= e["risk"] <= 100)


def test_the_cabinet_has_one_place_per_province(built):
    _, index = built
    assert len(index["provinces"]) == 24
    for shape, columns, rows in (("wide", 6, 4), ("tall", 4, 6)):
        spots = {tuple(p[shape]) for p in index["provinces"]}
        assert spots == {(c, r) for c in range(1, columns + 1) for r in range(1, rows + 1)}


def test_every_hospital_has_a_province_and_a_source(built):
    _, index = built
    provinces = {p["id"] for p in index["provinces"]}
    sources = {s["id"] for s in index["sources"]}
    for h in index["hospitals"]:
        assert h["province"] in provinces, h["id"]
        assert not h["readings"] or h["source"] in sources, h["id"]


def test_without_the_model_there_is_no_risk(tmp_path, catalogs, medicines):
    path = sample.write(sample.generate(medicines, signal=False), tmp_path / "azar.jsonl.gz")
    index = bulletin.build([path], catalogs, tmp_path / "b", "real", date(2026, 12, 24))
    assert not index["model"]["published"]
    for file in (tmp_path / "b" / "hospitals").glob("*.json"):
        assert all(e["risk"] is None for e in json.loads(file.read_text(encoding="utf-8")))


def test_empty_files(tmp_path, catalogs, write_lines):
    with pytest.raises(SystemExit, match="ninguna compra"):
        bulletin.build([write_lines("{}")], catalogs, tmp_path / "b", "real", date(2026, 12, 24))


def test_orders(tmp_path, catalogs, capsys):
    base = [
        "--catalogs",
        str(catalogs),
        "--target",
        str(tmp_path / "b"),
        "--folder",
        str(tmp_path / "d"),
    ]
    with pytest.raises(SystemExit):
        cli.main(["build", *base])
    assert "no hay archivos" in capsys.readouterr().err
    cli.main(["sample", *base, "--today", "2026-12-24"])
    assert "Se publica la estimación." in capsys.readouterr().out
