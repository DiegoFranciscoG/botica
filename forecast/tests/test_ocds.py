from datetime import date

import pytest

from botica.names import HospitalMatcher, MedicineMatcher
from botica.ocds import missing_months, read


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
        process(ocid="5", cpc="3526074494", description="Medicina que no está en la lista"),
        process(ocid="6"),
        process(ocid="7", cpc="3526074494", description="Losartán"),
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


GROUP = {"cpc": "352600011", "description": "MEDICAMENTOS PARA USOS TERAPEUTICOS O PROFILACTICOS"}


def auction(process, subject, **changes):
    changes = {"ocid": "ocds-5wno2w-SIE-HVCM-2026-008-9", "quantity": 1} | GROUP | changes
    return process(**changes) | {"tender": {"description": subject}}


def test_an_auction_names_the_medicine_only_in_its_subject(load, process):
    """Desde 2024 el renglón dice "medicamentos para usos terapéuticos" y nada más."""
    got = load(auction(process, "ADQUISICIÓN DE TICAGRELOR SÓLIDO ORAL DE 90mg"))
    (purchase,) = got.purchases
    assert purchase.medicine == "ticagrelor-solido-oral-90-mg" and purchase.counted is None
    assert not got.unnamed


def test_an_auction_with_two_medicines_does_not_share_the_quantity(load, process):
    subject = "ADQUISICIÓN DE ENZALUTAMIDA SOLIDO ORAL 40MG Y OMEPRAZOL SOLIDO ORAL 20 MG"
    got = load(auction(process, subject, quantity=5000))
    assert {p.medicine for p in got.purchases} == {
        "enzalutamida-solido-oral-40-mg",
        "omeprazol-solido-oral-20-mg",
    }
    assert [p.counted for p in got.purchases] == [None, None]


def test_the_subject_completes_the_strength(load, process):
    """El renglón dice "Losartán" y el título de la orden, cuál."""
    listed = "Orden de compra para adquirir los siguientes productos: Losartán, Sólido oral, 50 mg, Caja"
    vague = {"cpc": "3525011263", "description": "Losartán", "quantity": 900}
    got = load(auction(process, listed, **vague))
    (purchase,) = got.purchases
    assert (purchase.medicine, purchase.counted) == ("losartan-solido-oral-50-mg", 900)
    both = "Losartán, Sólido oral, 50 mg; Losartán, Sólido oral, 100 mg"
    for subject in (both, "Compra de Omeprazol, Sólido oral, 20 mg", None):
        got = load(auction(process, subject, **vague))
        assert not got.purchases and got.unclear[0].medicine == "losartan"


@pytest.mark.parametrize(
    "text",
    [
        "VARIOS",
        "SISTEMA NERVIOSO",
        "AGENTES ANTINEOPLASICOS E INMUNOMODULADORES",
        "DE ACUERDO A ESPECIFICACIONES TECNICAS Y ESTUDIO DE MERCADO ANEXADOS",
        "ADQUISICIÓN DE MEDICAMENTOS POR EXTERNALIZACIÓN DE FARMACIAS",
    ],
)
def test_a_chapter_of_the_list_is_not_a_medicine(load, process, text):
    vague = {"cpc": "3526099999", "description": text}
    assert load(auction(process, "COMPRA ANUAL", **vague)).counts["unnamed"] == 1
    (purchase,) = load(auction(process, "ADQUISICION DE LOSARTAN 50 MG", **vague)).purchases
    assert purchase.medicine == "losartan-solido-oral-50-mg"


def test_an_auction_that_names_nothing_is_kept_apart(load, process):
    subject = "ADQUISICION DE MEDICAMENTOS DEL GRUPO A TRACTO ALIMENTARIO Y METABOLISMO"
    got = load(auction(process, subject))
    assert not got.purchases
    assert got.unnamed == {"vicente-corral-moscoso": {"SIE-HVCM-2026-008": date(2026, 3, 1)}}
    assert got.last_seen == {"vicente-corral-moscoso": date(2026, 3, 1)}


def test_supplies_and_office_goods_are_not_medicines(load, process):
    """Antes contaban como "último contrato de medicinas" y un hospital parecía seguir comprando."""
    chair = process(ocid="ocds-5wno2w-CE-2-9", cpc=None, description="SILLA DE ESPERA TRIPERSONAL")
    chair["awards"][0]["items"][0]["additionalClassifications"] = [{"id": "38112.00.1"}]
    fertilizer = process(ocid="ocds-5wno2w-CE-3-9", cpc=None, description="UREA")
    fertilizer["awards"][0]["items"][0]["additionalClassifications"] = [{"id": "34611.00.1"}]
    got = load(process(cpc="352901091", description="GUANTES DE EXAMEN"), chair, fertilizer)
    assert not got.last_seen and not got.purchases and not got.unclear
    assert got.counts["supplies"] == 1 and got.counts["not_a_medicine"] == 2


def test_months_the_source_does_not_have():
    orders = {f"2025-{m:02d}": 14_000 for m in range(1, 13)} | {"2026-01": 9_000, "2026-02": 700}
    del orders["2025-04"], orders["2025-05"]
    orders["2025-10"] = 3
    # Febrero viene a medias y no se juzga.
    assert missing_months(orders) == ["2025-04", "2025-05", "2025-10"]


def test_few_orders_prove_nothing():
    assert missing_months({"2025-01": 40, "2025-03": 35, "2025-06": 50}) == []
    assert missing_months({}) == [] and missing_months({"2025-01": 0}) == []


def test_what_was_not_placed_is_kept_to_learn_from(medicines, hospitals, write_lines, process):
    path = write_lines(
        process(ocid="1", cpc="3526074494", description="CALCIO CLORURO DIHIDRATO"),
        process(ocid="2", buyer="GAD MUNICIPAL DE CUENCA"),
        auction(process, "MEDICAMENTOS DEL GRUPO N"),
    )
    got = read([path], MedicineMatcher(medicines), HospitalMatcher(hospitals), recent=date(2026, 1, 1))
    assert got.unplaced == {
        "not_in_the_list": {"CALCIO CLORURO DIHIDRATO": 1},
        "not_health": {"GAD MUNICIPAL DE CUENCA": 1},
        "unnamed": {"MEDICAMENTOS DEL GRUPO N": 1},
    }
