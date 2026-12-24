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
# Quién compra para pacientes. Los nombres vienen escritos de muchas formas y con faltas.
_HEALTH = re.compile(
    r"\b(HOSPITAL\w*|MATERNIDAD|CLINICO\w*|CENTRO DE ESPECIALIDADES|ONCOLOGIC[AO]|DIALISIS|REHABILITACION"
    r"|CENTRO DE SALUD|CENTRO MEDICO|DISPENSARIO|UNIDAD MEDICA|ATENCION AMBULATORIA|SUBCENTRO"
    r"|IESS\w*|ISSFA|ISSPOL|SEGURO SOCIAL CAMPESINO|MINISTERIO DE SALUD)\b"
    r"|\b(DISTRITAL|DISTRITO|ZONAL|PROVINCIAL)\b.*\bSALUD\b|\bSALUD\b.*\b(DISTRITAL|DISTRITO|ZONAL)\b"
)
_NOT_HEALTH = re.compile(r"\b(VETERINARI[OA]|MUNICIPAL\w*|BOMBEROS|PETROECUADOR|UNIVERSIDAD)\b")


def plain(text: str) -> str:
    """Mayúsculas, sin tildes ni signos, con un solo espacio entre palabras."""
    text = unicodedata.normalize("NFKD", text or "")
    text = "".join(c for c in text if not unicodedata.combining(c)).upper()
    return re.sub(r"[^A-Z0-9%]+", " ", text).strip()


def slug(text: str) -> str:
    return plain(text.replace("%", " por ciento ")).lower().replace(" ", "-")


_SMALL = {"De", "Del", "La", "Las", "Los", "El", "Y", "A", "Al", "En"}
_INITIALS = {"Iess", "Issfa", "Isspol", "Msp", "Ii", "Iii", "Iv", "Vi"}
_ARTICLES = {"La", "Las", "Los", "El"}
# Lugares cuyo artículo es parte del nombre: "de La Libertad", pero "de la Costa".
_PLACES = {"Libertad", "Troncal", "Mana", "Maná", "Concordia", "Joya", "Oro", "Ceibos", "Mariscal"}
_ACCENTED = dict(
    zip(
        "Direccion Coordinacion Atencion Rehabilitacion Clinico Clinica Medico Medica Basico Quirurgico "
        "Quirurgica Pediatrico Oncologico Oncologica Dialisis Dia".split(),
        "Dirección Coordinación Atención Rehabilitación Clínico Clínica Médico Médica Básico Quirúrgico "
        "Quirúrgica Pediátrico Oncológico Oncológica Diálisis Día".split(),
        strict=True,
    )
)


def title(text: str) -> str:
    """ "DIRECCION DISTRITAL 11D06- CALVAS-SALUD" → "Dirección Distrital 11D06 Calvas Salud"."""
    words = re.sub(r"[\s\-_,()\"]+", " ", text).strip().title().split()
    out = []
    for i, word in enumerate(words):
        if word in _INITIALS:
            word = word.upper()
        elif i and word in _SMALL and not _is_name(words, i):
            word = word.lower()
        out.append(_ACCENTED.get(word, word))
    return " ".join(out)


def _is_name(words: list[str], i: int) -> bool:
    """El artículo es parte de un nombre propio: "Hospital Los Ceibos", "Distrito La Troncal"."""
    if words[i] not in _ARTICLES or i + 1 == len(words):
        return False
    return words[i + 1] in _PLACES or words[i - 1] not in _SMALL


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


def read_other_names(path: Path) -> dict[str, str]:
    """Nombres con que aparecen en las órdenes medicinas que la lista oficial llama de otra forma."""
    with path.open(encoding="utf-8") as f:
        return {plain(r["written"]): r["medicine"] for r in csv.DictReader(f)}


class MedicineMatcher:
    """Reconoce una medicina por su código CPC oficial y, si no lo tiene, por su descripción.

    La descripción solo cuenta cuando apunta a una única medicina: por nombre y concentración, o por
    el nombre solo si la lista tiene una sola presentación. Ante la duda el ítem se descarta, porque
    una compra mal asignada tapa un faltante real.
    """

    def __init__(self, medicines: Iterable[Medicine], other_names: dict[str, str] | None = None):
        self._by_cpc: dict[str, str] = {}
        self._by_text: dict[tuple[str, str], set[str]] = {}
        self._by_name: dict[str, set[str]] = {}
        for m in medicines:
            for cpc in m.cpcs:
                self._by_cpc[cpc] = m.id
            self._by_text.setdefault((plain(m.name), _dose(m.strength)), set()).add(m.id)
            self._by_name.setdefault(plain(m.name), set()).add(m.id)
        for name, medicine in (other_names or {}).items():
            self._by_name[name] = {medicine}

    def match(self, codes: Iterable[str | None] | str | None, description: str | None) -> str | None:
        """`codes` puede ser uno o varios: las órdenes del catálogo traen el oficial con un punto."""
        for code in [codes] if isinstance(codes, str) else codes or []:
            if found := self._by_cpc.get((code or "").replace(".", "")):
                return found
        text = plain(description or "")
        dose = _dose(description or "")
        if not text:
            return None
        if not dose:
            named = self._by_name.get(text, set())
            return next(iter(named)) if len(named) == 1 else None
        found_ids: set[str] = set()
        for (name, known_dose), ids in self._by_text.items():
            if known_dose == dose and (text == name or text.startswith(name + " ")):
                found_ids |= ids
        return found_ids.pop() if len(found_ids) == 1 else None

    def generic(self, description: str | None) -> str | None:
        """El nombre, si está en la lista, aunque no se sepa cuál de sus presentaciones es."""
        name = slug(description or "")
        return name if plain(description or "") in self._by_name else None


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
