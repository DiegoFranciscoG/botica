"""Lee los procesos del SERCOP (OCDS, un JSON por línea) y saca las compras de medicinas.

Lo que se sabe de la fuente y se respeta aquí:
- El comprador es `EC-RUC-<ruc>-<secuencia>`; la secuencia cambia, el RUC no.
- Los `id` de `awards/items` se repiten, así que no sirven como clave.
- Las órdenes del catálogo electrónico no traen fecha de adjudicación: vale la del proceso. Su código
  oficial viene en `additionalClassifications`, escrito con un punto ("35260.367686").
- Muchas órdenes describen la medicina solo con su nombre, sin forma ni concentración.
- Hay adjudicaciones con fecha posterior a la publicación o imposibles: se descartan y se cuentan.
- `unit.value.amount` significa precio unitario o total del renglón según el procedimiento. Botica
  no usa precios, solo fechas y cantidades, para no arrastrar esa ambigüedad.
"""

import re
from collections import Counter
from dataclasses import dataclass, field
from datetime import date
from pathlib import Path

import duckdb

from .names import HospitalMatcher, MedicineMatcher, is_health_buyer, slug

_COLUMNS = """{
    ocid: 'VARCHAR', date: 'VARCHAR',
    buyer: 'STRUCT(id VARCHAR, name VARCHAR)',
    awards: 'STRUCT(id VARCHAR, "date" VARCHAR, status VARCHAR, items STRUCT(description VARCHAR,
             quantity DOUBLE, classification STRUCT(id VARCHAR),
             additionalClassifications STRUCT(id VARCHAR)[])[])[]',
    parties: 'STRUCT(id VARCHAR, address STRUCT(region VARCHAR))[]'
}"""

_QUERY = f"""
with process as (
    select ocid, buyer, awards, parties, try_cast(left("date", 10) as date) as released_on
    from read_json($files, format = 'newline_delimited', columns = {_COLUMNS},
                   ignore_errors = true, maximum_object_size = 67108864)
    where ocid is not null and buyer.name is not null
), award as (
    select ocid, split_part(buyer.id, '-', 3) as ruc, trim(buyer.name) as buyer, released_on,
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
       trim(item.description) as description, item.quantity as units
from item
where coalesce(status, 'active') in ('active', 'pending')
  and (item.classification.id is null or item.classification.id like '352%'
       or len(list_filter(item.additionalClassifications, lambda c: c.id like '352%')) > 0)
order by ocid, description, units
"""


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
    # Último contrato de cada entidad por cualquier producto farmacéutico, esté o no en la lista.
    last_seen: dict[str, date] = field(default_factory=dict)
    # Entidades de salud que no están en el catálogo: RUC → (nombre, provincia).
    new_hospitals: dict[str, tuple[str, str]] = field(default_factory=dict)
    counts: Counter = field(default_factory=Counter)


def process_of(ocid: str) -> str:
    """ "ocds-5wno2w-CE-20250002777762-87497" → "CE-20250002777762"."""
    return re.sub(r"^ocds-[^-]+-|-\d+$", "", ocid)


def read(
    files: list[Path],
    medicines: MedicineMatcher,
    hospitals: HospitalMatcher,
    first_day: date = date(2015, 1, 1),
) -> Reading:
    reading = Reading()
    names: dict[str, tuple[date, str, str]] = {}
    with duckdb.connect() as db:
        db.execute("set preserve_insertion_order = false")
        rows = db.execute(_QUERY, {"files": [str(f) for f in files]})
        while batch := rows.fetchmany(50_000):
            for ocid, ruc, buyer, region, bought_on, released_on, codes, description, units in batch:
                reading.counts["items"] += 1
                if not is_health_buyer(buyer):
                    reading.counts["not_health"] += 1
                    continue
                if bought_on is None or bought_on < first_day or (released_on and bought_on > released_on):
                    reading.counts["bad_date"] += 1
                    continue
                if not units or units <= 0:
                    reading.counts["no_quantity"] += 1
                    continue
                province = slug(region or "").removesuffix("-de-los-tsachilas")
                hospital = hospitals.match(buyer, province or None)
                if hospital is None:
                    # Una entidad cambia de nombre con los años; su RUC no. Vale el nombre más nuevo.
                    hospital = ruc if ruc and ruc.isdigit() else slug(buyer)[:80].strip("-")
                    seen = names.setdefault(hospital, (date.min, buyer, province))
                    names[hospital] = max(seen, (released_on or date.min, buyer, province))
                reading.last_seen[hospital] = max(bought_on, reading.last_seen.get(hospital, date.min))
                medicine, bucket, count = medicines.match(codes, description), reading.purchases, "kept"
                if medicine is None:
                    medicine, bucket, count = (
                        medicines.generic(description),
                        reading.unclear,
                        "which_strength",
                    )
                if medicine is None:
                    reading.counts["not_in_the_list"] += 1
                    continue
                reading.counts[count] += 1
                bucket.append(Purchase(hospital, medicine, bought_on, float(units), process_of(ocid)))
    reading.new_hospitals = {key: (name, province) for key, (_, name, province) in names.items()}
    return reading
