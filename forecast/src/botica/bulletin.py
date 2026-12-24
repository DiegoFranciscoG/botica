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
    MINISTRY,
    Hospital,
    HospitalMatcher,
    Medicine,
    MedicineMatcher,
    is_supply_company,
    network_of,
    read_hospitals,
    read_medicines,
    read_other_names,
    slug,
    title,
)
from .ocds import Purchase, Reading, read
from .series import DUE_RATIO, FEATURES, HORIZON, LOOKBACK_DAYS, Panel, Series, quarter_cuts, stack

VERSION = 5
# Con menos compras no se puede saber cada cuánto repite.
MIN_PURCHASES = 3
# Sin ningún contrato de medicinas en estos días, su costumbre de antes ya no dice qué le toca.
QUIET_DAYS = 180
# Con al menos estas medicinas de compra repetida, si más de la mitad se atrasó, lo que cambió es la
# forma de comprar. Nombrar una por una sería culpar al hospital de algo que los contratos no prueban.
MANY = 10
# Cuántas compras recientes lleva la portada, una por entidad.
RECENT = 6
# Renglones de cada motivo que se guardan para seguir mejorando la lectura.
UNPLACED = 40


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
        "central": None,
    }


def gap_end(gaps: list[str], last_day: date) -> date | None:
    """Último día del último mes que le falta a la fuente, o nada si no le falta ninguno."""
    if not gaps:
        return None
    year, month = map(int, max(gaps).split("-"))
    return min(date(year + month // 12, month % 12 + 1, 1) - timedelta(days=1), last_day)


def _entry(
    panel: Panel, i: int, risk: np.ndarray | None, last: Purchase, last_day: date, blind: date | None
) -> dict:
    """`blind` es hasta cuándo pudo haber una compra que la fuente no trae: el plazo corre desde ahí."""
    purchases = int(panel.column("purchases")[i])
    ratio = float(panel.column("ratio")[i])
    entry = _bare(last, purchases)
    if purchases >= MIN_PURCHASES:
        every = round(float(panel.column("every")[i]))
        started = panel.last_on[i].astype(object)
        due = max(started, blind or started) + timedelta(days=every)
        entry |= {"every_days": every, "due_on": due.isoformat(), "late": due <= last_day}
        if risk is not None and ratio >= DUE_RATIO and (blind is None or started > blind):
            entry["risk"] = int(round(float(risk[i]) * 20) * 5)
    return entry


def _habit(entries: list[dict], last_seen: date, last_day: date, blind: date | None, supplied: bool) -> dict:
    """Si lo que compraba antes todavía sirve para decir qué le toca comprar ahora.

    `supplied` dice que otra entidad compra para su red y que sus compras ya se cruzaron: entonces no
    tener contratos propios no impide saber qué no ha comprado nadie.
    """
    usual = sum(e["every_days"] is not None for e in entries)
    late = sum(e["late"] for e in entries)
    quiet = (last_day - max(last_seen, blind or last_seen)).days > QUIET_DAYS
    if usual >= MANY and late > usual / 2:
        habit = "changed"
    elif quiet:
        habit = "central" if supplied else "quiet"
    else:
        habit = "holds"
    return {
        "last_on": last_seen.isoformat(),
        "habit": habit,
        "usual": usual,
        "overdue": late,
        "covered": sum(e["central"] is not None for e in entries),
    }


def _supply(
    entries: list[dict], bought: dict[str, Purchase], generic_of: dict[str, str], company: str | None
) -> None:
    """Anota qué se compró para toda la red después de la última compra del hospital: ya no está atrasado.

    El contrato no dice a qué hospital llegó."""
    for entry in entries:
        key = entry["id"]
        options = [bought.get(key)] if entry["unclear"] else [bought.get(key), bought.get(generic_of[key])]
        newer = [p for p in options if p and p.bought_on.isoformat() > entry["last_on"]]
        if newer:
            p = max(newer, key=lambda p: p.bought_on)
            entry["central"] = {
                "on": p.bought_on.isoformat(),
                "units": p.counted,
                "process": p.process,
                "medicine": p.medicine,
                "company": p.hospital == company,
            }
            _forget(entry)


def _forget(entry: dict) -> None:
    """Quita lo deducido y deja lo que consta."""
    entry |= {"due_on": None, "late": False, "risk": None}


_NO_HABIT = {
    "last_on": None,
    "habit": "holds",
    "usual": 0,
    "overdue": 0,
    "covered": 0,
    "unnamed": 0,
    "unnamed_on": None,
}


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
        **(habit or _NO_HABIT),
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
        # Meses sin órdenes de catálogo en la fuente.
        "gaps": [],
        # Quién compra para toda la red del Ministerio.
        "central": None,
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
    reading: Reading = read(
        files,
        MedicineMatcher(medicines, others),
        HospitalMatcher(hospitals),
        recent=date(today.year - 1, 1, 1),
    )
    if not reading.purchases:
        raise SystemExit("No se encontró ninguna compra de medicinas en los archivos.")
    series = Series(reading.purchases)

    cuts = quarter_cuts(series.first_day, series.last_day, reading.gaps)
    history = stack([series.at(c) for c in cuts]) if cuts else None
    report = (
        model.backtest(history)
        if history is not None
        else model.Report(reasons=["No hay historia suficiente."])
    )
    now = series.at(series.last_day)
    blind = gap_end(reading.gaps, series.last_day)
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
        entry = _entry(now, i, risk, last[pair], series.last_day, blind)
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

    networks = {h.id: h.network for h in hospitals}
    networks |= {key: network_of(name, key) for key, (name, _) in reading.new_hospitals.items()}
    # Quién compra para toda la red del Ministerio: su matriz y la empresa pública AIL E.P.
    ministry = MINISTRY if MINISTRY in by_hospital else None
    companies = (key for key, (name, _) in reading.new_hospitals.items() if is_supply_company(name))
    company = next((key for key in companies if key in by_hospital), None)
    central: dict[str, Purchase] = {}
    for (hospital, medicine), p in [*unclear.items(), *last.items()]:
        kept = central.get(medicine)
        if hospital in (ministry, company) and (not kept or p.bought_on > kept.bought_on):
            central[medicine] = p
    year_ago = series.last_day - timedelta(days=365)
    habits = {}
    for hospital, seen_on in reading.last_seen.items():
        entries = by_hospital[hospital]
        supplied = networks.get(hospital) == "MSP" and hospital != ministry and bool(central)
        if supplied:
            _supply(entries, central, generic_of, company)
        unnamed = [day for day in reading.unnamed.get(hospital, {}).values() if day > year_ago]
        habits[hospital] = _habit(entries, seen_on, series.last_day, blind, supplied) | {
            "unnamed": len(unnamed),
            "unnamed_on": max(unnamed).isoformat() if unnamed else None,
        }
    for hospital, entries in by_hospital.items():
        for entry in entries:
            if habits[hospital]["habit"] in ("quiet", "changed"):
                _forget(entry)
            for medicine in presentations[entry["id"]] if entry["unclear"] else [entry["id"]]:
                by_medicine[medicine].append({**entry, "id": hospital})

    known = {h.id for h in hospitals}
    found = [
        Hospital(key, title(name) if name.isupper() else name, "", province, networks[key], (), "", ())
        for key, (name, province) in sorted(reading.new_hospitals.items())
        if by_hospital[key] and key not in known
    ]
    index = _index(catalogs, hospitals + found, medicines, by_hospital, by_medicine, today, habits)
    index |= {
        "kind": "real",
        "purchases_to": series.last_day.isoformat(),
        "orders": reading.orders,
        "gaps": reading.gaps,
        "central": {"network": "MSP", "hospital": ministry, "company": company} if ministry else None,
        "recent": _recent(last),
        "model": report.as_dict(),
        "reading": dict(sorted(reading.counts.items())),
    }
    index = _write(target, index, by_hospital, by_medicine)
    unplaced = {why: c.most_common(UNPLACED) for why, c in sorted(reading.unplaced.items())}
    _dump(target / "unplaced.json", unplaced)
    return index


__all__ = ["FEATURES", "base", "build", "gap_end", "save_index"]
