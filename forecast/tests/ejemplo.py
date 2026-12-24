"""Compras inventadas, con el formato y los defectos de los datos del SERCOP.

Viven solo aquí, con las pruebas: ni la página ni la imagen de Docker las llevan. Los hospitales se
llaman "de Muestra" y no existen, para no atribuirle a uno real nada inventado.

    python forecast/tests/ejemplo.py CARPETA    arma un boletín de prueba para las pruebas en navegador
"""

import gzip
import json
import math
import random
import sys
import tempfile
from datetime import date, timedelta
from pathlib import Path

from botica import bulletin
from botica.names import Medicine, read_medicines

FIRST = date(2017, 1, 1)
LAST = date(2026, 11, 8)
FRUITS = (
    "Achotillo Aguaymanto Arazá Babaco Borojó Cacao Caimito Capulí Chamburo Chirimoya Copal Granadilla "
    "Guaba Guanábana Guayaba Guayusa Higo Joyapa Limoncillo Mamey Membrillo Mora Morete Mortiño "
    "Naranjilla Oca Ovo Pechiche Pepino Pitahaya Reina Sapote Tamarindo Taxo Tocte Tuna Ungurahua Uvilla "
    "Zapallo Zambo"
).split()
REGIONS = (
    "AZUAY BOLIVAR CAÑAR CARCHI CHIMBORAZO COTOPAXI EL_ORO ESMERALDAS GUAYAS IMBABURA LOJA LOS_RIOS "
    "MANABI MORONA_SANTIAGO NAPO ORELLANA PASTAZA PICHINCHA SANTA_ELENA SUCUMBIOS TUNGURAHUA"
).split()
COMMON = (
    "losartan-solido-oral-50-mg metformina-solido-oral-500-mg metformina-solido-oral-850-mg "
    "enalapril-solido-oral-10-mg paracetamol-solido-oral-500-mg paracetamol-liquido-parenteral-10-mg-ml "
    "omeprazol-solido-oral-20-mg amoxicilina-solido-oral-500-mg "
    "salbutamol-liquido-para-inhalacion-0-1-mg-dosis furosemida-solido-oral-40-mg "
    "levotiroxina-sodica-solido-oral-50-mcg-0-05-mg gabapentina-solido-oral-300-mg "
    "clopidogrel-solido-oral-75-mg insulina-humana-nph-accion-intermedia-liquido-parenteral-100-ui-ml "
    "carbamazepina-solido-oral-200-mg espironolactona-solido-oral-25-mg prednisona-solido-oral-5-mg "
    "loratadina-solido-oral-10-mg"
).split()


def sample_medicines(medicines: list[Medicine], total: int = 60) -> list[Medicine]:
    known = {m.id: m for m in medicines}
    chosen = [known[i] for i in COMMON if i in known]
    rest = [m for m in medicines if m.id not in COMMON and m.form.startswith("Sólido oral")]
    return chosen + rest[:: max(1, len(rest) // (total - len(chosen)))][: total - len(chosen)]


def generate(medicines: list[Medicine], seed: int = 7, signal: bool = True) -> list[dict | str]:
    """Procesos con forma de OCDS. Con `signal=False` los atrasos son puro azar."""
    rng = random.Random(seed)
    chosen = sample_medicines(medicines)
    hospitals = [
        (
            f"HOSPITAL DE MUESTRA {name.upper()}",
            f"{i % 24 + 1:02d}6{i:07d}001",
            REGIONS[i % len(REGIONS)].replace("_", " "),
        )
        for i, name in enumerate(FRUITS)
    ]
    slow = {h[0]: rng.betavariate(0.5, 0.8) if signal else 0.4 for h in hospitals}
    scarce = {m.id: rng.betavariate(0.5, 0.8) if signal else 0.4 for m in chosen}
    lines: list[dict | str] = []
    for buyer in hospitals:
        for medicine in chosen:
            if rng.random() > 0.6:
                continue
            every = rng.uniform(150, 420)
            day = FIRST + timedelta(days=rng.randrange(int(every)))
            usual = 10 ** rng.uniform(2.5, 4.5)
            while day <= LAST:
                share = rng.uniform(0.5, 1.5)
                lines.append(_process(rng, len(lines), buyer, medicine, day, round(usual * share)))
                wait = every * (0.4 + 0.6 * share)
                risk = 0.6 * slow[buyer[0]] + 0.6 * scarce[medicine.id]
                if signal and (day + timedelta(days=wait)).month in (12, 1, 2):
                    risk += 0.12
                if rng.random() < risk:
                    wait += rng.expovariate(1 / 260)
                day += timedelta(days=max(20, wait * math.exp(rng.gauss(0, 0.12))))
    return _with_defects(rng, lines)


def _process(
    rng: random.Random,
    n: int,
    buyer: tuple[str, str, str],
    medicine: Medicine,
    day: date,
    units: int,
) -> dict:
    name, ruc, region = buyer
    code = f"SIE-MUESTRA-{day.year}-{n:05d}"
    buyer_id = f"EC-RUC-{ruc}-{rng.randrange(1000, 99999)}"
    full = f"{medicine.name}, {medicine.form}, {medicine.strength}, Caja x blíster/ristra"
    item = {
        "id": f"{rng.randrange(1, 60)}-DS-SO",
        "unit": {"id": "436", "name": "Unidad", "scheme": "SERCOP"},
        "quantity": units,
        # En catálogo electrónico la descripción llega solo con el nombre; el código dice el resto.
        "description": medicine.name if rng.random() < 0.6 else full,
        "classification": {"id": medicine.cpcs[0], "scheme": "CPC", "description": full},
    }
    release = min(day + timedelta(days=rng.randrange(20, 200)), LAST)
    release = max(release, day)
    return {
        "ocid": f"ocds-5wno2w-{code}-{n}",
        "id": f"ocds-5wno2w-{code}-{n}-{release}",
        "date": f"{release}T08:08:12-05:00",
        "tag": ["compiled"],
        "buyer": {"id": buyer_id, "name": name},
        "tender": {"procurementMethodDetails": "Subasta Inversa Electrónica", "status": "complete"},
        "awards": [
            {
                "id": f"{n}-{code}",
                "date": f"{day}T17:29:51-05:00",
                "status": "active",
                "items": [item],
            }
        ],
        "parties": [{"id": buyer_id, "name": name, "roles": ["buyer"], "address": {"region": region}}],
    }


def _with_defects(rng: random.Random, lines: list[dict]) -> list[dict | str]:
    """Repite ítems, adelanta fechas, mezcla compradores que no son de salud y rompe líneas."""
    out: list[dict | str] = []
    for i, line in enumerate(lines):
        out.append(line)
        if i % 25 == 0:
            # Sin código y con el nombre a secas: no se sabe de qué concentración habla.
            item = line["awards"][0]["items"][0]
            item |= {
                "classification": None,
                "description": item["classification"]["description"].split(",")[0],
            }
        lot = rng.random()
        if lot < 0.01:
            line["awards"][0]["items"] *= 2
        elif lot < 0.015:
            out.append({**line, "ocid": line["ocid"] + "-F", "date": "2016-01-01T00:00:00-05:00"})
        elif lot < 0.02:
            out.append(
                {
                    **line,
                    "ocid": line["ocid"] + "-M",
                    "buyer": {**line["buyer"], "name": "GAD MUNICIPAL DE MUESTRA"},
                }
            )
        elif lot < 0.022:
            out.append('{"ocid": "ocds-5wno2w-ROTA", "date": ')
        elif lot < 0.024:
            out.append({**line, "ocid": line["ocid"] + "-N", "awards": None, "parties": None})
    return out


def write(lines: list[dict | str], target: Path) -> Path:
    target.parent.mkdir(parents=True, exist_ok=True)
    with gzip.open(target, "wt", encoding="utf-8", compresslevel=3) as f:
        for line in lines:
            f.write((line if isinstance(line, str) else json.dumps(line, ensure_ascii=False)) + "\n")
    return target


if __name__ == "__main__":
    catalogs = Path(__file__).parents[2] / "catalogs"
    with tempfile.TemporaryDirectory() as work:
        lines = write(generate(read_medicines(catalogs / "medicines.csv")), Path(work) / "m.jsonl.gz")
        bulletin.build([lines], catalogs, Path(sys.argv[1]), date(2026, 12, 24))
