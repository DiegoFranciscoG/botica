"""Nombres de medicinas y hospitales: cómo se reconocen aunque cada entidad los escriba distinto."""

import csv
import re
import unicodedata
from collections.abc import Iterable
from dataclasses import dataclass
from pathlib import Path

FORMS = r"(?:Sólido|Líquido|Semisólido|Gas)\s+(?:para\s+)?[a-záéíóúñ]+"
_STRUCTURED = re.compile(
    rf"^(?P<name>.+?)(?:,|\s-|\s)\s*(?P<form>{FORMS}(?:\s*\([^)]*\))?)[,\-\s]+(?P<rest>.+)$"
)
_PRESENTATION = re.compile(r",?\s*(?:Caja|Funda|Frasco|Tubo|Sobre|Bolsa|Envase)\b.*$", re.IGNORECASE)
_HEALTH = re.compile(
    r"\b(HOSPITAL|MATERNIDAD|CLINICO QUIRURGICO|CENTRO DE ESPECIALIDADES|INSTITUTO ONCOLOGICO)\b"
    r"|\bDIRECCION DISTRITAL\b.*\bSALUD\b|\bCOORDINACION ZONAL\b.*\bSALUD\b"
)
_NOT_HEALTH = re.compile(r"\b(VETERINARI[OA]|MUNICIPAL|BOMBEROS|PETROECUADOR)\b")


def plain(text: str) -> str:
    """Mayúsculas, sin tildes ni signos, con un solo espacio entre palabras."""
    text = unicodedata.normalize("NFKD", text or "")
    text = "".join(c for c in text if not unicodedata.combining(c)).upper()
    return re.sub(r"[^A-Z0-9%]+", " ", text).strip()


def slug(text: str) -> str:
    return plain(text.replace("%", " por ciento ")).lower().replace(" ", "-")


def title(text: str) -> str:
    """ "HOSPITAL DE MUESTRA" → "Hospital de Muestra"."""
    small = {"De", "Del", "La", "Las", "Los", "El", "Y"}
    first, *rest = text.title().split()
    return " ".join([first, *(w.lower() if w in small else w for w in rest)])


@dataclass(frozen=True)
class Medicine:
    id: str
    name: str
    form: str
    strength: str
    cpcs: tuple[str, ...]


def parse_official(description: str) -> tuple[str, str, str] | None:
    """Separa "Losartán, Sólido oral, 50 mg, Caja x blíster" en nombre, forma y concentración."""
    match = _STRUCTURED.match(" ".join(description.split()))
    if not match:
        return None
    name, form = re.sub(r"\(\s+|\s+\)", lambda m: m[0].strip(), match["name"]), match["form"]
    strength = _PRESENTATION.sub("", match["rest"])
    # "Líquido parenteral / Sólido parenteral, 10 mg": la segunda forma también es forma.
    if other := re.match(rf"\s*/\s*({FORMS})[,\-\s]*", strength):
        form, strength = f"{form} / {other[1]}", strength[other.end() :]
    return name.strip(" ,-"), form, strength.replace("? ", "").strip(" ,-*")


def read_medicines(path: Path) -> list[Medicine]:
    with path.open(encoding="utf-8") as f:
        return [
            Medicine(r["id"], r["name"], r["form"], r["strength"], tuple(r["cpcs"].split("|")))
            for r in csv.DictReader(f)
        ]


class MedicineMatcher:
    """Reconoce una medicina por su código CPC oficial y, si no lo tiene, por su descripción.

    La descripción solo cuenta cuando nombre y concentración apuntan a una única medicina: ante la
    duda el ítem se descarta, porque una compra mal asignada tapa un faltante real.
    """

    def __init__(self, medicines: Iterable[Medicine]):
        self._by_cpc: dict[str, str] = {}
        self._by_text: dict[tuple[str, str], set[str]] = {}
        for m in medicines:
            for cpc in m.cpcs:
                self._by_cpc[cpc] = m.id
            self._by_text.setdefault((plain(m.name), _dose(m.strength)), set()).add(m.id)

    def match(self, cpc: str | None, description: str | None) -> str | None:
        if cpc and cpc in self._by_cpc:
            return self._by_cpc[cpc]
        text = plain(description or "")
        dose = _dose(description or "")
        if not text or not dose:
            return None
        found: set[str] = set()
        for (name, known_dose), ids in self._by_text.items():
            if known_dose == dose and (text == name or text.startswith(name + " ")):
                found |= ids
        return found.pop() if len(found) == 1 else None


def _dose(text: str) -> str:
    """Primera concentración del texto, sin espacios: "1 000 mg" y "1000MG" son iguales."""
    text = (text or "").upper().replace("\xa0", " ")
    match = re.search(r"(\d[\d ]*(?:[.,]\d+)?)\s*(MCG|MG|G|UI|MEQ|%)(?:\s*/\s*(\d*\s*ML|DOSIS))?", text)
    if not match:
        return ""
    number = match[1].replace(" ", "").replace(",", ".")
    return f"{number}{match[2]}" + (f"/{match[3].replace(' ', '')}" if match[3] else "")


@dataclass(frozen=True)
class Hospital:
    id: str
    name: str
    city: str
    province: str
    network: str
    readings: tuple[tuple[str, int], ...]
    reading_source: str
    aliases: tuple[str, ...]


def read_hospitals(path: Path) -> list[Hospital]:
    hospitals = []
    with path.open(encoding="utf-8") as f:
        for r in csv.DictReader(f):
            months = (("2025-09", r["september_2025"]), ("2025-12", r["december_2025"]))
            readings = tuple((month, int(value)) for month, value in months if value)
            aliases = tuple(plain(a) for a in r["aliases"].split("|") if a)
            hospitals.append(
                Hospital(
                    r["id"],
                    r["name"],
                    r["city"],
                    r["province"],
                    r["network"],
                    readings,
                    r["reading_source"],
                    aliases,
                )
            )
    return hospitals


def is_health_buyer(name: str) -> bool:
    name = plain(name)
    return bool(_HEALTH.search(name)) and not _NOT_HEALTH.search(name)


class HospitalMatcher:
    """Une el nombre con que una entidad compra con el hospital que conoce la gente."""

    def __init__(self, hospitals: Iterable[Hospital]):
        pairs = [(a, h) for h in hospitals for a in {plain(h.name), *h.aliases}]
        self._aliases = sorted(pairs, key=lambda p: -len(p[0]))

    def match(self, buyer: str, province: str | None = None) -> str | None:
        text = f" {plain(buyer)} "
        hits = [h for alias, h in self._aliases if f" {alias} " in text]
        # Hay nombres repetidos (San Vicente de Paúl, Isidro Ayora): decide la provincia.
        if province:
            hits = [h for h in hits if h.province == province]
        return hits[0].id if hits else None
