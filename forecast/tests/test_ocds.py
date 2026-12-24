from datetime import date

import pytest

from botica.names import HospitalMatcher, MedicineMatcher
from botica.ocds import read


@pytest.fixture
def load(medicines, hospitals, write_lines):
    def run(*lines):
        return read([write_lines(*lines)], MedicineMatcher(medicines), HospitalMatcher(hospitals))

    return run


def test_a_purchase(load, process):
    (purchase,) = load(process()).purchases
    assert purchase.hospital == "vicente-corral-moscoso"
    assert purchase.medicine == "losartan-solido-oral-50-mg"
    assert purchase.bought_on == date(2026, 3, 1)
    assert purchase.units == 1000


def test_broken_lines_do_not_stop_the_reading(load, process):
    got = load("{esto no es json", process(), '{"ocid": "x"}', "")
    assert len(got.purchases) == 1


def test_what_is_left_out_is_counted(load, process):
    got = load(
        process(ocid="1", buyer="GAD MUNICIPAL DE CUENCA"),
        process(ocid="2", awarded="2027-01-01T00:00:00-05:00"),
        process(ocid="3", awarded="2001-01-01T00:00:00-05:00"),
        process(ocid="4", quantity=0),
        process(ocid="5", cpc="352600000", description="Medicina sin nombre"),
        process(ocid="6"),
    )
    assert len(got.purchases) == 1
    assert dict(got.counts) == {
        "items": 6,
        "not_health": 1,
        "bad_date": 2,
        "no_quantity": 1,
        "not_a_medicine": 1,
        "kept": 1,
    }


def test_cancelled_and_repeated(load, process):
    got = load(process(ocid="1", status="cancelled"), process(ocid="2"), process(ocid="2"))
    assert len(got.purchases) == 1


def test_award_without_a_date_uses_the_release(load, process):
    (purchase,) = load(process(awarded=None)).purchases
    assert purchase.bought_on == date(2026, 3, 10)


def test_new_hospitals_keep_their_province(load, process):
    got = load(process(buyer="HOSPITAL BASICO DE PRUEBA", region="SANTO DOMINGO DE LOS TSACHILAS"))
    ((key, value),) = got.new_hospitals.items()
    assert key.startswith("hospital-basico-de-prueba")
    assert value == ("HOSPITAL BASICO DE PRUEBA", "santo-domingo")
