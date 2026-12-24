"""Arma el boletín: los archivos JSON que leen la página y el servidor.

Hay dos: el `base`, que viene en el repositorio y solo lleva los catálogos y las cifras oficiales, y
el `real`, que suma las compras públicas. Ninguno lleva datos de ejemplo.
"""

import csv
import json
import shutil
from collections import Counter, defaultdict
from datetime import date, timedelta
from pathlib import Path

import numpy as np

from . import model
from .names import (
    Hospital,
    HospitalMatcher,
    Medicine,
    MedicineMatcher,
    read_hospitals,
    read_medicines,
    read_other_names,
    slug,
    title,
)
from .ocds import Purchase, Reading, read
from .series import DUE_RATIO, FEATURES, HORIZON, LOOKBACK_DAYS, Panel, Series, quarter_cuts, stack

VERSION = 3
# Con menos compras no se puede saber cada cuánto repite.
MIN_PURCHASES = 3
# Sin ningún contrato de medicinas en estos días, su costumbre de antes ya no dice qué le toca.
QUIET_DAYS = 180
# Con al menos estas medicinas de compra repetida, si más de la mitad se atrasó, lo que cambió es la
# forma de comprar. Nombrar una por una sería culpar al hospital de algo que los contratos no prueban.
MANY = 10
# Cuántas compras recientes lleva la portada, una por entidad.
RECENT = 6


def _rows(path: Path) -> list[dict]:
    with path.open(encoding="utf-8") as f:
        return list(csv.DictReader(f))


def _dump(path: Path, data: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")


def _latest(purchases: list[Purchase]) -> dict[tuple[str, str], Purchase]:
    """La última compra de cada pareja; el mismo día, la más grande."""
    last: dict[tuple[str, str], Purchase] = {}
    for p in purchases:
        kept = last.get((p.hospital, p.medicine))
        if kept is None or (p.bought_on, p.units) > (kept.bought_on, kept.units):
            last[p.hospital, p.medicine] = p
    return last


def _recent(last: dict[tuple[str, str], Purchase]) -> list[dict]:
    seen: dict[str, dict] = {}
    for p in sorted(last.values(), key=lambda p: (p.bought_on, p.units), reverse=True):
        if p.hospital not in seen:
            seen[p.hospital] = {
                "hospital": p.hospital,
                "medicine": p.medicine,
                "bought_on": p.bought_on.isoformat(),
                "units": p.counted,
                "process": p.process,
            }
        if len(seen) == RECENT:
            break
    return list(seen.values())


def _bare(last: Purchase, purchases: int, unclear: bool = False) -> dict:
    """Lo que consta en el contrato, sin deducir nada."""
    return {
        "last_on": last.bought_on.isoformat(),
        "units": last.counted,
        "process": last.process,
        "purchases": purchases,
        "every_days": None,
        "due_on": None,
        "late": False,
        "risk": None,
        "unclear": unclear,
    }


def _entry(panel: Panel, i: int, risk: np.ndarray | None, last: Purchase) -> dict:
    purchases = int(panel.column("purchases")[i])
    ratio = float(panel.column("ratio")[i])
    entry = _bare(last, purchases)
    if purchases >= MIN_PURCHASES:
        every = round(float(panel.column("every")[i]))
        started = panel.last_on[i].astype(object)
        entry |= {
            "every_days": every,
            "due_on": (started + timedelta(days=every)).isoformat(),
            "late": ratio >= 1,
        }
        if risk is not None and ratio >= DUE_RATIO:
            entry["risk"] = int(round(float(risk[i]) * 20) * 5)
    return entry


def _habit(entries: list[dict], last_seen: date, last_day: date) -> dict:
    """Si lo que compraba antes todavía sirve para decir qué le toca comprar ahora."""
    usual = sum(e["every_days"] is not None for e in entries)
    late = sum(e["late"] for e in entries)
    if (last_day - last_seen).days > QUIET_DAYS:
        habit = "quiet"
    elif usual >= MANY and late > usual / 2:
        habit = "changed"
    else:
        habit = "holds"
    return {"last_on": last_seen.isoformat(), "habit": habit, "usual": usual, "overdue": late}


def _forget(entry: dict) -> None:
    """Quita lo deducido y deja lo que consta."""
    entry |= {"due_on": None, "late": False, "risk": None}


def _place(h: Hospital, entries: list[dict], habit: dict | None) -> dict:
    return {
        "id": h.id,
        "name": h.name,
        "city": h.city,
        "province": h.province,
        "network": h.network,
        "source": h.reading_source,
        "readings": [{"month": m, "percent": p} for m, p in h.readings],
        "late": sum(e["late"] for e in entries),
        "tracked": len(entries),
        **(habit or {"last_on": None, "habit": "holds", "usual": 0, "overdue": 0}),
    }


def _index(
    catalogs: Path,
    hospitals: list[Hospital],
    medicines: list[Medicine],
    by_hospital: dict[str, list],
    by_medicine: dict[str, list],
    today: date,
    habits: dict[str, dict] | None = None,
) -> dict:
    generics = {slug(m.name): m.name for m in medicines}
    return {
        "version": VERSION,
        "kind": "base",
        "generated_on": today.isoformat(),
        "checked_on": today.isoformat(),
        "purchases_to": None,
        "horizon_days": HORIZON,
        "provinces": [
            {
                "id": r["id"],
                "name": r["name"],
                "wide": [int(r["wide_column"]), int(r["wide_row"])],
                "tall": [int(r["tall_column"]), int(r["tall_row"])],
                "essential": float(r["essential"]),
                "vital": float(r["vital"]),
                "month": r["month"],
                "source": r["source"],
            }
            for r in _rows(catalogs / "provinces.csv")
        ],
        "hospitals": [_place(h, by_hospital[h.id], (habits or {}).get(h.id)) for h in hospitals],
        "medicines": [
            {
                "id": m.id,
                "name": m.name,
                "form": m.form,
                "strength": m.strength,
                "generic": slug(m.name),
                "tracked": len(by_medicine[m.id]),
            }
            for m in medicines
        ],
        "generics": [{"id": key, "name": name} for key, name in generics.items()],
        "recent": [],
        "sources": _rows(catalogs / "sources.csv"),
        "model": None,
        "reading": {},
        "files": {},
    }


def save_index(target: Path, index: dict) -> None:
    """Se escribe aparte y se cambia de un golpe: nadie llega a leer un índice a medias."""
    _dump(target / "index.nuevo", index)
    (target / "index.nuevo").replace(target / "index.json")


def _write(target: Path, index: dict, by_hospital: dict[str, list], by_medicine: dict[str, list]) -> dict:
    for folder in ("hospitals", "medicines"):
        shutil.rmtree(target / folder, ignore_errors=True)

    def order(e: dict) -> tuple:
        return (-(e["risk"] or 0), not e["late"], e["due_on"] or "9", e["id"])

    for folder, groups in (("hospitals", by_hospital), ("medicines", by_medicine)):
        for key, entries in groups.items():
            if entries:
                _dump(target / folder / f"{key}.json", sorted(entries, key=order))
    # El índice va al final: quien lo lee encuentra ya listos los archivos que nombra.
    save_index(target, index)
    return index


def base(catalogs: Path, target: Path, today: date) -> dict:
    """El boletín sin compras: lo que se sabe antes de la primera lectura de contratos."""
    medicines = read_medicines(catalogs / "medicines.csv")
    hospitals = read_hospitals(catalogs / "hospitals.csv")
    none: dict[str, list] = defaultdict(list)
    return _write(target, _index(catalogs, hospitals, medicines, none, none, today), {}, {})


def build(files: list[Path], catalogs: Path, target: Path, today: date) -> dict:
    """Lee las compras, prueba el modelo y escribe el boletín en `target`. Devuelve el índice."""
    medicines = read_medicines(catalogs / "medicines.csv")
    hospitals = read_hospitals(catalogs / "hospitals.csv")
    others = read_other_names(catalogs / "other_names.csv")
    reading: Reading = read(files, MedicineMatcher(medicines, others), HospitalMatcher(hospitals))
    if not reading.purchases:
        raise SystemExit("No se encontró ninguna compra de medicinas en los archivos.")
    series = Series(reading.purchases)

    cuts = quarter_cuts(series.first_day, series.last_day)
    history = stack([series.at(c) for c in cuts]) if cuts else None
    report = (
        model.backtest(history)
        if history is not None
        else model.Report(reasons=["No hay historia suficiente."])
    )
    now = series.at(series.last_day)
    risk = None
    if report.published:
        risk = model.Forecaster().fit(history.take(history.due)).predict(now)

    last, unclear = _latest(reading.purchases), _latest(reading.unclear)
    generic_of = {m.id: slug(m.name) for m in medicines}
    presentations: dict[str, list[str]] = defaultdict(list)
    for medicine, generic in generic_of.items():
        presentations[generic].append(medicine)
    by_hospital: dict[str, list] = defaultdict(list)
    by_medicine: dict[str, list] = defaultdict(list)
    for i in range(len(now)):
        pair = (now.hospitals[i], now.medicines[i])
        entry = _entry(now, i, risk, last[pair])
        # Compró después la misma medicina sin decir cuál: ya no se puede decir que le toca.
        newer = unclear.get((pair[0], generic_of[pair[1]]))
        if newer and newer.bought_on > last[pair].bought_on:
            _forget(entry)
        by_hospital[pair[0]].append({"id": pair[1], **entry})

    since = series.last_day - timedelta(days=LOOKBACK_DAYS)
    times = Counter((p.hospital, p.medicine) for p in reading.unclear)
    for (hospital, generic), p in unclear.items():
        if p.bought_on >= since:
            entry = _bare(p, times[hospital, generic], unclear=True)
            by_hospital[hospital].append({"id": generic, **entry})

    habits = {h: _habit(e, reading.last_seen[h], series.last_day) for h, e in by_hospital.items()}
    for hospital, entries in by_hospital.items():
        for entry in entries:
            if habits[hospital]["habit"] != "holds":
                _forget(entry)
            for medicine in presentations[entry["id"]] if entry["unclear"] else [entry["id"]]:
                by_medicine[medicine].append({**entry, "id": hospital})

    known = {h.id for h in hospitals}
    found = [
        Hospital(key, title(name) if name.isupper() else name, "", province, "", (), "", ())
        for key, (name, province) in sorted(reading.new_hospitals.items())
        if key in by_hospital and key not in known
    ]
    index = _index(catalogs, hospitals + found, medicines, by_hospital, by_medicine, today, habits)
    index |= {
        "kind": "real",
        "purchases_to": series.last_day.isoformat(),
        "recent": _recent(last),
        "model": report.as_dict(),
        "reading": dict(sorted(reading.counts.items())),
    }
    return _write(target, index, by_hospital, by_medicine)


__all__ = ["FEATURES", "base", "build", "save_index"]
