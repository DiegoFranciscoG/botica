"""Descarga las compras por año desde el registro de Open Contracting Partnership."""

import hashlib
import shutil
import time
import urllib.error
import urllib.request
from collections.abc import Callable
from pathlib import Path

URL = "https://data.open-contracting.org/en/publication/110/download?name={year}.jsonl.gz"
AGENT = "botica-datos-abiertos"


def fetch(
    year: int,
    folder: Path,
    url: str = URL,
    tries: int = 4,
    wait: Callable[[float], None] = time.sleep,
) -> Path | None:
    """Baja un año a un archivo temporal y lo mueve solo si llegó completo.

    Devuelve `None` si la fuente todavía no tiene ese año.
    """
    folder.mkdir(parents=True, exist_ok=True)
    target, partial = folder / f"{year}.jsonl.gz", folder / f"{year}.part"
    request = urllib.request.Request(url.format(year=year), headers={"User-Agent": AGENT})
    for attempt in range(1, tries + 1):
        try:
            with (
                urllib.request.urlopen(request, timeout=120) as response,
                partial.open("wb") as out,
            ):
                shutil.copyfileobj(response, out, 1 << 20)
                expected = response.headers.get("Content-Length")
            if expected and partial.stat().st_size != int(expected):
                raise OSError(f"llegaron {partial.stat().st_size} de {expected} bytes")
            with partial.open("rb") as f:
                if f.read(2) != b"\x1f\x8b":
                    raise OSError("la respuesta no es un archivo gzip")
            partial.replace(target)
            return target
        except (OSError, urllib.error.URLError) as error:
            partial.unlink(missing_ok=True)
            if isinstance(error, urllib.error.HTTPError) and error.code == 404:
                return None
            if attempt == tries:
                raise SystemExit(f"No se pudo descargar {year}: {error}") from error
            wait(10 * 2 ** (attempt - 1))
    raise AssertionError("inalcanzable")


def fingerprint(path: Path) -> str:
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()
