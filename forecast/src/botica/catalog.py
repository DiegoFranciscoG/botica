"""Construye catalogs/medicines.csv desde la lista oficial de productos CPC del SERCOP.

El archivo de origen ("Umbral VAE", unos 6 MB, en latin-1) no se versiona. Se descarga del portal
del SERCOP y se convierte con:

    botica-forecast catalog umbral_vae.csv
"""

import csv
from pathlib import Path

from .names import Medicine, parse_official, slug

MEDICINE_PREFIX = "35260"


def build(source: Path) -> list[Medicine]:
    grouped: dict[str, dict] = {}
    with source.open(encoding="latin-1", newline="") as f:
        for row in csv.reader(f, delimiter=";"):
            if len(row) < 2 or not row[0].startswith(MEDICINE_PREFIX):
                continue
            parsed = parse_official(row[1])
            if parsed is None:
                continue
            name, form, strength = parsed
            key = slug(f"{name} {form} {strength}")[:110].strip("-")
            entry = grouped.setdefault(key, {"parsed": parsed, "cpcs": set()})
            entry["cpcs"].add(row[0].strip())
    return [
        Medicine(key, *entry["parsed"], tuple(sorted(entry["cpcs"])))
        for key, entry in sorted(grouped.items())
    ]


def write(medicines: list[Medicine], target: Path) -> None:
    with target.open("w", encoding="utf-8", newline="") as f:
        out = csv.writer(f, lineterminator="\n")
        out.writerow(["id", "name", "form", "strength", "cpcs"])
        for m in medicines:
            out.writerow([m.id, m.name, m.form, m.strength, "|".join(m.cpcs)])
