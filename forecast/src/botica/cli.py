"""Órdenes de botica-forecast."""

import argparse
import json
import sys
import time
from collections import Counter
from datetime import date
from pathlib import Path

from . import bulletin, catalog, download, update


def _years(text: str) -> list[int]:
    first, _, last = text.partition("..")
    return list(range(int(first), int(last or first) + 1))


def summary(index: dict) -> str:
    read, m = index["reading"], index["model"]
    places = [h for h in index["hospitals"] if h["tracked"]]
    lines = [
        f"Revisado el {index['checked_on']}. Compras hasta el {index['purchases_to']}.",
        f"{read['kept']} renglones de medicinas de {len(places)} entidades, de {read['items']} revisados.",
        f"Sin concentración: {read.get('which_strength', 0)}. "
        f"Contratos que no dicen la medicina: {read.get('unnamed', 0)}. "
        f"Fuera de la lista: {read.get('not_in_the_list', 0)}. "
        f"Insumos: {read.get('supplies', 0)}. "
        f"Fecha imposible: {read.get('bad_date', 0)}.",
        "Meses sin órdenes de catálogo en la fuente: " + (", ".join(index["gaps"]) or "ninguno") + ".",
        f"Entidades con lista de lo que no se ha vuelto a comprar: {sum(h['late'] > 0 for h in places)}. "
        + "Costumbre: "
        + ", ".join(f"{k} {n}" for k, n in sorted(Counter(h["habit"] for h in places).items()))
        + ".",
        f"Prueba con {m['cases']} casos de {m['hospitals']} entidades ({m['test_from']} a {m['test_to']}).",
        f"De cada 100 casos, {m['base_rate'] * 100:.0f} seguían sin compra a los tres meses.",
        f"Error de Brier: cálculo {m['brier_model']}, regla simple {m['brier_rule']}.",
        f"Ventaja: {m['skill']:.1%} (entre {m['skill_low']:.1%} y {m['skill_high']:.1%}).",
        f"Error de calibración: {m['calibration_error']:.1%}.",
        "Se publica la estimación." if m["published"] else "No se publica: " + " ".join(m["reasons"]),
    ]
    return "\n".join(lines)


def unplaced(folder: Path, top: int = 12) -> str:
    """Lo más repetido entre lo que no se pudo ubicar desde el año pasado."""
    path = folder / "unplaced.json"
    if not path.exists():
        return ""
    lines = ["", "Lo que no se pudo ubicar, de más a menos repetido:"]
    for why, texts in json.loads(path.read_text(encoding="utf-8")).items():
        lines += [f"[{why}]"] + [f"{n:>7}  {text}" for text, n in texts[:top]]
    return "\n".join(lines)


def _update(a: argparse.Namespace) -> None:
    today = a.today or date.today()
    try:
        index = update.update(a.catalogs, a.target, a.folder, today, a.since)
    finally:
        update.clean(a.folder, a.since, today.year)
    print(summary(index), unplaced(a.target), sep="\n", flush=True)


def _keep_updating(a: argparse.Namespace) -> None:
    while True:
        wait = a.every_days
        try:
            _update(a)
        except (SystemExit, OSError) as error:
            print(f"Se queda el boletín anterior: {error}", file=sys.stderr, flush=True)
            wait = 1
        time.sleep(wait * 86_400)


def main(argv: list[str] | None = None) -> None:
    parser = argparse.ArgumentParser(prog="botica-forecast", description=__doc__)
    orders = parser.add_subparsers(dest="order", required=True)

    p = orders.add_parser("catalog", help="arma medicines.csv desde la lista de productos del SERCOP")
    p.add_argument("source", type=Path)
    p.add_argument("--target", type=Path, default=Path("catalogs/medicines.csv"))

    p = orders.add_parser("download", help="descarga las compras de uno o varios años")
    p.add_argument("--years", type=_years, required=True, help="2025 o 2018..2026")
    p.add_argument("--folder", type=Path, default=Path("data"))

    for name, text in (
        ("base", "arma el boletín sin compras, el que viene en el repositorio"),
        ("build", "arma el boletín con los archivos ya descargados"),
        ("update", "descarga lo nuevo y actualiza el boletín solo si salió bien"),
    ):
        p = orders.add_parser(name, help=text)
        p.add_argument("--catalogs", type=Path, default=Path("catalogs"))
        p.add_argument("--target", type=Path, default=Path("web/public/bulletin"))
        p.add_argument("--today", type=date.fromisoformat, default=None)
        if name != "base":
            p.add_argument("--folder", type=Path, default=Path("data"))
        if name == "update":
            p.add_argument("--since", type=int, default=update.FIRST_YEAR, help="primer año")
            p.add_argument("--every-days", type=int, help="se queda encendido y repite cada tantos días")

    a = parser.parse_args(argv)
    if a.order == "catalog":
        medicines = catalog.build(a.source)
        catalog.write(medicines, a.target)
        print(f"{len(medicines)} medicinas en {a.target}")
    elif a.order == "download":
        for year in a.years:
            path = download.fetch(year, a.folder)
            if path is None:
                print(f"{year}: la fuente todavía no lo tiene")
                continue
            print(f"{path.name}  {path.stat().st_size:>12,} bytes  sha256 {download.fingerprint(path)}")
    elif a.order == "base":
        index = bulletin.base(a.catalogs, a.target, a.today or date.today())
        print(f"{len(index['hospitals'])} hospitales y {len(index['medicines'])} medicinas, sin compras.")
    elif a.order == "build":
        files = sorted(a.folder.glob("*.jsonl.gz"))
        if not files:
            parser.error(f"no hay archivos .jsonl.gz en {a.folder}")
        print(summary(bulletin.build(files, a.catalogs, a.target, a.today or date.today())))
    elif a.every_days:
        _keep_updating(a)
    else:
        _update(a)


if __name__ == "__main__":
    main()
