"""Lee los procesos del SERCOP (OCDS, un JSON por línea) y saca las compras de medicinas.

Lo que se sabe de la fuente y se respeta aquí:
- El comprador es `EC-RUC-<ruc>-<secuencia>`; la secuencia cambia, el RUC no.
- Los `id` de `awards/items` se repiten, así que no sirven como clave.
- Hay adjudicaciones con fecha posterior a la publicación o imposibles: se descartan y se cuentan.
- `unit.value.amount` significa precio unitario o total del renglón según el procedimiento. Botica
  no usa precios, solo fechas y cantidades, para no arrastrar esa ambigüedad.
"""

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
             quantity DOUBLE, classification STRUCT(id VARCHAR))[])[]',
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
       item.classification.id as cpc, trim(item.description) as description, item.quantity as units
from item
where coalesce(status, 'active') in ('active', 'pending')
  and (item.classification.id like '352%' or item.classification.id is null)
order by ocid, cpc, description, units
"""


@dataclass(frozen=True)
class Purchase:
    hospital: str
    medicine: str
    bought_on: date
    units: float


@dataclass
class Reading:
    purchases: list[Purchase] = field(default_factory=list)
    # Compradores de salud que no están en el catálogo: id → (nombre, provincia).
    new_hospitals: dict[str, tuple[str, str]] = field(default_factory=dict)
    counts: Counter = field(default_factory=Counter)


def read(
    files: list[Path],
    medicines: MedicineMatcher,
    hospitals: HospitalMatcher,
    first_day: date = date(2015, 1, 1),
) -> Reading:
    reading = Reading()
    with duckdb.connect() as db:
        db.execute("set preserve_insertion_order = false")
        rows = db.execute(_QUERY, {"files": [str(f) for f in files]})
        while batch := rows.fetchmany(50_000):
            for _ocid, ruc, buyer, region, bought_on, released_on, cpc, description, units in batch:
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
                medicine = medicines.match(cpc, description)
                if medicine is None:
                    reading.counts["not_a_medicine"] += 1
                    continue
                province = slug(region or "").removesuffix("-de-los-tsachilas")
                hospital = hospitals.match(buyer, province or None)
                if hospital is None:
                    hospital = f"{slug(buyer)[:80].strip('-')}-{ruc[-6:-3]}"
                    reading.new_hospitals.setdefault(hospital, (buyer, province))
                reading.counts["kept"] += 1
                reading.purchases.append(Purchase(hospital, medicine, bought_on, float(units)))
    return reading
