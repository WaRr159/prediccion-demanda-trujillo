"""
Convierte una captura de la busqueda publica de Cruz del Sur (JSON guardado desde el
navegador) en un CSV de salidas con la venta anticipada estimada.

    py convertir_captura.py <captura1.json> [<captura2.json> ...] <salida.csv>

Igual que generador/extraer_programacion_futura.py:
  - 'capacity' de la web NO es la capacidad del bus: baja a medida que se venden pasajes.
  - Bus que inicia en Trujillo (coming_from vacio): vendidos = capacidad fisica - disponibles.
  - Bus de paso: vendidos = capacity - disponibles (cota inferior: no se sabe cuantos
    asientos ocupan los pasajeros que vienen de otra ciudad).
  - Lima tiene dos terminales de llegada (Plaza Norte y Javier Prado): el mismo bus aparece
    dos veces y se cuenta una sola.
"""
import csv, json, sys
from pathlib import Path

SERVICIO = {   # codigo del proyecto y capacidad fisica (maximo observado, mismo supuesto del generador)
    # Nombres internos de la web comparados salida por salida con el Excel del 9-15/10:
    # 'confort-suite-new' es el "Confort Suite" (CSU) y 'confort-suite' es el "Confort" (CON).
    "cruzero-evolution": ("EVO", 62),
    "cruzero-suite": ("SUI", 51),
    "confort-suite-new": ("CSU", 43),
    "confort-suite": ("CON", 17),
}
RUTA = {"lima": "TRU-LIM", "chimbote": "TRU-CHI", "piura": "TRU-PIU", "chiclayo": "TRU-CHY",
        "huaraz": "TRU-HUA", "huacho": "TRU-HUC", "pacasmayo": "TRU-PAC", "chepen": "TRU-CHE"}

def cargar(ruta):
    crudo = json.loads(Path(ruta).read_text(encoding="utf-8"))
    if isinstance(crudo, list) and crudo and "text" in crudo[0]:      # formato de la herramienta del navegador
        # El texto trae el JSON y, a continuacion, lineas informativas de la herramienta.
        crudo, _ = json.JSONDecoder().raw_decode(crudo[0]["text"])
    return crudo["datos"] if isinstance(crudo, dict) else crudo

def main(entradas, salida):
    filas, vistas, desconocidos = [], set(), set()
    registros = [t for e in entradas for t in cargar(e)]
    for t in registros:
        clave = (t["ruta"], t["salida"], t["servicio"], t["proviene"])
        if clave in vistas:
            continue
        vistas.add(clave)
        cod, fisica = SERVICIO.get(t["servicio"], (t["servicio"], None))
        if fisica is None:
            desconocidos.add(t["servicio"])
        inicia = not t["proviene"]
        if inicia and fisica:
            vendidos = max(0, fisica - t["disponibles"])
            base = fisica
        else:
            vendidos = max(0, t["capacidad"] - t["disponibles"])
            base = t["capacidad"]
        filas.append({
            "fecha": t["salida"][:10], "hora_salida": t["salida"][11:16],
            "cod_ruta": RUTA.get(t["ruta"], t["ruta"]), "cod_servicio": cod,
            "proviene_de": t["proviene"] or "Trujillo (inicia aqui)",
            "escalas": t["escalas"], "capacidad_web": t["capacidad"], "disponibles": t["disponibles"],
            "capacidad_fisica": fisica if fisica else "", "vendidos_estimados": vendidos,
            "ocupacion_estimada_pct": round(vendidos * 100 / base, 1) if base else "",
            "precio_desde": t["precio"], "consultado": t["consultado"][:19],
        })
    filas.sort(key=lambda f: (f["cod_ruta"], f["fecha"], f["hora_salida"], f["cod_servicio"]))
    with open(salida, "w", newline="", encoding="utf-8-sig") as fh:
        w = csv.DictWriter(fh, fieldnames=list(filas[0].keys()))
        w.writeheader(); w.writerows(filas)
    print(f"{salida}: {len(filas)} salidas")
    if desconocidos:
        print("Servicios sin capacidad fisica conocida:", ", ".join(sorted(desconocidos)))

if __name__ == "__main__":
    # py convertir_captura.py captura1.json [captura2.json ...] salida.csv
    main(sys.argv[1:-1], sys.argv[-1])
