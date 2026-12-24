"""Lee los procesos del SERCOP (OCDS, un JSON por línea) y saca las compras de medicinas.

Lo que se sabe de la fuente y se respeta aquí:
- El comprador es `EC-RUC-<ruc>-<secuencia>`; la secuencia cambia, el RUC no.
- Los `id` de `awards/items` se repiten, así que no sirven como clave.
- Las órdenes del catálogo electrónico no traen fecha de adjudicación: vale la del proceso. Su código
  oficial viene en `additionalClassifications`, escrito con un punto ("35260.367686").
- Muchas órdenes describen la medicina solo con su nombre, sin forma ni concentración.
- Desde 2024 muchas subastas anotan "Medicamentos para usos terapéuticos o profilácticos" en vez de la
  medicina. El nombre queda, si acaso, en la descripción del proceso (`tender.description`).
- Le faltan meses enteros de órdenes de catálogo. En esos meses no constar no es no haber comprado.
- Los códigos 3529 son insumos: gasas, guantes, reactivos. No cuentan como compra de medicinas.
- Hay adjudicaciones con fecha posterior a la publicación o imposibles: se descartan y se cuentan.
- `unit.value.amount` significa precio unitario o total del renglón según el procedimiento. Botica
  no usa precios, solo fechas y cantidades, para no arrastrar esa ambigüedad.
"""

import re
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from datetime import date
from pathlib import Path
from statistics import median

import duckdb

from .names import HospitalMatcher, MedicineMatcher, dose_of, is_health_buyer, plain, slug

_COLUMNS = """{
    ocid: 'VARCHAR', date: 'VARCHAR',
    buyer: 'STRUCT(id VARCHAR, name VARCHAR)',
    awards: 'STRUCT(id VARCHAR, "date" VARCHAR, status VARCHAR, items STRUCT(description VARCHAR,
             quantity DOUBLE, classification STRUCT(id VARCHAR),
             additionalClassifications STRUCT(id VARCHAR)[])[])[]',
    parties: 'STRUCT(id VARCHAR, address STRUCT(region VARCHAR))[]',
    tender: 'STRUCT(description VARCHAR)'
}"""

_QUERY = f"""
with process as (
    select ocid, buyer, awards, parties, trim(tender.description) as subject,
           try_cast(left("date", 10) as date) as released_on
    from read_json($files, format = 'newline_delimited', columns = {_COLUMNS},
                   ignore_errors = true, maximum_object_size = 67108864)
    where ocid is not null and buyer.name is not null
), award as (
    select ocid, split_part(buyer.id, '-', 3) as ruc, trim(buyer.name) as buyer, released_on, subject,
           list_filter(parties, lambda p: p.id = buyer.id)[1].address.region as region,
           unnest(awards) as award
    from process
), item as (
    select * exclude (award), coalesce(try_cast(left(award."date", 10) as date), released_on) as bought_on,
           award.status as status, unnest(award.items) as item
    from award
)
select distinct ocid, ruc, buyer, region, bought_on, released_on,
       list_prepend(item.classification.id,
                    list_transform(item.additionalClassifications, lambda c: c.id)) as codes,
       trim(item.description) as description, item.quantity as units, subject
from item
where coalesce(status, 'active') in ('active', 'pending')
  and (item.classification.id is null or item.classification.id like '352%'
       or len(list_filter(item.additionalClassifications, lambda c: c.id like '352%')) > 0)
order by ocid, description, units
"""


_ORDERS = """
select left("date", 7) as month, count(*) filter (where ocid like 'ocds-%-CE-%') as orders
from read_json($files, format = 'newline_delimited', columns = {ocid: 'VARCHAR', date: 'VARCHAR'},
               ignore_errors = true, maximum_object_size = 67108864)
where try_cast(left("date", 10) as date) is not null
group by month order by month
"""
# Con menos órdenes de catálogo al mes no se puede distinguir un mes flojo de uno que falta.
MIN_ORDERS = 500

# Código de un grupo entero ("35260.00.1") y no de una medicina ("35260.367686").
_WHOLE_GROUP = re.compile(r"352[1-7]\d00\d{0,2}")
_GROUP_NAME = re.compile(
    r"^(OTROS |OTRAS |ADQUISICION DE )?(MEDICAMENTOS?|FARMACOS?|PRODUCTOS FARMACEUTICOS)\b"
    # Los capítulos del cuadro nacional: "Sistema nervioso" no es una medicina.
    r"|^(ANTIINFECCIOSOS PARA|AGENTES ANTINEOPLASICOS|SANGRE Y ORGANOS|TRACTO ALIMENTARIO)\b"
    r"|^(DERMATOLOGICOS|SUPLEMENTOS MINERALES)\b"
    r"|^SISTEMA (NERVIOSO|RESPIRATORIO|CARDIOVASCULAR|MUSCULO ESQUELETICO|GENITOURINARIO)\b"
    # Y los renglones que mandan a leer otro papel.
    r"|^(VARIOS|SIN DEFINIR|TDR)$|^(DE ACUERDO|CONFORME|FAVOR|VER|REVISAR|VERIFICAR)\b.*\bESPECIFICACION"
)


@dataclass(frozen=True)
class Purchase:
    hospital: str
    medicine: str
    bought_on: date
    units: float
    # Número del proceso en el SERCOP, para que cualquiera pueda buscarlo.
    process: str = ""

    @property
    def counted(self) -> int | None:
        """Unidades, si el contrato las dice: muchas subastas anotan "1" y es el lote completo."""
        units = round(self.units)
        return units if units > 1 or (units == 1 and self.process.startswith("CE-")) else None


@dataclass
class Reading:
    purchases: list[Purchase] = field(default_factory=list)
    # Compras que dan el nombre de la medicina y no la concentración. `medicine` lleva solo el nombre.
    unclear: list[Purchase] = field(default_factory=list)
    # Contratos de medicinas que no dicen de cuál: entidad → proceso → fecha.
    unnamed: dict[str, dict[str, date]] = field(default_factory=dict)
    # Último contrato de medicinas de cada entidad, estén o no en la lista.
    last_seen: dict[str, date] = field(default_factory=dict)
    # Entidades de salud que no están en el catálogo: RUC → (nombre, provincia).
    new_hospitals: dict[str, tuple[str, str]] = field(default_factory=dict)
    counts: Counter = field(default_factory=Counter)
    # Órdenes de catálogo de cada mes en la fuente, y los meses ("2025-04") que no trae.
    orders: dict[str, int] = field(default_factory=dict)
    gaps: list[str] = field(default_factory=list)
    # Lo que no se pudo ubicar, para seguir mejorando la lectura: motivo → texto → veces.
    unplaced: dict[str, Counter] = field(default_factory=lambda: defaultdict(Counter))


def process_of(ocid: str) -> str:
    """ "ocds-5wno2w-CE-20250002777762-87497" → "CE-20250002777762"."""
    return re.sub(r"^ocds-[^-]+-|-\d+$", "", ocid)


def missing_months(orders: dict[str, int]) -> list[str]:
    """Meses casi sin órdenes de catálogo entre meses con miles: faltan en la fuente, no en la realidad."""
    if not any(orders.values()):
        return []
    first, last = min(m for m, n in orders.items() if n), max(orders)
    months, year, month = [], int(first[:4]), int(first[5:7])
    while f"{year}-{month:02d}" <= last:
        months.append(f"{year}-{month:02d}")
        year, month = (year + 1, 1) if month == 12 else (year, month + 1)
    missing = []
    # El último mes suele venir a medias y no se juzga.
    for i, name in enumerate(months[:-1]):
        around = [orders.get(m, 0) for m in months[max(0, i - 6) : i + 7] if orders.get(m, 0)]
        usual = median(around) if around else 0
        if usual >= MIN_ORDERS and orders.get(name, 0) < usual / 20:
            missing.append(name)
    return missing


def _kind(codes: list[str]) -> str:
    """Qué dice el código del renglón: una medicina, un insumo, otra cosa o nada."""
    if not codes:
        return "unknown"
    if any(re.match(r"352[1-7]", c) for c in codes):
        return "medicine"
    return "supply" if any(c.startswith("3529") for c in codes) else "other"


def read(
    files: list[Path],
    medicines: MedicineMatcher,
    hospitals: HospitalMatcher,
    first_day: date = date(2015, 1, 1),
    recent: date = date.max,
) -> Reading:
    """`recent` es desde cuándo se guarda, para el diagnóstico, el texto de lo que no se pudo ubicar."""
    reading = Reading()
    names: dict[str, tuple[date, str, str]] = {}
    seen: set[tuple[str, str]] = set()

    def left_out(why: str, day: date | None, text: str | None = None) -> None:
        reading.counts[why] += 1
        if text and day and day >= recent:
            reading.unplaced[why][" ".join(text.split())[:140]] += 1

    with duckdb.connect() as db:
        db.execute("set preserve_insertion_order = false")
        paths = [str(f) for f in files]
        reading.orders = dict(db.execute(_ORDERS, {"files": paths}).fetchall())
        reading.gaps = missing_months(reading.orders)
        rows = db.execute(_QUERY, {"files": paths})
        while batch := rows.fetchmany(50_000):
            for ocid, ruc, buyer, region, bought_on, released_on, raw, description, units, subject in batch:
                reading.counts["items"] += 1
                codes = [c.replace(".", "") for c in raw or [] if c]
                kind = _kind(codes)
                if not is_health_buyer(buyer):
                    left_out("not_health", bought_on, buyer if kind == "medicine" else None)
                    continue
                if bought_on is None or bought_on < first_day or (released_on and bought_on > released_on):
                    left_out("bad_date", bought_on)
                    continue
                if not units or units <= 0:
                    left_out("no_quantity", bought_on)
                    continue

                # Con código de otra cosa, "Urea" es un abono. Solo vale si además da la concentración.
                readable = kind in ("medicine", "unknown") or dose_of(description or "")
                exact = medicines.match(codes, description) if readable else None
                named = [m for m in medicines.find(description) if m.first or kind == "medicine"]
                named = named if readable and not exact else []
                whole_group = kind == "medicine" and (
                    any(_WHOLE_GROUP.fullmatch(c) for c in codes)
                    or _GROUP_NAME.match(plain(description or ""))
                )
                if not exact and not named and whole_group:
                    named = medicines.find(subject)
                named = [medicines.complete(m, subject) for m in named]
                found = [(exact, "kept")] if exact else []
                found += [(m.medicine, "kept") for m in named if m.medicine]
                found += [(m.generic, "which_strength") for m in named if m.generic and not m.medicine]
                if not found and kind != "medicine":
                    # Un insumo, útiles de oficina o un texto suelto: no es una compra de medicinas.
                    left_out({"supply": "supplies"}.get(kind, "not_a_medicine"), bought_on)
                    continue

                province = slug(region or "").removesuffix("-de-los-tsachilas")
                hospital = hospitals.match(buyer, province or None, ruc)
                if hospital is None:
                    # Una entidad cambia de nombre con los años; su RUC no. Vale el nombre más nuevo.
                    hospital = ruc if ruc and ruc.isdigit() else slug(buyer)[:80].strip("-")
                    kept = names.setdefault(hospital, (date.min, buyer, province))
                    names[hospital] = max(kept, (released_on or date.min, buyer, province))
                reading.last_seen[hospital] = max(bought_on, reading.last_seen.get(hospital, date.min))
                if not found:
                    if whole_group:
                        left_out("unnamed", bought_on, subject or description)
                        reading.unnamed.setdefault(hospital, {})[process_of(ocid)] = bought_on
                    else:
                        left_out("not_in_the_list", bought_on, description)
                    continue
                for medicine, count in found:
                    # Un proceso con varios lotes iguales nombra la misma medicina una vez por lote.
                    if len(found) > 1 or not exact:
                        if (ocid, medicine) in seen:
                            continue
                        seen.add((ocid, medicine))
                    reading.counts[count] += 1
                    if count == "which_strength" and bought_on >= recent:
                        reading.unplaced[count][f"{description} [{' '.join(codes)}]"[:140]] += 1
                    # Si el proceso nombra varias, la cantidad no dice cuánto es de cada una.
                    amount = float(units) if len(found) == 1 else 1.0
                    bucket = reading.purchases if count == "kept" else reading.unclear
                    bucket.append(Purchase(hospital, medicine, bought_on, amount, process_of(ocid)))
    reading.new_hospitals = {key: (name, province) for key, (_, name, province) in names.items()}
    return reading
