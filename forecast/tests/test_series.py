from datetime import date, timedelta

import numpy as np
import pytest

from botica.ocds import Purchase
from botica.series import HORIZON, Series, quarter_cuts


def series(*rows):
    return Series([Purchase(h, m, d, float(u)) for h, m, d, u in rows])


def test_split_purchases_are_one(days):
    a, b, c = days("2025-01-01", 12, 200)
    events = series(("h", "m", a, 10), ("h", "m", b, 5), ("h", "m", c, 10)).purchases_of()
    assert events == {("h", "m"): [a, c]}


def test_two_purchases_the_same_day_are_one(days):
    (a,) = days("2025-01-01")
    assert series(("h", "m", a, 10), ("h", "m", a, 5)).purchases_of() == {("h", "m"): [a]}


def test_how_late(days):
    dates = days("2025-01-01", 100, 100, 100)
    panel = series(*(("h", "m", d, 10) for d in dates)).at(dates[-1] + timedelta(days=150))
    assert panel.column("every")[0] == pytest.approx(100)
    assert panel.column("ratio")[0] == pytest.approx(1.5)
    assert panel.column("purchases")[0] == 4
    assert panel.due[0]


def test_the_answer_is_what_happened_next(days):
    dates = days("2025-01-01", 100, 100, 100)
    s = series(*(("h", "m", d, 10) for d in dates))
    before_last = dates[-1] - timedelta(days=1)
    assert s.at(before_last).y[0] == 0
    assert s.at(dates[-1]).y[0] == 1
    assert s.at(dates[-1] - timedelta(days=HORIZON + 1)).y[0] == 1


def test_the_future_does_not_leak():
    """Agregar compras posteriores al corte cambia la respuesta, nunca las columnas."""
    rng = np.random.default_rng(3)
    start = date(2020, 1, 1)
    rows = [
        (f"h{rng.integers(6)}", f"m{rng.integers(5)}", start + timedelta(days=int(d)), int(u))
        for d, u in zip(rng.integers(0, 1500, 400), rng.integers(1, 90, 400), strict=True)
    ]
    cut = start + timedelta(days=1000)
    whole = series(*rows).at(cut)
    past = series(*(r for r in rows if r[2] <= cut)).at(cut)
    np.testing.assert_array_equal(whole.hospitals, past.hospitals)
    np.testing.assert_allclose(whole.x, past.x)
    assert not np.array_equal(whole.y, past.y)


def test_old_pairs_are_dropped(days):
    dates = days("2018-01-01", 100)
    assert len(series(*(("h", "m", d, 1) for d in dates)).at(date(2024, 1, 1))) == 0


def test_cuts_leave_room_for_history_and_answer():
    cuts = quarter_cuts(date(2020, 5, 1), date(2023, 1, 15))
    assert cuts[0] == date(2022, 3, 31)
    assert cuts[-1] == date(2022, 9, 30)
    assert quarter_cuts(date(2025, 1, 1), date(2025, 6, 1)) == []


def test_quarters_with_a_month_the_source_lacks_are_skipped():
    whole = quarter_cuts(date(2020, 5, 1), date(2023, 1, 15))
    assert quarter_cuts(date(2020, 5, 1), date(2023, 1, 15), ["2022-05"]) == whole[1:]


def test_no_purchases():
    assert series().last_day is None
