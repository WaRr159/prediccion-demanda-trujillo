"""
Calibración del generador a partir del Excel de salidas de Cruz del Sur.

Lee la hoja "Detalle salidas" y produce calibracion/calibracion_excel.json con:
  - catálogo de servicios y su capacidad estimada,
  - plantilla de salidas por día de la semana (hora, servicio, bus de origen, rutas),
  - capacidad de venta observada por salida.

NO calcula ventas finales: el Excel solo trae asientos vendidos de forma
anticipada (foto del día de consulta), no la ocupación final de cada salida.

Uso:
    python calibrar_desde_excel.py ruta/al/archivo.xlsx
Requiere: openpyxl
"""
import json, sys, datetime as dt
from collections import defaultdict
from pathlib import Path
import openpyxl

COD_RUTA = {
    "Trujillo - Lima": "TRU-LIM", "Trujillo - Chimbote": "TRU-CHI",
    "Trujillo - Piura": "TRU-PIU", "Trujillo - Chiclayo": "TRU-CHY",
    "Trujillo - Huaraz": "TRU-HUA", "Trujillo - Huacho": "TRU-HUC",
    "Trujillo - Chepén": "TRU-CHE", "Trujillo - Pacasmayo": "TRU-PAC",
}
COD_SERVICIO = {"Evolution": "EVO", "Suite": "SUI", "Confort Suite": "CSU", "Confort": "CON"}
COD_AGENCIA = {"Trujillo (inicia aquí)": "TRU", "Lima": "LIM", "Piura": "PIU",
               "Chiclayo": "CHY", "Chimbote": "CHI"}


def leer(xlsx):
    wb = openpyxl.load_workbook(xlsx, data_only=True)
    ws = wb["Detalle salidas"]
    filas = []
    for r in ws.iter_rows(min_row=2, values_only=True):
        if not r[0]:
            continue
        ruta, fecha, hora, _lleg, servicio, _term, escalas, proviene, precio, cap, disp = r[:11]
        filas.append(dict(ruta=ruta, fecha=fecha.date(), hora=hora, servicio=servicio,
                          escalas=int(escalas), proviene=proviene, precio=float(precio),
                          cap=int(cap), disp=int(disp)))
    return filas


def main(xlsx):
    filas = leer(xlsx)
    fechas = sorted({f["fecha"] for f in filas})

    # Servicios: capacidad estimada = máximo "asientos en venta" observado.
    cap_max = defaultdict(int)
    precios = defaultdict(list)
    for f in filas:
        cap_max[f["servicio"]] = max(cap_max[f["servicio"]], f["cap"])
        precios[f["servicio"]].append(f["precio"])
    servicios = {
        COD_SERVICIO[s]: {"nombre": s, "capacidad_estimada": cap_max[s],
                          "precio_min": min(precios[s]), "precio_max": max(precios[s])}
        for s in cap_max
    }

    # Un mismo bus atiende varias rutas (nota 8 del Excel): se agrupa por
    # (fecha, hora, servicio, bus de origen, capacidad, disponibles).
    buses = defaultdict(list)
    for f in filas:
        buses[(f["fecha"], f["hora"], f["servicio"], f["proviene"], f["cap"], f["disp"])].append(f)

    por_fecha = defaultdict(list)
    for (fecha, hora, servicio, proviene, cap, disp), grupo in buses.items():
        rutas = sorted({COD_RUTA[g["ruta"]] for g in grupo})
        por_fecha[fecha].append({
            "hora": hora, "servicio": COD_SERVICIO[servicio],
            "origen": COD_AGENCIA[proviene], "rutas": rutas,
            "cap_venta": cap, "escalas": max(g["escalas"] for g in grupo),
            "precio": min(g["precio"] for g in grupo),
        })
    for fecha in por_fecha:
        por_fecha[fecha].sort(key=lambda s: (s["hora"], s["servicio"], s["rutas"]))

    # Plantilla por día de la semana (1=lunes..7=domingo): el día completo
    # observado más reciente. El viernes 9/10 es parcial (varias salidas ya
    # habían partido): se usa la plantilla del lunes (supuesto declarado).
    plantillas = {}
    observado = {}
    for fecha in fechas:
        dow = fecha.isoweekday()
        completo = len(por_fecha[fecha]) >= 18 or dow in (6,)
        if fecha == fechas[0]:
            continue  # primer día parcial
        plantillas[dow] = por_fecha[fecha]
        observado[dow] = fecha.isoformat()
    lunes = plantillas.get(1)
    if 5 not in plantillas and lunes:
        plantillas[5] = lunes
        observado[5] = f"{observado[1]} (supuesto: se copia la del lunes)"

    out = {
        "fuente": Path(xlsx).name,
        "fecha_consulta": fechas[0].isoformat(),
        "advertencia": ("Las plantillas salen de una foto de 7 días de salidas futuras. "
                        "Las ventas finales NO se observan: el generador las simula."),
        "servicios": servicios,
        "plantillas_por_dia_semana": {str(k): v for k, v in sorted(plantillas.items())},
        "dia_observado": {str(k): v for k, v in sorted(observado.items())},
        "rutas_sin_salidas": ["TRU-HUA"],
    }
    destino = Path(__file__).resolve().parent.parent / "calibracion" / "calibracion_excel.json"
    destino.parent.mkdir(exist_ok=True)
    destino.write_text(json.dumps(out, ensure_ascii=False, indent=1), encoding="utf-8")
    print("Escrito", destino)
    for k, v in sorted(plantillas.items()):
        print(f"  dia {k}: {len(v)} buses ({observado[k]})")


if __name__ == "__main__":
    main(sys.argv[1])
