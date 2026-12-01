import numpy as np
import pandas as pd

import anticipadas


def test_ajustar_aplica_venta_anticipada_solo_a_salidas_futuras_elegibles():
    futuro = pd.DataFrame({
        "fecha": pd.to_datetime(["2026-11-02", "2026-11-02", "2026-10-31", "2026-11-02"]),
        "boletos": [30, 25, 40, 0],
        "es_paso": [0, 1, 0, 0],
        "cap_total": [100, 100, 100, 100],
    })

    prediccion, venta_usada, ajustable = anticipadas.ajustar(
        np.array([10, 20, 50, 15]),
        futuro,
        pd.Timestamp("2026-10-31"),
        {1: 0.5, 2: 0.25},
        pd.Timestamp("2026-11-01"),
    )

    np.testing.assert_allclose(prediccion, [35, 20, 50, 15])
    np.testing.assert_allclose(venta_usada, [30, 0, 0, 0])
    np.testing.assert_array_equal(ajustable, [True, False, False, False])


def test_ajustar_no_reduce_la_prediccion_por_venta_anticipada():
    futuro = pd.DataFrame({
        "fecha": pd.to_datetime(["2026-11-02"]),
        "boletos": [10],
        "es_paso": [0],
        "cap_total": [100],
    })

    prediccion, _, _ = anticipadas.ajustar(
        np.array([40]),
        futuro,
        pd.Timestamp("2026-10-31"),
        {1: 0.5},
        pd.Timestamp("2026-11-01"),
    )

    np.testing.assert_allclose(prediccion, [40])


def test_ajustar_limita_proyeccion_a_la_capacidad():
    futuro = pd.DataFrame({
        "fecha": pd.to_datetime(["2026-11-02"]),
        "boletos": [80],
        "es_paso": [0],
        "cap_total": [100],
    })

    prediccion, _, _ = anticipadas.ajustar(
        np.array([10]),
        futuro,
        pd.Timestamp("2026-10-31"),
        {1: 0.5},
        pd.Timestamp("2026-11-01"),
    )

    np.testing.assert_allclose(prediccion, [80])
