import pytest

from botica.names import (
    HospitalMatcher,
    Medicine,
    MedicineMatcher,
    is_health_buyer,
    parse_official,
    plain,
    title,
)


@pytest.mark.parametrize(
    ("text", "expected"),
    [
        (
            "Losartán, Sólido oral, 50 mg, Caja x blíster/ristra",
            ("Losartán", "Sólido oral", "50 mg"),
        ),
        (
            "Salbutamol, Líquido para inhalación, 0,1 mg/dosis, Frasco",
            ("Salbutamol", "Líquido para inhalación", "0,1 mg/dosis"),
        ),
        (
            "Clindamicina, Sólido vaginal, 100 mg",
            ("Clindamicina", "Sólido vaginal", "100 mg"),
        ),
    ],
)
def test_official_descriptions(text, expected):
    assert parse_official(text) == expected


def test_description_without_a_form_is_not_a_medicine():
    assert parse_official("Papel bond A4 de 75 g") is None


def test_every_medicine_in_the_catalog_is_complete(medicines):
    assert len(medicines) > 700
    assert len({m.id for m in medicines}) == len(medicines)
    codes = [c for m in medicines for c in m.cpcs]
    assert len(set(codes)) == len(codes)
    assert not [m.id for m in medicines if not m.strength or m.form.endswith("para")]


def test_code_wins_over_text(medicines):
    matcher = MedicineMatcher(medicines)
    losartan = next(m for m in medicines if m.id == "losartan-solido-oral-50-mg")
    assert matcher.match(losartan.cpcs[0], "cualquier cosa") == losartan.id


def test_free_text_counts_only_when_it_points_to_one_medicine():
    tablet = Medicine("a", "Paracetamol", "Sólido oral", "500 mg", ("1",))
    other = Medicine("b", "Paracetamol", "Líquido oral", "500 mg", ("2",))
    losartan = Medicine("c", "Losartán", "Sólido oral", "50 mg", ("3",))
    matcher = MedicineMatcher([tablet, other, losartan])
    assert matcher.match(None, "LOSARTAN 50MG TABLETA") == "c"
    assert matcher.match(None, "PARACETAMOL 500 MG") is None
    assert matcher.match(None, "LOSARTAN 100 MG") is None
    assert matcher.match(None, "LOSARTAN") == "c"
    assert matcher.match(None, "PARACETAMOL") is None
    assert matcher.match(None, None) is None


def test_hospital_aliases(hospitals):
    matcher = HospitalMatcher(hospitals)
    for h in hospitals:
        assert matcher.match(h.name, h.province) == h.id, h.name


def test_unknown_hospital(hospitals):
    assert HospitalMatcher(hospitals).match("HOSPITAL QUE NO ESTÁ", "azuay") is None


@pytest.mark.parametrize(
    ("name", "expected"),
    [
        ("HOSPITAL GENERAL DOCENTE AMBATO", True),
        ("DIRECCION DISTRITAL 01D01 CUENCA NORTE SALUD", True),
        ("CENTRO DE SALUD B - CAYAMBE", True),
        ("DIRECION DISTRITAL 01D08 - SIGSIG - SALUD", True),
        ("IESS SEGURO DE SALUD CENTRO A.A. TULCAN", True),
        ("CONSEJO PROVINCIAL DE MANABÍ", False),
        ("CORPORACION ELECTRICA DEL ECUADOR CELEC EP", False),
        ("GAD MUNICIPAL DE CUENCA", False),
        ("HOSPITAL VETERINARIO MUNICIPAL", False),
        ("EMPRESA ELECTRICA", False),
    ],
)
def test_who_buys_for_patients(name, expected):
    assert is_health_buyer(name) is expected


def test_words():
    assert plain("  Ácido fólico, 5 mg ") == "ACIDO FOLICO 5 MG"
    assert title("HOSPITAL DE MUESTRA CAPULÍ") == "Hospital de Muestra Capulí"
    assert title("DIRECCION DISTRITAL 11D06- CALVAS-SALUD") == "Dirección Distrital 11D06 Calvas Salud"
    assert title("CENTRO DE SALUD B - IESS EL TENA") == "Centro de Salud B IESS El Tena"
    assert title("HOSPITAL GENERAL II DE LIBERTAD") == "Hospital General II de Libertad"
    assert title("HOSPITAL GENERAL LOS CEIBOS") == "Hospital General Los Ceibos"
    assert title("DISTRITO DE SALUD DE LA TRONCAL") == "Distrito de Salud de La Troncal"
    assert title("HOSPITAL DE LA COSTA") == "Hospital de la Costa"


def test_names_from_real_orders(medicines, other_names):
    """Así llegan escritas en las órdenes del catálogo electrónico, de 2015 a 2025."""
    matcher = MedicineMatcher(medicines, other_names)
    nph = "insulina-humana-nph-accion-intermedia-liquido-parenteral-100-ui-ml"
    fast = "insulina-humana-accion-rapida-liquido-parenteral-100-ui-ml"
    assert matcher.match(None, "Insulina de acción intermedia (NPH)") == nph
    assert matcher.match(None, "Insulina humana NPH (acción intermedia)") == nph
    assert matcher.match(None, "Insulina de acción rápida") == fast
    glargine = "Insulina glargina, Líquido parenteral, 100 UI/mL, Caja x vial(es) x 10 mL"
    assert matcher.match(None, glargine) == "insulina-glargina-liquido-parenteral-100-ui-ml"
    # La orden dice solo "Quetiapina": hay cuatro concentraciones y el código, con punto, decide.
    assert matcher.match([None, "35260.367686"], "Quetiapina") == "quetiapina-solido-oral-200-mg"
    assert matcher.match(None, "Quetiapina") is None and matcher.generic("Quetiapina") == "quetiapina"


@pytest.mark.parametrize(
    ("buyer", "province", "hospital"),
    [
        ("HOSPITAL GENERALPROVINCIAL LUIS G DAVILA", "carchi", "luis-gabriel-davila"),
        ("HOSPITAL DR. GUSTAVO DOMINGUEZ Z.", "santo-domingo", "gustavo-dominguez"),
        ("HOSPITAL PROVINCIAL DR VERDI CEVALLOS PORTOVIEJO (MANABI)", "manabi", "verdi-cevallos-balda"),
        ("HOSPITAL DE ESPECIALIDADES - TEODORO MALDONADO CARBO", "guayas", "teodoro-maldonado-carbo"),
        ('HOSPITAL "CARLOS ANDRADE MARÍN" - IESS', "pichincha", "carlos-andrade-marin"),
        ("HOSPITAL GUAYAQUIL ABEL GILBERT PONTON", "guayas", "abel-gilbert-ponton"),
        ("HOSPITAL PROVINCIAL GENERAL ISIDRO AYORA", "loja", "isidro-ayora-loja"),
        ("HOSPITAL GÍNECO OBSTÉTRICO ISIDRO AYORA", "pichincha", "isidro-ayora-quito"),
        ("HOSPITAL SAN VICENTE DE PAUL", "el-oro", None),
        ("HOSPITAL GENERAL MACHALA", "el-oro", None),
    ],
)
def test_buyers_from_real_orders(hospitals, buyer, province, hospital):
    assert HospitalMatcher(hospitals).match(buyer, province) == hospital
