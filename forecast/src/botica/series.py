"""De compras sueltas a la pregunta que importa: ¿a este hospital le toca comprar y no ha comprado?

En una fecha de corte solo se mira lo que ya había pasado. Todas las columnas salen de compras con
fecha menor o igual al corte; la respuesta sale de los `HORIZON` días siguientes.
"""

from collections.abc import Iterable
from dataclasses import dataclass
from datetime import date, timedelta

import duckdb
import numpy as np

from .ocds import Purchase

HORIZON = 90
MERGE_DAYS = 30
LOOKBACK_DAYS = 900
DUE_RATIO = 0.75
PRIOR_WEIGHT = 2.0

FEATURES = (
    "ratio",
    "elapsed",
    "every",
    "purchases",
    "irregularity",
    "quantity_ratio",
    "medicine_pace",
    "medicine_hospitals",
    "hospital_pace",
    "hospital_overdue",
    "medicine_overdue",
    "hospital_delay",
    "medicine_delay",
    "month_sin",
    "month_cos",
)

_SCHEMA = """
create table raw (hospital varchar, medicine varchar, bought_on date, units double);
"""

# Compras del mismo hospital y medicina a menos de MERGE_DAYS días son una sola compra partida.
_EVENTS = f"""
create table piece as
with marked as (
    select *, coalesce(bought_on - lag(bought_on) over w > {MERGE_DAYS}, true) as starts
    from raw window w as (partition by hospital, medicine order by bought_on, units)
)
select hospital, medicine, bought_on, units,
       sum(starts::int) over (partition by hospital, medicine order by bought_on, units
                              rows unbounded preceding) as n
from marked;
create table event as
select hospital, medicine, min(bought_on) as bought_on, sum(units) as units
from piece group by hospital, medicine, n
"""

_PANEL = f"""
with known as (
    -- De una compra partida solo cuentan los pedazos anteriores al corte.
    select hospital, medicine, min(bought_on) as bought_on, sum(units) as units
    from piece where bought_on <= $cut group by hospital, medicine, n
), past as (
    select *, bought_on - lag(bought_on) over w as gap, row_number() over (
               partition by hospital, medicine order by bought_on desc) as back
    from known
    window w as (partition by hospital, medicine order by bought_on)
), overall as (
    select coalesce(median(gap), 365) as every from past where gap is not null
), medicine as (
    select medicine,
           (coalesce(sum(gap), 0) + 5 * any_value(o.every)) / (count(gap) + 5) as every,
           count(distinct hospital) filter (where bought_on > $cut - 365) as hospitals,
           count(*) filter (where bought_on > $cut - 180) as recent,
           count(*) filter (where bought_on > $cut - 900) as total
    from past, overall o group by medicine
), hospital as (
    select hospital, count(*) filter (where bought_on > $cut - 180) as recent,
           count(*) filter (where bought_on > $cut - 900) as total
    from past group by hospital
), pair as (
    select hospital, medicine, max(bought_on) as last_on, count(*) as purchases,
           sum(gap) as gaps, count(gap) as n_gaps, stddev_pop(gap) as spread, avg(gap) as mean_gap,
           max(units) filter (where back = 1) as last_units, median(units) as usual_units
    from past group by hospital, medicine
), built as (
    select p.hospital, p.medicine, p.last_on, p.purchases,
           ($cut - p.last_on)::double as elapsed,
           (coalesce(p.gaps, 0) + {PRIOR_WEIGHT} * m.every) / (p.n_gaps + {PRIOR_WEIGHT}) as every,
           coalesce(p.spread / nullif(p.mean_gap, 0), 0.6) as irregularity,
           least(p.last_units / nullif(p.usual_units, 0), 5) as quantity_ratio,
           m.recent / greatest(m.total, 1)::double as medicine_pace,
           m.hospitals as medicine_hospitals,
           h.recent / greatest(h.total, 1)::double as hospital_pace,
           sin(2 * pi() * month($cut) / 12) as month_sin, cos(2 * pi() * month($cut) / 12) as month_cos
    from pair p join medicine m using (medicine) join hospital h using (hospital)
    where $cut - p.last_on <= {LOOKBACK_DAYS}
), delay as (
    -- Cuánto duraron los intervalos ya cerrados frente a lo normal de cada medicina.
    select hospital, medicine, least(gap / m.every, 4) as stretch
    from past join medicine m using (medicine) where gap is not null and bought_on > $cut - 900
), rated as (
    select b.*, elapsed / every as ratio, (elapsed > every)::int as overdue from built b
), around as (
    -- Cómo van el resto de medicinas del hospital y el resto de hospitales con esa medicina.
    select *, count(*) over h as in_hospital, count(*) over m as in_medicine,
           sum(overdue) over h as late_in_hospital, sum(overdue) over m as late_in_medicine
    from rated window h as (partition by hospital), m as (partition by medicine)
), answered as (
    select b.* exclude (in_hospital, in_medicine, late_in_hospital, late_in_medicine),
           (late_in_hospital - overdue) / nullif(in_hospital - 1, 0)::double as hospital_overdue,
           (late_in_medicine - overdue) / nullif(in_medicine - 1, 0)::double as medicine_overdue,
           dh.stretch as hospital_delay, dm.stretch as medicine_delay,
           not exists (select 1 from event e where e.hospital = b.hospital and e.medicine = b.medicine
                       and e.bought_on > $cut and e.bought_on <= $cut + {HORIZON}) as still_missing
    from around b
    left join (select hospital, avg(stretch) as stretch from delay group by hospital) dh using (hospital)
    left join (select medicine, avg(stretch) as stretch from delay group by medicine) dm using (medicine)
)
select * from answered order by hospital, medicine
"""


@dataclass
class Panel:
    """Una fila por hospital, medicina y corte. `y` solo existe si el horizonte ya pasó."""

    cuts: np.ndarray
    hospitals: np.ndarray
    medicines: np.ndarray
    last_on: np.ndarray
    x: np.ndarray
    y: np.ndarray

    def __len__(self) -> int:
        return len(self.cuts)

    def take(self, mask: np.ndarray) -> "Panel":
        return Panel(
            *(getattr(self, k)[mask] for k in ("cuts", "hospitals", "medicines", "last_on", "x", "y"))
        )

    def column(self, name: str) -> np.ndarray:
        return self.x[:, FEATURES.index(name)]

    @property
    def due(self) -> np.ndarray:
        """Casos en los que ya toca o casi toca volver a comprar."""
        return self.column("ratio") >= DUE_RATIO


class Series:
    def __init__(self, purchases: list[Purchase]):
        self._db = duckdb.connect()
        self._db.execute(_SCHEMA)
        columns = {
            "hospital": np.array([p.hospital for p in purchases], dtype=object),
            "medicine": np.array([p.medicine for p in purchases], dtype=object),
            "bought_on": np.array([p.bought_on for p in purchases], dtype="datetime64[D]").astype(
                "datetime64[us]"
            ),
            "units": np.array([p.units for p in purchases], dtype=float),
        }
        if purchases:
            self._db.register("incoming", columns)
            self._db.execute(
                "insert into raw select hospital, medicine, bought_on::date, units from incoming"
            )
        self._db.execute(_EVENTS)
        first, last = self._db.execute("select min(bought_on), max(bought_on) from event").fetchall()[0]
        self.first_day: date | None = first
        self.last_day: date | None = last

    def at(self, cut: date) -> Panel:
        got = self._db.execute(_PANEL, {"cut": cut}).fetchnumpy()
        x = np.column_stack([np.ma.filled(got[f].astype(float), np.nan) for f in FEATURES])
        n = len(x)
        return Panel(
            np.full(n, np.datetime64(cut, "D")),
            np.asarray(got["hospital"], dtype=object),
            np.asarray(got["medicine"], dtype=object),
            np.asarray(got["last_on"], dtype="datetime64[D]"),
            x,
            np.asarray(got["still_missing"], dtype=float),
        )

    def purchases_of(self) -> dict[tuple[str, str], list[date]]:
        rows = self._db.execute(
            "select hospital, medicine, list(bought_on order by bought_on) from event group by all"
        )
        return {(h, m): days for h, m, days in rows.fetchall()}


def quarter_cuts(first: date, last: date, gaps: Iterable[str] = ()) -> list[date]:
    """Fin de cada trimestre con al menos dos años de historia y el horizonte ya cumplido.

    Se saltan los trimestres con algún mes que la fuente no trae: ahí "no volvió a comprar" no es un
    hecho, y un cálculo entrenado con eso aprendería los huecos del archivo.
    """
    gaps = set(gaps)
    cuts, year, month = [], first.year + 2, 3
    while True:
        cut = date(year + month // 12, month % 12 + 1, 1) - timedelta(days=1)
        if cut + timedelta(days=HORIZON) > last:
            return cuts
        after = {(cut + timedelta(days=d)).isoformat()[:7] for d in range(1, HORIZON + 1)}
        if not after & gaps:
            cuts.append(cut)
        month += 3
        if month > 12:
            year, month = year + 1, 3


def stack(panels: list[Panel]) -> Panel:
    return Panel(
        *(
            np.concatenate([getattr(p, k) for p in panels])
            for k in ("cuts", "hospitals", "medicines", "last_on", "x", "y")
        )
    )
