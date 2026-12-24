import json
import shutil
from datetime import date

import pytest

import ejemplo
from botica import bulletin, cli, update

FIRST, LATER = date(2026, 12, 21), date(2026, 12, 28)


class Registry:
    """Hace de fuente: entrega los archivos que tenga y anota qué años le pidieron."""

    def __init__(self, files):
        self.files, self.asked = files, []

    def __call__(self, year, folder):
        self.asked.append(year)
        if year not in self.files:
            return None
        folder.mkdir(parents=True, exist_ok=True)
        return shutil.copy(self.files[year], folder / f"{year}.jsonl.gz")


@pytest.fixture
def target(tmp_path, catalogs):
    bulletin.base(catalogs, tmp_path / "boletin", FIRST)
    return tmp_path / "boletin"


def index_of(target):
    return json.loads((target / "index.json").read_text(encoding="utf-8"))


def test_first_time_and_then_nothing_new(tmp_path, catalogs, target, sample_file):
    registry = Registry({2026: sample_file})
    first = update.update(catalogs, target, tmp_path / "d", FIRST, 2024, registry)
    assert registry.asked == [2026, 2025, 2024]
    assert first["kind"] == "real" and first == index_of(target)
    assert sum(1 for _ in (target / "hospitals").iterdir()) >= update.MIN_PLACES

    registry.asked.clear()
    second = update.update(catalogs, target, tmp_path / "d", LATER, 2024, registry)
    assert registry.asked == [2026], "si el año en curso no cambió no hace falta bajar los demás"
    assert second["checked_on"] == "2026-12-28" and second["generated_on"] == "2026-12-21"
    assert index_of(target) == second


def test_new_official_figures_rebuild_it(tmp_path, catalogs, target, sample_file):
    ours = shutil.copytree(catalogs, tmp_path / "catalogs")
    registry = Registry({2026: sample_file})
    update.update(ours, target, tmp_path / "d", FIRST, 2026, registry)
    provinces = ours / "provinces.csv"
    provinces.write_text(
        provinces.read_text(encoding="utf-8").replace("2026-06", "2026-09"), encoding="utf-8"
    )
    index = update.update(ours, target, tmp_path / "d", LATER, 2026, registry)
    assert index["generated_on"] == "2026-12-28"
    assert {p["month"] for p in index["provinces"]} == {"2026-09"}


def test_in_january_there_is_no_file_for_the_new_year(tmp_path, catalogs, target, sample_file):
    registry = Registry({2026: sample_file})
    index = update.update(catalogs, target, tmp_path / "d", date(2027, 1, 4), 2025, registry)
    assert registry.asked == [2027, 2026, 2025] and list(index["files"]) == ["2026", "catalogs"]


def test_a_bad_reading_does_not_replace_a_good_one(tmp_path, catalogs, target, sample_file, process):
    update.update(catalogs, target, tmp_path / "d", FIRST, 2026, Registry({2026: sample_file}))
    before = {p: p.read_bytes() for p in target.rglob("*.json")}
    few = Registry({2026: ejemplo.write([process()], tmp_path / "pocas.jsonl.gz")})
    with pytest.raises(update.Rejected, match="Muy pocas compras"):
        update.update(catalogs, target, tmp_path / "d", LATER, 2026, few)
    assert {p: p.read_bytes() for p in target.rglob("*.json")} == before
    assert [p.name for p in (tmp_path / "d").iterdir()] == ["2026.jsonl.gz"]


def test_what_makes_a_reading_suspicious():
    def reading(kept, to="2026-11-08"):
        return {
            "kind": "real",
            "reading": {"kept": kept},
            "purchases_to": to,
            "hospitals": [{"tracked": 1}] * update.MIN_PLACES,
        }

    update.inspect(reading(9000), reading(10000))
    with pytest.raises(update.Rejected, match="ahora 4000"):
        update.inspect(reading(4000), reading(10000))
    with pytest.raises(update.Rejected, match="antes que la vez pasada"):
        update.inspect(reading(9000, "2026-10-01"), reading(9000))


def test_without_a_source(tmp_path, catalogs, target):
    with pytest.raises(SystemExit, match="ningún archivo"):
        update.update(catalogs, target, tmp_path / "d", FIRST, 2026, Registry({}))


def test_the_order_cleans_up_and_keeps_going(tmp_path, catalogs, target, sample_file, monkeypatch, capsys):
    base = ["update", "--catalogs", str(catalogs), "--target", str(target), "--since", "2026"]
    base += ["--folder", str(tmp_path / "d"), "--today", "2026-12-21"]
    registry = Registry({2026: sample_file})
    monkeypatch.setattr(update.update, "__defaults__", (2018, registry))
    cli.main(base)
    assert "Revisado el 2026-12-21" in capsys.readouterr().out
    assert not list((tmp_path / "d").iterdir())

    class EnoughError(Exception):
        pass

    waits = []

    def sleep(seconds):
        waits.append(seconds)
        registry.files = {}
        if len(waits) == 2:
            raise EnoughError

    monkeypatch.setattr(cli.time, "sleep", sleep)
    with pytest.raises(EnoughError):
        cli.main([*base, "--every-days", "7"])
    assert waits == [7 * 86_400, 86_400], "si falla, vuelve a intentar al día siguiente"
    assert "Se queda el boletín anterior" in capsys.readouterr().err
