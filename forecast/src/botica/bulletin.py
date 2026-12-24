"""Arma el boletín: los archivos JSON que leen la página y el servidor."""

import csv
import json
import shutil
from collections import defaultdict
from datetime import date, timedelta
from pathlib import Path

import numpy as np

from . import model
from .names import HospitalMatcher, MedicineMatcher, read_hospitals, read_medicines, title
from .ocds import Reading, read
from .series import DUE_RATIO, FEATURES, HORIZON, Panel, Series, quarter_cuts, stack

VERSION = 1


def _rows(path: Path) -> list[dict]:
    with path.open(encoding="utf-8") as f:
        return list(csv.DictReader(f))


def _dump(path: Path, data: object) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")


def _entry(panel: Panel, i: int, risk: np.ndarray | None) -> dict:
    every = round(float(panel.column("every")[i]))
    last_on = panel.last_on[i].astype(object)
    ratio = float(panel.column("ratio")[i])
    entry = {
        "last_on": last_on.isoformat(),
        "every_days": every,
        "due_on": (last_on + timedelta(days=every)).isoformat(),
        "purchases": int(panel.column("purchases")[i]),
        "late": ratio >= 1,
        "risk": None,
    }
    if risk is not None and ratio >= DUE_RATIO:
        entry["risk"] = int(round(float(risk[i]) * 20) * 5)
    return entry


def build(files: list[Path], catalogs: Path, target: Path, kind: str, today: date) -> dict:
    """Lee las compras, prueba el modelo y escribe el boletín en `target`. Devuelve el índice."""
    medicines = read_medicines(catalogs / "medicines.csv")
    hospitals = read_hospitals(catalogs / "hospitals.csv")
    reading: Reading = read(files, MedicineMatcher(medicines), HospitalMatcher(hospitals))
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

    by_hospital: dict[str, list] = defaultdict(list)
    by_medicine: dict[str, list] = defaultdict(list)
    for i in range(len(now)):
        entry = _entry(now, i, risk)
        by_hospital[now.hospitals[i]].append({"id": now.medicines[i], **entry})
        by_medicine[now.medicines[i]].append({"id": now.hospitals[i], **entry})

    known = {h.id for h in hospitals}
    places = [
        {
            "id": h.id,
            "name": h.name,
            "city": h.city,
            "province": h.province,
            "network": h.network,
            "sample": False,
            "source": h.reading_source,
            "readings": [{"month": m, "percent": p} for m, p in h.readings],
            "late": sum(e["late"] for e in by_hospital[h.id]),
            "tracked": len(by_hospital[h.id]),
        }
        for h in hospitals
    ]
    for key, (name, province) in sorted(reading.new_hospitals.items()):
        if key in by_hospital and key not in known:
            places.append(
                {
                    "id": key,
                    "name": title(name) if name.isupper() else name,
                    "city": "",
                    "province": province,
                    "network": "",
                    "sample": kind == "sample",
                    "source": "",
                    "readings": [],
                    "late": sum(e["late"] for e in by_hospital[key]),
                    "tracked": len(by_hospital[key]),
                }
            )

    index = {
        "version": VERSION,
        "kind": kind,
        "generated_on": today.isoformat(),
        "purchases_to": series.last_day.isoformat(),
        "horizon_days": HORIZON,
        "provinces": [
            {
                "id": r["id"],
                "name": r["name"],
                "wide": [int(r["wide_column"]), int(r["wide_row"])],
                "tall": [int(r["tall_column"]), int(r["tall_row"])],
                "essential": float(r["essential"]),
                "vital": float(r["vital"]),
            }
            for r in _rows(catalogs / "provinces.csv")
        ],
        "hospitals": places,
        "medicines": [
            {
                "id": m.id,
                "name": m.name,
                "form": m.form,
                "strength": m.strength,
                "tracked": len(by_medicine[m.id]),
            }
            for m in medicines
        ],
        "sources": _rows(catalogs / "sources.csv"),
        "model": report.as_dict(),
        "reading": dict(sorted(reading.counts.items())),
    }

    for folder in ("hospitals", "medicines"):
        shutil.rmtree(target / folder, ignore_errors=True)
    _dump(target / "index.json", index)

    def order(e: dict) -> tuple:
        return (-(e["risk"] or 0), e["due_on"], e["id"])

    for key, entries in by_hospital.items():
        if entries:
            _dump(target / "hospitals" / f"{key}.json", sorted(entries, key=order))
    for key, entries in by_medicine.items():
        if entries:
            _dump(target / "medicines" / f"{key}.json", sorted(entries, key=order))
    return index


__all__ = ["FEATURES", "build"]
