import numpy as np
import pytest

import ejemplo
from botica import model
from botica.names import HospitalMatcher, MedicineMatcher
from botica.ocds import read
from botica.series import FEATURES, Panel, Series, quarter_cuts, stack


def history(path, medicines, hospitals) -> Panel:
    got = read([path], MedicineMatcher(medicines), HospitalMatcher(hospitals))
    s = Series(got.purchases)
    return stack([s.at(c) for c in quarter_cuts(s.first_day, s.last_day)])


def panel(ratio, y, cut="2024-03-31", hospitals=None) -> Panel:
    n = len(ratio)
    x = np.zeros((n, len(FEATURES)))
    x[:, FEATURES.index("ratio")] = ratio
    names = np.array(hospitals if hospitals is not None else ["h"] * n, dtype=object)
    cuts = np.full(n, np.datetime64(cut))
    return Panel(cuts, names, names, cuts, x, np.asarray(y, dtype=float))


def test_with_a_pattern_it_passes(sample_file, medicines, hospitals):
    report = model.backtest(history(sample_file, medicines, hospitals))
    assert report.published, report.reasons
    assert report.skill_low > 0
    assert report.brier_model < report.brier_rule
    assert report.calibration_error <= model.MAX_CALIBRATION_ERROR


def test_with_pure_chance_it_is_not_published(tmp_path, medicines, hospitals):
    """La puerta tiene que cerrarse cuando no hay nada que aprender."""
    path = ejemplo.write(ejemplo.generate(medicines, signal=False), tmp_path / "azar.jsonl.gz")
    report = model.backtest(history(path, medicines, hospitals))
    assert not report.published
    assert "No le gana con claridad a la regla simple." in report.reasons


def test_without_cases():
    empty = panel([], [])
    assert model.backtest(empty).reasons == ["No hay casos suficientes para probar."]
    few = panel([1.0] * 5, [1, 0, 1, 0, 1])
    assert "No hay historia suficiente" in model.backtest(few).reasons[0]


def test_rule_is_a_table_anyone_can_check():
    # 100 casos con atraso de 1,1 (la mitad sin compra) y 100 con atraso de 2,5 (todos sin compra).
    data = panel([1.1] * 100 + [2.5] * 100, [0, 1] * 50 + [1] * 100)
    rule = model.Rule().fit(data)
    low, high = rule.predict(panel([1.1, 2.5], [0, 0]))
    assert low == pytest.approx((50 + 10 * 0.75) / 110)
    assert high == pytest.approx((100 + 10 * 0.75) / 110)


def test_when_almost_everything_ends_the_same_it_says_nothing():
    """Pasó con las compras reales de insulina: desde 2022 casi nadie las repite por catálogo."""
    rng = np.random.default_rng(3)
    names = np.array([f"h{i % 40}" for i in range(500)], dtype=object)
    parts = []
    for cut in np.arange("2018-03", "2024-01", 3, dtype="datetime64[M]").astype("datetime64[D]"):
        ratio = rng.uniform(0.8, 4, 500)
        parts.append(panel(ratio, rng.random(500) < np.where(ratio > 1.2, 0.99, 0.9), str(cut), names))
    report = model.backtest(stack(parts))
    assert not report.published
    assert any("no agrega nada" in reason for reason in report.reasons)


def test_calibration_table():
    p = np.array([0.1, 0.1, 0.9, 1.0])
    y = np.array([0, 1, 1, 1])
    first, last = model.calibration_table(p, y)
    assert (first["cases"], first["said"], first["happened"]) == (2, 0.1, 0.5)
    assert (last["cases"], last["said"], last["happened"]) == (2, 0.95, 1.0)


def test_interval_draws_whole_hospitals():
    """Muchos casos de un solo hospital no son muchas pruebas: el intervalo se queda ancho."""
    rng = np.random.default_rng(1)
    y = rng.integers(0, 2, 2000).astype(float)
    good, base = np.where(y == 1, 0.6, 0.4), np.full(2000, 0.5)
    few = np.repeat(["a", "b"], 1000)
    good[few == "b"] = 0.5
    low, high = model.skill_interval(good, base, y, few)
    assert low == pytest.approx(0) and high > 0.3


def test_nothing_to_predict(sample_file, medicines, hospitals):
    data = history(sample_file, medicines, hospitals)
    fitted = model.Forecaster().fit(data.take(data.due))
    assert len(fitted.predict(data.take(np.zeros(len(data), dtype=bool)))) == 0
    p = fitted.predict(data)
    assert p.min() >= 0.01 and p.max() <= 0.99
