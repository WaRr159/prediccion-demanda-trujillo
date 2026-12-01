"""
Convierte salidas_AAAA-MM-DD.csv (de convertir_captura.py) al formato de
datos_origen/programacion_futura.csv que lee la carga (ingesta/cargar_datos.py).

    py a_programacion_futura.py salidas_2026-10-20.csv ..\\datos_origen\\programacion_futura.csv

Mismas reglas que generador/extraer_programacion_futura.py:
  - asientos_comercializables: capacidad fisica si el bus inicia en Trujillo; si es de paso,
    el cupo que la web ofrece para Trujillo.
  - boletos_anticipados: vendidos_estimados (ventas al momento de la consulta, NO finales).
  - Trujillo-Lima se registra tambien en el tramo 2 (Chimbote-Lima), como hace el generador.
Se conservan las filas que el archivo de destino ya tenia para fechas que la captura no cubre.
"""
import csv, sys
from pathlib import Path

AGENCIA = {"Trujillo (inicia aqui)": "TRU", "Lima": "LIM", "Piura": "PIU", "Chiclayo": "CHY", "Chimbote": "CHI"}
CAMPOS = ["fecha", "hora_salida", "cod_servicio", "cod_ruta", "orden_tramo", "cod_agencia_origen",
          "asientos_comercializables", "boletos_anticipados"]

def main(entrada, destino):
    nuevas, fechas = [], set()
    with open(entrada, encoding="utf-8-sig") as fh:
        for f in csv.DictReader(fh):
            origen = AGENCIA.get(f["proviene_de"])
            if origen is None:
                raise SystemExit(f"Agencia de origen desconocida: {f['proviene_de']}")
            asientos = int(f["capacidad_fisica"]) if origen == "TRU" and f["capacidad_fisica"] else int(f["capacidad_web"])
            vendidos = min(int(f["vendidos_estimados"]), asientos)
            for tramo in ([1, 2] if f["cod_ruta"] == "TRU-LIM" else [1]):
                nuevas.append([f["fecha"], f["hora_salida"], f["cod_servicio"], f["cod_ruta"], tramo, origen,
                               asientos, vendidos])
            fechas.add(f["fecha"])

    previas = []
    if Path(destino).exists():
        with open(destino, encoding="utf-8") as fh:
            previas = [r for r in csv.reader(fh)][1:]
        previas = [r for r in previas if r and r[0] not in fechas]

    filas = sorted(previas + [[str(x) for x in r] for r in nuevas])
    with open(destino, "w", newline="", encoding="utf-8") as fh:
        w = csv.writer(fh); w.writerow(CAMPOS); w.writerows(filas)
    print(f"{destino}: {len(nuevas)} filas nuevas ({min(fechas)} a {max(fechas)}), {len(previas)} conservadas")

if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
