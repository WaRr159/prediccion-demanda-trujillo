import math

import pytest

from modelos import metricas


def test_metricas_calcula_errores_y_omite_ceros_del_mape():
    resultado = metricas([0, 2, 4], [1, 1, 6])

    assert resultado["MAE"] == pytest.approx(4 / 3)
    assert resultado["RMSE"] == pytest.approx(math.sqrt(2))
    assert resultado["MAPE"] == pytest.approx(50)
    assert resultado["WAPE"] == pytest.approx(200 / 3)


def test_metricas_mape_indefinido_si_toda_la_demanda_real_es_cero():
    resultado = metricas([0, 0], [1, 2])

    assert math.isnan(resultado["MAPE"])
    assert resultado["WAPE"] == pytest.approx(300_000_000_000)


def test_metricas_con_demanda_y_prediccion_cero():
    resultado = metricas([0, 0], [0, 0])

    assert resultado["MAE"] == 0
    assert resultado["RMSE"] == 0
    assert math.isnan(resultado["MAPE"])
    assert resultado["WAPE"] == 0
