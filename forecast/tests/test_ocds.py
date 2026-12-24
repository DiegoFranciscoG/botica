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
        process(ocid="7", cpc="352600000", description="Losartán"),
    )
    assert len(got.purchases) == 1
    assert dict(got.counts) == {
        "items": 7,
        "not_health": 1,
        "bad_date": 2,
        "no_quantity": 1,
        "not_in_the_list": 1,
        "which_strength": 1,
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
    assert got.new_hospitals == {"0160000000001": ("HOSPITAL BASICO DE PRUEBA", "santo-domingo")}


def test_a_place_that_changed_its_name_is_still_one(load, process):
    got = load(
        process(ocid="2", buyer="HOSPITAL BASICO NUEVO", released="2026-05-10T00:00:00-05:00"),
        process(ocid="1", buyer="AREA DE SALUD 4 HOSPITAL VIEJO"),
    )
    assert {p.hospital for p in got.purchases} == {"0160000000001"}
    assert got.new_hospitals["0160000000001"][0] == "HOSPITAL BASICO NUEVO"


def test_catalogue_orders(load, process):
    """Las órdenes de catálogo no traen fecha de adjudicación y su código oficial lleva un punto."""
    order = process(ocid="ocds-5wno2w-CE-20250002777762-87497", awarded=None, description="Quetiapina")
    order["awards"][0]["items"][0] |= {
        "classification": {"id": "352600000"},
        "additionalClassifications": [{"id": "35260.367686", "scheme": "CPC", "description": "Quetiapina"}],
    }
    (purchase,) = load(order).purchases
    assert purchase.medicine == "quetiapina-solido-oral-200-mg"
    assert purchase.bought_on == date(2026, 3, 10)
    assert purchase.process == "CE-20250002777762"
