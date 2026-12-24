"""Nombres de medicinas y hospitales: cómo se reconocen aunque cada entidad los escriba distinto."""

import csv
import re
import unicodedata
from collections.abc import Iterable
from dataclasses import dataclass, replace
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
    r"|IESS\w*|ISSFA|ISSPOL|SEGURIDAD SOCIAL|SEGURO SOCIAL CAMPESINO|MINISTERIO DE SALUD"
    r"|PUESTO DE SALUD|ATENCION INTEGRAL EN SALUD|LOGISTICA EN SALUD|DIRECCION DE SANIDAD)\b"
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


# "A" no va aquí: en "Centro de Salud A" es la categoría.
_SMALL = {"De", "Del", "La", "Las", "Los", "El", "Y", "Al", "En"}
_INITIALS = {"Iess", "Issfa", "Isspol", "Msp", "Ail", "E.P.", "Ii", "Iii", "Iv", "Vi"}
_ARTICLES = {"La", "Las", "Los", "El"}
# Lugares cuyo artículo es parte del nombre: "de La Libertad", pero "de la Costa".
_PLACES = {"Libertad", "Troncal", "Mana", "Maná", "Concordia", "Joya", "Oro", "Ceibos", "Mariscal", "Esteros"}
_ACCENTED = dict(
    zip(
        "Direccion Coordinacion Atencion Rehabilitacion Clinico Clinica Medico Medica Basico Quirurgico "
        "Quirurgica Pediatrico Oncologico Oncologica Dialisis Dia Publica Logistica Policia".split(),
        "Dirección Coordinación Atención Rehabilitación Clínico Clínica Médico Médica Básico Quirúrgico "
        "Quirúrgica Pediátrico Oncológico Oncológica Diálisis Día Pública Logística Policía".split(),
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
    # "De El Carmen" no se contrajo en "del" porque es el nombre del lugar.
    if words[i] == "El" and words[i - 1] == "De":
        return True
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


@dataclass(frozen=True)
class Mention:
    """Una medicina nombrada en un texto."""

    # Vacío si el texto no alcanza para saber cuál de las presentaciones es.
    medicine: str | None
    # El nombre a secas. Vacío si la concentración escrita no está en la lista oficial.
    generic: str | None
    # Si el texto empieza por ella: habla de esa medicina y no solo la menciona.
    first: bool


# Lo que va entre paréntesis en la lista oficial y no es otro nombre de la medicina.
_NOT_A_NAME = re.compile(
    r"^(ACCION|SIN|NO|O|SAL|COMPATIBLES|POLISACARIDO|PANCREATINA|CONEJO|EQUINA|ASPARTA|LISPRO|ACETATO|LEVOGIRA"
    r"|LIPIDOS|MACROGOL)\b"
)
_LEFT_OUT = re.compile(r"\bEXCLU\w+\b.*?(?=[),;]|\bPARA\b|$)")
_LEAD = re.compile(
    r"^\W*(?:(?:ADQUISICION|COMPRA|ADQUIRIR|PROVISION|DEL?|LOS?|LAS?|MEDICAMENTOS?|FARMACOS?|MEDICINAS?)\W+)*"
)


def _loose(text: str) -> str:
    """Mayúsculas y sin tildes, pero con los signos que importan para la concentración."""
    text = unicodedata.normalize("NFKD", (text or "").replace("\xa0", " "))
    text = "".join(c for c in text if not unicodedata.combining(c)).upper()
    return re.sub(r"[^A-Z0-9%+/.,;)]+", " ", text.replace("POR CIENTO", "%"))


def _names_of(official: str) -> set[str]:
    """ "Epinefrina (adrenalina)" también se escribe "epinefrina" y "adrenalina"."""
    short, _, rest = re.sub(r":.*$", "", official).partition("(")
    names = {plain(official), plain(short)}
    inside = plain(rest.partition(")")[0])
    if inside and not _NOT_A_NAME.match(inside):
        names.add(inside)
    return names - {"", "COMBINACIONES", "CARBOHIDRATOS"}


class MedicineMatcher:
    """Reconoce una medicina por su código CPC oficial y, si no lo tiene, por su descripción.

    La descripción solo cuenta cuando apunta a una única medicina: por nombre y concentración, o por
    el nombre solo si la lista tiene una sola presentación. Ante la duda el ítem se descarta, porque
    una compra mal asignada tapa un faltante real.
    """

    def __init__(self, medicines: Iterable[Medicine], other_names: dict[str, str] | None = None):
        self._medicines = {m.id: m for m in medicines}
        self._by_cpc = {cpc: m.id for m in self._medicines.values() for cpc in m.cpcs}
        self._by_name: dict[str, set[str]] = {}
        official = {plain(m.name) for m in self._medicines.values()}
        for m in self._medicines.values():
            for name in _names_of(m.name):
                self._by_name.setdefault(name, set()).add(m.id)
        for name in self._by_name.keys() - official:
            # Un nombre recortado vale por todas las que empiezan igual: "insulina humana" son dos.
            for m in self._medicines.values():
                if plain(m.name).startswith(name + " "):
                    self._by_name[name].add(m.id)
        for name, medicine in (other_names or {}).items():
            self._by_name[name] = {medicine}
        longest = sorted(self._by_name, key=len, reverse=True)
        words = "|".join(r"[^A-Z0-9%]+".join(map(re.escape, name.split())) for name in longest)
        self._names = re.compile(rf"(?<![A-Z0-9])(?:{words})(?![A-Z0-9])")
        # Las mismas descripciones se repiten miles de veces.
        self._found: dict[str, list[Mention]] = {}

    def match(self, codes: Iterable[str | None] | str | None, description: str | None) -> str | None:
        """`codes` puede ser uno o varios: las órdenes del catálogo traen el oficial con un punto."""
        for code in [codes] if isinstance(codes, str) else codes or []:
            if found := self._by_cpc.get((code or "").replace(".", "")):
                return found
        said = self.find(description)
        return said[0].medicine if len(said) == 1 and said[0].first else None

    def generic(self, description: str | None) -> str | None:
        """El nombre, si está en la lista, aunque no se sepa cuál de sus presentaciones es."""
        said = self.find(description)
        return said[0].generic if len(said) == 1 and said[0].first else None

    def find(self, text: str | None) -> list[Mention]:
        """Las medicinas de la lista que nombra un texto, como la descripción de una subasta."""
        text = text or ""
        if text not in self._found:
            self._found[text] = self._read(text)
        return self._found[text]

    def complete(self, mention: Mention, subject: str | None) -> Mention:
        """Si al nombre le falta la concentración, la busca en el título del proceso."""
        if mention.medicine or not mention.generic:
            return mention
        same = {m.medicine for m in self.find(subject) if m.medicine and m.generic == mention.generic}
        return replace(mention, medicine=same.pop()) if len(same) == 1 else mention

    def _read(self, text: str) -> list[Mention]:
        text = _LEFT_OUT.sub(" ", _loose(text))
        hits = list(self._names.finditer(text))
        lead = _LEAD.match(text).end()
        found: list[Mention] = []
        for i, hit in enumerate(hits):
            before = text[: hit.start()].rstrip(" ")
            after = text[hit.end() : hits[i + 1].start() if i + 1 < len(hits) else None]
            # "Losartán + hidroclorotiazida" es otra medicina, no losartán.
            if before.endswith("+") or after.lstrip(" ").startswith("+"):
                continue
            medicine, generic = self._which(self._by_name[plain(hit[0])], after)
            mention = Mention(medicine, generic, hit.start() <= lead)
            if not any((m.medicine, m.generic) == (medicine, generic) for m in found):
                found.append(mention)
        return found

    def _which(self, ids: set[str], after: str) -> tuple[str | None, str | None]:
        chosen = [self._medicines[i] for i in sorted(ids)]
        names = {slug(m.name) for m in chosen}
        generic = names.pop() if len(names) == 1 else None
        if dose := dose_of(after):
            exact = [m for m in chosen if dose_of(m.strength) in (dose, "")]
            # "Insulina glargina 100 UI": le falta decir "por mL", pero no hay otra.
            chosen = exact or [m for m in chosen if dose_of(m.strength).startswith(dose + "/")]
            if not chosen:
                return None, None
        if len(chosen) > 1:
            chosen = [m for m in chosen if plain(m.form) in plain(after)] or chosen
        return (chosen[0].id, slug(chosen[0].name)) if len(chosen) == 1 else (None, generic)


_DOSE = re.compile(
    r"(\d[\d ]*(?:[.,]\d+)?)\s*(MCG|MG|G|U\.?I|MEQ|%)[RS]?(?![A-Z])\.?"
    r"(?:\s*(?:/|\bSOBRE\b)\s*(\d*\s*ML|DOSIS)\b|\s+(ML)\b)?"
)


def dose_of(text: str) -> str:
    """Primera concentración del texto, siempre escrita igual: "1 000 mg", "1.000MG" y "1 g" son 1000MG."""
    match = _DOSE.search((text or "").upper().replace("\xa0", " ").replace("UIML", "UI/ML"))
    if not match:
        return ""
    number, unit = match[1].replace(" ", ""), match[2].replace(".", "")
    # En Ecuador el punto separa miles: "1.000 mg" son mil. "0.125 mg" no.
    if re.fullmatch(r"[1-9]\d{0,2}\.\d{3}", number):
        number = number.replace(".", "")
    amount = float(number.replace(",", "."))
    if unit == "G":
        amount, unit = amount * 1000, "MG"
    volume = (match[3] or match[4] or "").replace(" ", "")
    return f"{amount:.10g}{unit}" + (f"/{volume}" if volume else "")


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


# Sus informes de rendición de cuentas dan el RUC y la red. Sin eso se confunden con los del Ministerio,
# que en la misma ciudad se llaman casi igual.
_IESS = {"0560012550001", "1865020860001"}

# Quién compra para toda la red del Ministerio: su matriz y, desde 2026, AIL E.P. (Decreto 393).
MINISTRY = "1760001120001"
_COMPANY = "ABASTECIMIENTO INFRAESTRUCTURA Y LOGISTICA EN SALUD"


def is_supply_company(name: str) -> bool:
    return _COMPANY in plain(name)


def network_of(name: str, ruc: str = "") -> str:
    """La red, solo cuando consta: los distritos y zonas de salud son del Ministerio."""
    if ruc in _IESS:
        return "IESS"
    name = plain(name)
    if name.startswith("DIRECCION NACIONAL DE ATENCION INTEGRAL EN SALUD"):
        return "Policía Nacional"
    if "SANIDAD DE LA ARMADA" in name:
        return "Armada"
    office = re.search(r"\b(DISTRITAL|DISTRITO|ZONAL|DIRECCION PROVINCIAL)\b", name) and "SALUD" in name
    return "MSP" if office or name.startswith("MINISTERIO DE SALUD") else ""


class HospitalMatcher:
    """Une el nombre con que una entidad compra con el hospital que conoce la gente."""

    def __init__(self, hospitals: Iterable[Hospital]):
        pairs = [(a, h) for h in hospitals for a in {plain(h.name), *h.aliases}]
        self._aliases = sorted(pairs, key=lambda p: -len(p[0]))

    def match(self, buyer: str, province: str | None = None, ruc: str | None = None) -> str | None:
        # Hay hospitales con el mismo nombre en la misma ciudad: a esos los separa el RUC.
        for alias, h in self._aliases:
            if ruc and alias == ruc:
                return h.id
        text = f" {plain(buyer)} "
        hits = [h for alias, h in self._aliases if f" {alias} " in text]
        # Hay nombres repetidos (San Vicente de Paúl, Isidro Ayora): decide la provincia.
        if province:
            hits = [h for h in hits if h.province == province]
        return hits[0].id if hits else None
