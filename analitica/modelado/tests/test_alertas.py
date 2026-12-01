import alertas


UMBRALES = {"baja_pct": 45, "alta_pct": 125, "censura_pct": 95}


def test_evaluar_genera_alerta_de_alta_demanda():
    resultado = alertas.evaluar(
        {"cap_total": 100, "es_paso": False, "asientos_comercializables": 100, "boletos": 0},
        130,
        100,
        UMBRALES,
    )

    assert resultado is not None
    assert resultado[:4] == ("alta demanda", 130.0, "RN-07", "umbral_alta_demanda_pct")
    assert resultado[5] is True


def test_evaluar_genera_alerta_de_baja_demanda():
    resultado = alertas.evaluar(
        {"cap_total": 100, "es_paso": False, "asientos_comercializables": 100, "boletos": 0},
        40,
        100,
        UMBRALES,
    )

    assert resultado is not None
    assert resultado[:3] == ("baja demanda", 40.0, "RN-06")
    assert resultado[5] is True


def test_evaluar_informa_disponibilidad_de_servicio_de_paso_sin_hacerlo_accionable():
    resultado = alertas.evaluar(
        {"cap_total": 100, "es_paso": True, "asientos_comercializables": 20, "boletos": 18},
        96,
        100,
        UMBRALES,
    )

    assert resultado is not None
    assert resultado[:3] == ("disponibilidad insuficiente", 96.0, "RN-08")
    assert "quedan 2 asientos" in resultado[4]
    assert resultado[5] is False


def test_evaluar_no_genera_alerta_dentro_de_umbrales():
    resultado = alertas.evaluar(
        {"cap_total": 100, "es_paso": False, "asientos_comercializables": 100, "boletos": 0},
        60,
        100,
        UMBRALES,
    )

    assert resultado is None
