#!/usr/bin/env python3
"""Completa la programacion futura para que siempre haya salidas que predecir (RN-10: 7 dias).

    py completar_programacion_futura.py                    # desde hoy hasta hoy + 7
    py completar_programacion_futura.py --desde 2026-11-17 --dias 8

Solo agrega las fechas que NO estan en datos_origen/programacion_futura.csv. Para cada una copia
los horarios del ultimo dia del mismo dia de la semana que se capturo de la web (fecha con venta
anticipada registrada): mismos buses, servicios, origen y asientos.

Las filas nuevas llevan boletos_anticipados = 0. No se inventa venta: el ajuste por ventas
anticipadas (modelado/anticipadas.py) solo actua donde hay boletos vendidos, asi que en estas
fechas la prediccion es la del modelo. Cuando llegue una captura real de esa fecha,
capturas/a_programacion_futura.py reemplaza la fecha completa.

Reemplaza a generar_programacion_futura_simulada.py, que ademas inventaba ventas anticipadas
(entre 18 % y 42 % de la capacidad) y el modelo las tomaba como reales.
"""
import argparse
import csv
import datetime as dt
from collections import defaultdict
from pathlib import Path

ARCHIVO = Path(__file__).resolve().parents[1] / "datos_origen" / "programacion_futura.csv"
COLUMNAS = ["fecha", "hora_salida", "cod_servicio", "cod_ruta", "orden_tramo",
            "cod_agencia_origen", "asientos_comercializables", "boletos_anticipados"]


def completar(desde, dias, archivo=ARCHIVO):
    with open(archivo, encoding="utf-8-sig", newline="") as fh:
        filas = list(csv.DictReader(fh))
    por_fecha = defaultdict(list)
    for f in filas:
        por_fecha[f["fecha"]].append(f)

    # Plantilla: por dia de la semana, la fecha capturada (con alguna venta registrada) mas reciente.
    capturadas = sorted(d for d, fs in por_fecha.items() if any(int(f["boletos_anticipados"]) > 0 for f in fs))
    plantilla = {}
    for d in capturadas:
        plantilla[dt.date.fromisoformat(d).isoweekday()] = d
    if not plantilla:
        raise SystemExit("No hay ninguna fecha capturada en programacion_futura.csv para usar de plantilla.")

    nuevas, agregadas, sin_plantilla = [], [], []
    for k in range(dias):
        fecha = desde + dt.timedelta(days=k)
        if fecha.isoformat() in por_fecha:
            continue
        base = plantilla.get(fecha.isoweekday())
        if base is None:
            sin_plantilla.append(fecha.isoformat())
            continue
        for f in por_fecha[base]:
            nuevas.append({**f, "fecha": fecha.isoformat(), "boletos_anticipados": "0"})
        agregadas.append(f"{fecha.isoformat()} (copia de {base})")

    if nuevas:
        todas = sorted(filas + nuevas, key=lambda f: (f["fecha"], f["hora_salida"], f["cod_ruta"],
                                                     f["orden_tramo"], f["cod_servicio"]))
        temporal = archivo.with_suffix(".csv.tmp")
        with open(temporal, "w", encoding="utf-8", newline="") as fh:
            w = csv.DictWriter(fh, fieldnames=COLUMNAS)
            w.writeheader()
            w.writerows(todas)
        temporal.replace(archivo)
    return agregadas, sin_plantilla, len(nuevas)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--desde", type=dt.date.fromisoformat, default=dt.date.today())
    ap.add_argument("--dias", type=int, default=8, help="hoy + los 7 dias del horizonte (RN-10)")
    a = ap.parse_args()
    agregadas, sin_plantilla, n = completar(a.desde, a.dias)
    if agregadas:
        print(f"Programacion completada con horarios de plantilla (sin venta): {n} filas")
        for x in agregadas:
            print("  ", x)
    else:
        print("Programacion futura completa: no faltaba ninguna fecha.")
    if sin_plantilla:
        print("Sin plantilla para:", ", ".join(sin_plantilla))


if __name__ == "__main__":
    main()
