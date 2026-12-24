"""Órdenes de botica-forecast."""

import argparse
from datetime import date
from pathlib import Path

from . import bulletin, catalog, download, sample
from .names import read_medicines


def _years(text: str) -> list[int]:
    first, _, last = text.partition("..")
    return list(range(int(first), int(last or first) + 1))


def _summary(index: dict) -> str:
    m = index["model"]
    tracked = sum(h["tracked"] for h in index["hospitals"])
    lines = [
        f"Compras hasta {index['purchases_to']}: {tracked} parejas de hospital y medicina.",
        f"Prueba con {m['cases']} casos de {m['hospitals']} hospitales ({m['test_from']} a {m['test_to']}).",
        f"Error de Brier: modelo {m['brier_model']}, regla simple {m['brier_rule']}.",
        f"Mejora: {m['skill']:.1%} (entre {m['skill_low']:.1%} y {m['skill_high']:.1%}).",
        f"Error de calibración: {m['calibration_error']:.1%}.",
        "Se publica la estimación." if m["published"] else "No se publica: " + " ".join(m["reasons"]),
    ]
    return "\n".join(lines)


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
        ("sample", "arma el boletín con compras inventadas"),
        ("build", "arma el boletín real"),
    ):
        p = orders.add_parser(name, help=text)
        p.add_argument("--catalogs", type=Path, default=Path("catalogs"))
        p.add_argument("--target", type=Path, default=Path("web/public/bulletin"))
        p.add_argument("--today", type=date.fromisoformat, default=date.today())
        p.add_argument("--folder", type=Path, default=Path("data"))

    a = parser.parse_args(argv)
    if a.order == "catalog":
        medicines = catalog.build(a.source)
        catalog.write(medicines, a.target)
        print(f"{len(medicines)} medicinas en {a.target}")
    elif a.order == "download":
        for year in a.years:
            path = download.fetch(year, a.folder)
            print(f"{path.name}  {path.stat().st_size:>12,} bytes  sha256 {download.fingerprint(path)}")
    else:
        if a.order == "sample":
            lines = sample.generate(read_medicines(a.catalogs / "medicines.csv"))
            files = [sample.write(lines, a.folder / "muestra" / "muestra.jsonl.gz")]
        else:
            files = sorted(a.folder.glob("*.jsonl.gz"))
            if not files:
                parser.error(f"no hay archivos .jsonl.gz en {a.folder}")
        kind = "sample" if a.order == "sample" else "real"
        print(_summary(bulletin.build(files, a.catalogs, a.target, kind, a.today)))


if __name__ == "__main__":
    main()
