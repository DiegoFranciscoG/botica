import json
from datetime import date, timedelta
from pathlib import Path

import pytest

import ejemplo
from botica.names import read_hospitals, read_medicines, read_other_names

CATALOGS = Path(__file__).parents[2] / "catalogs"


@pytest.fixture(scope="session")
def catalogs() -> Path:
    return CATALOGS


@pytest.fixture(scope="session")
def medicines():
    return read_medicines(CATALOGS / "medicines.csv")


@pytest.fixture(scope="session")
def other_names():
    return read_other_names(CATALOGS / "other_names.csv")


@pytest.fixture(scope="session")
def hospitals():
    return read_hospitals(CATALOGS / "hospitals.csv")


@pytest.fixture(scope="session")
def sample_file(tmp_path_factory, medicines) -> Path:
    return ejemplo.write(ejemplo.generate(medicines), tmp_path_factory.mktemp("muestra") / "m.jsonl.gz")


@pytest.fixture
def process(medicines):
    """Un proceso OCDS mínimo; cada prueba cambia lo que le interesa."""
    losartan = next(m for m in medicines if m.id == "losartan-solido-oral-50-mg")

    def make(
        ocid="ocds-1",
        buyer="HOSPITAL VICENTE CORRAL MOSCOSO",
        released="2026-03-10T10:00:00-05:00",
        awarded="2026-03-01T10:00:00-05:00",
        cpc=losartan.cpcs[0],
        description="Losartán, Sólido oral, 50 mg, Caja x blíster/ristra",
        quantity=1000,
        status="active",
        region="AZUAY",
        ruc="0160000000001",
    ) -> dict:
        buyer_id = f"EC-RUC-{ruc}-123"
        return {
            "ocid": ocid,
            "date": released,
            "buyer": {"id": buyer_id, "name": buyer},
            "parties": [{"id": buyer_id, "address": {"region": region}}],
            "awards": [
                {
                    "id": "1",
                    "date": awarded,
                    "status": status,
                    "items": [
                        {
                            "id": "7",
                            "description": description,
                            "quantity": quantity,
                            "classification": {"id": cpc},
                        }
                    ],
                }
            ],
        }

    return make


@pytest.fixture
def write_lines(tmp_path):
    def write(*lines) -> Path:
        path = tmp_path / "compras.jsonl"
        text = "\n".join(x if isinstance(x, str) else json.dumps(x, ensure_ascii=False) for x in lines)
        path.write_text(text + "\n", encoding="utf-8")
        return path

    return write


@pytest.fixture
def days():
    def make(start: str, *gaps: int) -> list[date]:
        out = [date.fromisoformat(start)]
        for gap in gaps:
            out.append(out[-1] + timedelta(days=gap))
        return out

    return make
