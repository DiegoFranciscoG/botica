"""Estima qué tan probable es que una compra atrasada siga sin llegar tres meses después.

La vara es una regla que cualquiera puede aplicar a mano: "de los casos con un atraso parecido,
¿cuántos seguían sin compra?". Se mide contra dos versiones, con toda la historia y con el último
año, y vale la que menos se equivoque: cuando los hospitales cambian de forma de comprar, la historia
larga engaña. El modelo se publica solo si le gana a esa regla en años que no vio, y si cuando dice
70 % de verdad pasa cerca de 70 de cada 100 veces.
"""

from dataclasses import asdict, dataclass, field
from datetime import date

import numpy as np
from sklearn.ensemble import HistGradientBoostingClassifier
from sklearn.isotonic import IsotonicRegression
from sklearn.metrics import average_precision_score, roc_auc_score

from .series import FEATURES, HORIZON, Panel

RATIO_EDGES = np.array([0.75, 1.0, 1.25, 1.5, 2.0, 3.0])
MIN_TEST_ROWS = 400
MIN_HOSPITALS = 15
MAX_CALIBRATION_ERROR = 0.05
# Con casi todos los casos terminando igual, un porcentaje no le dice nada nuevo a nadie.
BASE_RATES = (0.1, 0.9)
RECENT_CUTS = 4
BOOTSTRAPS = 400
SEED = 20261224


class Rule:
    """Tabla de frecuencias por tramo de atraso."""

    def fit(self, panel: Panel) -> "Rule":
        self.base = float(panel.y.mean())
        groups = self._group(panel)
        self.table = np.array(
            [
                # Diez casos imaginarios con la frecuencia general evitan tramos con 0 % o 100 %.
                (panel.y[groups == g].sum() + 10 * self.base) / ((groups == g).sum() + 10)
                for g in range(len(RATIO_EDGES) + 1)
            ]
        )
        return self

    def predict(self, panel: Panel) -> np.ndarray:
        return self.table[self._group(panel)]

    @staticmethod
    def _group(panel: Panel) -> np.ndarray:
        return np.digitize(panel.column("ratio"), RATIO_EDGES)


class Forecaster:
    """Árboles con refuerzo de gradiente y calibración con los cortes más recientes."""

    def fit(self, panel: Panel) -> "Forecaster":
        cuts = np.unique(panel.cuts)
        held = max(1, len(cuts) // 4)
        gap = np.timedelta64(HORIZON, "D")
        recent = panel.cuts >= cuts[-held]
        older = panel.cuts + gap <= cuts[-held]
        if not older.any() or len(np.unique(panel.y[older])) < 2:
            older = ~recent if (~recent).any() else recent
        self._trees = HistGradientBoostingClassifier(
            learning_rate=0.05,
            max_iter=120,
            max_leaf_nodes=8,
            min_samples_leaf=80,
            l2_regularization=5.0,
            random_state=SEED,
        ).fit(panel.x[older], panel.y[older])
        raw = self._trees.predict_proba(panel.x[recent])[:, 1]
        self._calibration = IsotonicRegression(y_min=0.01, y_max=0.99, out_of_bounds="clip").fit(
            raw, panel.y[recent]
        )
        return self

    def predict(self, panel: Panel) -> np.ndarray:
        if len(panel) == 0:
            return np.zeros(0)
        return self._calibration.predict(self._trees.predict_proba(panel.x)[:, 1])


@dataclass
class Report:
    """Resultado de la prueba con años que el modelo no vio. Es lo que se publica en Método."""

    published: bool = False
    reasons: list[str] = field(default_factory=list)
    test_from: str = ""
    test_to: str = ""
    cases: int = 0
    hospitals: int = 0
    base_rate: float = 0.0
    brier_model: float = 0.0
    brier_rule: float = 0.0
    skill: float = 0.0
    skill_low: float = 0.0
    skill_high: float = 0.0
    calibration_error: float = 0.0
    auc: float = 0.0
    average_precision: float = 0.0
    calibration: list[dict] = field(default_factory=list)

    def as_dict(self) -> dict:
        return asdict(self)


def brier(p: np.ndarray, y: np.ndarray) -> float:
    return float(np.mean((p - y) ** 2))


def calibration_table(p: np.ndarray, y: np.ndarray, bins: int = 5) -> list[dict]:
    edges = np.linspace(0, 1, bins + 1)
    groups = np.clip(np.digitize(p, edges) - 1, 0, bins - 1)
    return [
        {
            "from": round(float(edges[g]), 2),
            "to": round(float(edges[g + 1]), 2),
            "cases": int((groups == g).sum()),
            "said": round(float(p[groups == g].mean()), 3),
            "happened": round(float(y[groups == g].mean()), 3),
        }
        for g in range(bins)
        if (groups == g).any()
    ]


def skill_interval(
    model: np.ndarray, rule: np.ndarray, y: np.ndarray, hospitals: np.ndarray
) -> tuple[float, float]:
    """Intervalo del 95 % sorteando hospitales completos: sus casos se parecen entre sí."""
    _, owner = np.unique(hospitals, return_inverse=True)
    n = owner.max() + 1
    model_loss = np.bincount(owner, (model - y) ** 2, n)
    rule_loss = np.bincount(owner, (rule - y) ** 2, n)
    draws = np.random.default_rng(SEED).integers(0, n, (BOOTSTRAPS, n))
    skills = 1 - model_loss[draws].sum(1) / rule_loss[draws].sum(1)
    low, high = np.quantile(skills, [0.025, 0.975])
    return float(low), float(high)


def backtest(panel: Panel, test_years: int = 3) -> Report:
    """Entrena con el pasado y prueba con cada año siguiente, dejando `HORIZON` días en medio."""
    report = Report()
    panel = panel.take(panel.due)
    if len(panel) == 0:
        report.reasons.append("No hay casos suficientes para probar.")
        return report
    last_year = int(str(panel.cuts.max())[:4])
    parts: list[tuple[Panel, np.ndarray, np.ndarray, np.ndarray]] = []
    for year in range(last_year - test_years + 1, last_year + 1):
        start = np.datetime64(date(year, 1, 1))
        train = panel.take(panel.cuts + np.timedelta64(HORIZON, "D") < start)
        test = panel.take((panel.cuts >= start) & (panel.cuts < np.datetime64(date(year + 1, 1, 1))))
        if len(test) == 0 or len(train) < MIN_TEST_ROWS or len(np.unique(train.y)) < 2:
            continue
        lately = train.take(train.cuts >= np.unique(train.cuts)[-RECENT_CUTS:][0])
        rules = [Rule().fit(past).predict(test) for past in (train, lately)]
        parts.append((test, Forecaster().fit(train).predict(test), *rules))
    if not parts:
        report.reasons.append("No hay historia suficiente para entrenar y probar en años distintos.")
        return report

    y = np.concatenate([part[0].y for part in parts])
    model, *rules = (np.concatenate([part[k] for part in parts]) for k in (1, 2, 3))
    rule = min(rules, key=lambda r: brier(r, y))
    hospitals = np.concatenate([part[0].hospitals for part in parts])
    cuts = np.concatenate([part[0].cuts for part in parts])

    report.test_from, report.test_to = str(cuts.min()), str(cuts.max())
    report.cases, report.hospitals = len(y), len(np.unique(hospitals))
    report.base_rate = round(float(y.mean()), 4)
    report.brier_model, report.brier_rule = round(brier(model, y), 4), round(brier(rule, y), 4)
    report.skill = round(1 - brier(model, y) / brier(rule, y), 4)
    low, high = skill_interval(model, rule, y, hospitals)
    report.skill_low, report.skill_high = round(low, 4), round(high, 4)
    report.calibration = calibration_table(model, y)
    report.calibration_error = round(
        sum(b["cases"] * abs(b["said"] - b["happened"]) for b in report.calibration) / len(y), 4
    )
    if 0 < y.mean() < 1:
        report.auc = round(float(roc_auc_score(y, model)), 4)
        report.average_precision = round(float(average_precision_score(y, model)), 4)

    if report.cases < MIN_TEST_ROWS:
        report.reasons.append(f"Solo hay {report.cases} casos de prueba; hacen falta {MIN_TEST_ROWS}.")
    if report.hospitals < MIN_HOSPITALS:
        report.reasons.append(
            f"Solo hay {report.hospitals} hospitales en la prueba; hacen falta {MIN_HOSPITALS}."
        )
    if not BASE_RATES[0] <= report.base_rate <= BASE_RATES[1]:
        report.reasons.append(
            f"En {round(report.base_rate * 100)} de cada 100 casos la compra siguió sin llegar: "
            "decirlo uno por uno no agrega nada."
        )
    if report.skill_low <= 0:
        report.reasons.append("No le gana con claridad a la regla simple.")
    if report.calibration_error > MAX_CALIBRATION_ERROR:
        report.reasons.append("Sus porcentajes no coinciden con lo que después pasó.")
    report.published = not report.reasons
    return report


__all__ = ["FEATURES", "Forecaster", "Report", "Rule", "backtest", "brier", "calibration_table"]
