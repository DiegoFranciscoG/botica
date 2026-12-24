"""La actualización que corre sola: baja lo nuevo, arma el boletín y solo lo cambia si salió bien.

La fuente se renueva una vez al mes y pesa unos 800 MB. Por eso primero se baja el año en curso:
si es el mismo archivo de la vez pasada, solo se anota que se revisó.
"""

import hashlib
import json
import shutil
import tempfile
from collections.abc import Callable
from datetime import date
from pathlib import Path

from . import bulletin, download

FIRST_YEAR = 2018
MIN_KEPT = 2000
MIN_PLACES = 30


class Rejected(SystemExit):
    """El boletín nuevo no es de fiar y se queda el anterior."""


def read_index(folder: Path) -> dict | None:
    path = folder / "index.json"
    return json.loads(path.read_text(encoding="utf-8")) if path.exists() else None


def inspect(new: dict, old: dict | None) -> None:
    """Un cambio de formato en la fuente suele verse como "ya nadie compra". Mejor parar ahí."""
    kept = new["reading"].get("kept", 0)
    places = sum(h["tracked"] > 0 for h in new["hospitals"])
    if kept < MIN_KEPT or places < MIN_PLACES:
        raise Rejected(f"Muy pocas compras para publicar: {kept} renglones de {places} entidades.")
    if old and old["kind"] == "real":
        before = old["reading"].get("kept", 0)
        if kept < before / 2:
            raise Rejected(f"Antes se leían {before} renglones y ahora {kept}. Hay que revisar la fuente.")
        if new["purchases_to"] < old["purchases_to"]:
            raise Rejected(f"Las compras llegan hasta {new['purchases_to']}, antes que la vez pasada.")


def catalogs_mark(catalogs: Path) -> str:
    """Si cambian las cifras oficiales o la lista de medicinas, el boletín se rehace igual."""
    marks = [download.fingerprint(path) for path in sorted(catalogs.glob("*.csv"))]
    return hashlib.sha256("".join(marks).encode()).hexdigest()


def _same_as(old: dict | None, year: int, mark: str, catalogs: str) -> bool:
    return (
        old is not None
        and old["version"] == bulletin.VERSION
        and old["kind"] == "real"
        and old["files"].get(str(year)) == mark
        and old["files"].get("catalogs") == catalogs
    )


def update(
    catalogs: Path,
    target: Path,
    folder: Path,
    today: date,
    first_year: int = FIRST_YEAR,
    fetch: Callable[[int, Path], Path | None] = download.fetch,
) -> dict:
    old = read_index(target)
    years = range(today.year, first_year - 1, -1)
    ours = catalogs_mark(catalogs)
    files: dict[str, Path] = {}
    marks: dict[str, str] = {}
    for year in years:
        # En enero el archivo del año nuevo todavía no existe.
        path = fetch(year, folder)
        if path is None:
            continue
        mark = download.fingerprint(path)
        if not marks and _same_as(old, year, mark, ours):
            index = old | {"checked_on": today.isoformat()}
            bulletin.save_index(target, index)
            return index
        files[str(year)], marks[str(year)] = path, mark
    if not files:
        raise SystemExit("La fuente no entregó ningún archivo.")

    with tempfile.TemporaryDirectory(dir=folder) as work:
        fresh = Path(work) / "boletin"
        index = bulletin.build(sorted(files.values()), catalogs, fresh, today)
        inspect(index, old)
        index["files"] = marks | {"catalogs": ours}
        for name in ("hospitals", "medicines"):
            shutil.rmtree(target / name, ignore_errors=True)
            shutil.copytree(fresh / name, target / name)
        shutil.copy(fresh / "unplaced.json", target / "unplaced.json")
        bulletin.save_index(target, index)
    return index


def clean(folder: Path, first_year: int, last_year: int) -> None:
    """Borra solo lo descargado: pesa unos 800 MB y la próxima vez se baja de nuevo."""
    for year in range(first_year, last_year + 1):
        (folder / f"{year}.jsonl.gz").unlink(missing_ok=True)
