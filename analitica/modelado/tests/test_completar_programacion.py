import csv
import datetime as dt
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / "generador"))
import completar_programacion_futura as cp


def escribir(ruta, filas):
    with open(ruta, "w", encoding="utf-8", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=cp.COLUMNAS)
        w.writeheader()
        w.writerows(filas)


def leer(ruta):
    with open(ruta, encoding="utf-8") as fh:
        return list(csv.DictReader(fh))


def fila(fecha, hora, vendidos):
    return {"fecha": fecha, "hora_salida": hora, "cod_servicio": "EVO", "cod_ruta": "TRU-CHI",
            "orden_tramo": "1", "cod_agencia_origen": "TRU", "asientos_comercializables": "62",
            "boletos_anticipados": str(vendidos)}


def test_completa_fechas_faltantes_con_la_plantilla_y_sin_venta(tmp_path):
    archivo = tmp_path / "programacion_futura.csv"
    # 2026-11-10 es martes: es la plantilla para el martes 2026-11-17.
    escribir(archivo, [fila("2026-11-10", "08:00", 30), fila("2026-11-10", "15:00", 12)])

    agregadas, sin_plantilla, n = cp.completar(dt.date(2026, 11, 17), 1, archivo)

    assert n == 2 and sin_plantilla == []
    nuevas = [f for f in leer(archivo) if f["fecha"] == "2026-11-17"]
    assert [f["hora_salida"] for f in nuevas] == ["08:00", "15:00"]
    assert all(f["boletos_anticipados"] == "0" for f in nuevas)


def test_no_toca_fechas_que_ya_estan_capturadas(tmp_path):
    archivo = tmp_path / "programacion_futura.csv"
    escribir(archivo, [fila("2026-11-10", "08:00", 30)])

    agregadas, _, n = cp.completar(dt.date(2026, 11, 10), 1, archivo)

    assert n == 0 and agregadas == []
    assert leer(archivo)[0]["boletos_anticipados"] == "30"


def test_avisa_si_no_hay_plantilla_para_ese_dia_de_la_semana(tmp_path):
    archivo = tmp_path / "programacion_futura.csv"
    escribir(archivo, [fila("2026-11-10", "08:00", 30)])          # solo hay martes

    _, sin_plantilla, n = cp.completar(dt.date(2026, 11, 11), 1, archivo)   # miercoles

    assert n == 0 and sin_plantilla == ["2026-11-11"]
