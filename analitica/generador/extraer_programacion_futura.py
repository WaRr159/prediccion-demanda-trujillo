#!/usr/bin/env python3
"""Convierte el Excel de salidas futuras (9-15 oct 2026) en calibracion/programacion_futura.csv.
Cada fila = una salida-tramo de una fecha FUTURA con las ventas anticipadas del momento de la consulta.

'Asientos en venta' del Excel NO es la capacidad del bus: baja a medida que se venden pasajes (un Suite que
sale de Trujillo figura con 51 en una salida lejana y con 12 el mismo dia). Por eso:
  - bus que inicia en Trujillo: asientos_comercializables = capacidad fisica del servicio (maximo observado)
                                boletos_anticipados       = capacidad fisica - asientos disponibles
  - bus de paso:                asientos_comercializables = asientos en venta (cupo para Trujillo)
                                boletos_anticipados       = asientos en venta - disponibles
    (no se sabe cuantos asientos ocupan los pasajeros que vienen de otra ciudad: es un limite conocido)
No son ventas finales: la base las excluye de las comparaciones con fn_fecha_corte_definitiva() (parche 16).
Supuesto: en Trujillo-Lima el tramo 2 (Chimbote-Lima) se copia del tramo 1 (el Excel no lo separa)."""
import csv, sys, datetime as dt
from collections import defaultdict
from pathlib import Path
from calibrar_desde_excel import leer, COD_RUTA, COD_SERVICIO, COD_AGENCIA

def main(xlsx, salida):
    filas = []
    vistos = set()
    datos = leer(xlsx)
    cap_fisica = defaultdict(int)                 # misma estimacion que calibrar_desde_excel.py
    for f in datos:
        cap_fisica[f["servicio"]] = max(cap_fisica[f["servicio"]], f["cap"])
    for f in datos:
        hora = f["hora"]
        hora = hora.strftime("%H:%M") if hasattr(hora, "strftime") else str(hora)[:5]
        ruta, serv = COD_RUTA[f["ruta"]], COD_SERVICIO[f["servicio"]]
        origen = COD_AGENCIA[f["proviene"]]
        for tr in ([1, 2] if ruta == "TRU-LIM" else [1]):
            clave = (f["fecha"], hora, serv, ruta, tr)
            if clave in vistos: continue
            vistos.add(clave)
            if origen == "TRU":
                asientos = cap_fisica[f["servicio"]]
            else:
                asientos = f["cap"]
            filas.append([f["fecha"].isoformat(), hora, serv, ruta, tr, origen, asientos, asientos - f["disp"]])
    filas.sort()
    with open(salida, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(["fecha","hora_salida","cod_servicio","cod_ruta","orden_tramo","cod_agencia_origen",
                    "asientos_comercializables","boletos_anticipados"])
        w.writerows(filas)
    print(salida, len(filas), "filas;", filas[0][0], "a", filas[-1][0])

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "../calibracion/programacion_futura.csv")
