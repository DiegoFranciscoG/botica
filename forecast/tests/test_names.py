import pytest

from botica.names import (
    HospitalMatcher,
    Medicine,
    MedicineMatcher,
    is_health_buyer,
    network_of,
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
        ("DIRECCION NACIONAL DE ATENCION INTEGRAL EN SALUD PLANTA CENTRAL", True),
        ("DIRECCION DE SANIDAD DE LA ARMADA", True),
        ("EMPRESA PUBLICA DE ABASTECIMIENTO, INFRAESTRUCTURA Y LOGISTICA EN SALUD AIL E.P.", True),
        ("PUESTO DE SALUD CHUNCHI", True),
        ("JEFATURA ZONAL DE POLICIA MONTADA QUITO", False),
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
    assert title("CENTRO DE SALUD A AMAGUAÑA") == "Centro de Salud A Amaguaña"
    assert title("HOSPITAL BASICO DE EL CARMEN") == "Hospital Básico de El Carmen"
    assert title("DISTRITO DE LOS ESTEROS") == "Distrito de Los Esteros"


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


NPH = "insulina-humana-nph-accion-intermedia-liquido-parenteral-100-ui-ml"
FAST = "insulina-humana-accion-rapida-liquido-parenteral-100-ui-ml"


@pytest.mark.parametrize(
    ("text", "expected"),
    [
        (
            "ADQUISICIÓN DEL MEDICAMENTO ALTEPLASA SÓLIDO PARENTERAL 50 MG PARA EL HOSPITAL GENERAL AMBATO",
            ["alteplasa-solido-parenteral-50-mg"],
        ),
        (
            "ADQUISICION DEL MEDICAMENTO CLORURO DE SODIO LÍQUIDO PARENTERAL 0.9por ciento X 500 ML",
            ["cloruro-de-sodio-liquido-parenteral-0-9-por-ciento"],
        ),
        (
            "ADQUISICIÓN DE MEDICAMENTO NO CATALOGADO: MEROPENEM 1G SOLIDO PARENTERAL",
            ["meropenem-solido-parenteral-1-000-mg"],
        ),
        (
            "“ADQUISICIÓN DE INSULINA DE ACCIÓN INTERMEDIA E INSULINA DE ACCIÓN RÁPIDA PARA EL HOSPITAL”",
            [NPH, FAST],
        ),
        (
            "ADQUISICION DE INSULINA GLARGINA LIQUIDO PARENTERAL 100 UI x 10 ML PARA EL HOSPITAL DEL DIA",
            ["insulina-glargina-liquido-parenteral-100-ui-ml"],
        ),
        ("GRUPO H PREPARADOS HORMONALES SISTÉMICOS, EXCLUYE HORMONAS SEXUALES E INSULINA NPH PARA EL", []),
        ("ADQUISICIÓN DE MEDICAMENTOS DEL GRUPO A (INSULINAS) (METABOLISMO Y TRACTO ALIMENTARIO)", []),
        ("ACCESORIOS PARA BOMBAS DE INSULINA DEL HOSPITAL GENERAL PORTOVIEJO", []),
    ],
)
def test_what_an_auction_says_it_buys(medicines, other_names, text, expected):
    """Descripciones reales de subastas, que traen la medicina en medio de una frase."""
    found = MedicineMatcher(medicines, other_names).find(text)
    assert [m.medicine for m in found] == expected


def test_a_combination_is_another_medicine():
    losartan = Medicine("a", "Losartán", "Sólido oral", "50 mg", ("1",))
    matcher = MedicineMatcher([losartan])
    assert matcher.match(None, "LOSARTAN + HIDROCLOROTIAZIDA 50 MG") is None
    assert matcher.find("HIDROCLOROTIAZIDA + LOSARTAN 50 MG") == []


def test_a_strength_outside_the_list_is_not_a_guess():
    losartan = Medicine("a", "Losartán", "Sólido oral", "50 mg", ("1",))
    (mention,) = MedicineMatcher([losartan]).find("COMPRA DE LOSARTAN 100 MG")
    assert mention.medicine is None and mention.generic is None and mention.first


def test_a_short_name_covers_every_medicine_that_starts_like_it(medicines):
    """La lista tiene dos insulinas humanas: "insulina humana" a secas no dice cuál."""
    matcher = MedicineMatcher(medicines)
    (mention,) = matcher.find("INSULINA HUMANA 100 UI/ML")
    assert mention.medicine is None
    assert matcher.match(None, "ADRENALINA 1 MG/ML") == matcher.match(None, "EPINEFRINA 1 MG/ML") is not None


def test_thousands_and_grams(medicines):
    matcher = MedicineMatcher(medicines)
    for text in ("MEROPENEM 1 000 MG", "MEROPENEM 1.000 MG", "MEROPENEM 1G", "MEROPENEM 1000MG"):
        assert matcher.match(None, text) == "meropenem-solido-parenteral-1-000-mg", text


def test_two_hospitals_with_the_same_name(hospitals):
    """En Latacunga hay dos "Hospital General": el del Ministerio y el del IESS."""
    matcher = HospitalMatcher(hospitals)
    assert matcher.match("HOSPITAL GENERAL LATACUNGA", "cotopaxi", "0560005770001") == "general-latacunga"
    assert matcher.match("HOSPITAL GENERAL LATACUNGA", "cotopaxi", "0560012550001") is None
    assert matcher.match("HOSPITAL DOCENTE DE AMBATO", "tungurahua") == "docente-ambato"
    assert matcher.match("HOSPITAL GENERAL - AMBATO", "tungurahua") is None


def test_the_network_only_when_the_name_says_it():
    assert network_of("DIRECCION DISTRITAL 11D06- CALVAS-SALUD") == "MSP"
    assert network_of("MINISTERIO DE SALUD PUBLICA MATRIZ") == "MSP"
    assert network_of("CENTRO DE SALUD B QUININDE") == ""
    assert network_of("HOSPITAL GENERAL MACHALA") == ""
    assert network_of("DIRECCION DE SANIDAD DE LA ARMADA") == "Armada"
    police = "DIRECCION NACIONAL DE ATENCION INTEGRAL EN SALUD PLANTA CENTRAL"
    assert network_of(police) == "Policía Nacional"
    assert network_of("HOSPITAL GENERAL LATACUNGA", "0560012550001") == "IESS"
