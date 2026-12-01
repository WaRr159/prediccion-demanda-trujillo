"""
Junta TODAS las capturas de la web de Cruz del Sur (Excel del 09/10 y JSON del navegador) en un solo
historial y estima la curva de venta anticipada que usa el modelo (modelado/entrenar_y_predecir.py).

    py consolidar_capturas.py                         # usa las capturas de esta carpeta
    py consolidar_capturas.py --excel D:\\Descargas\\CruzDelSur_Trujillo_9-15oct2026.xlsx

Salidas (en esta carpeta):
  historial_capturas.csv   una fila por bus observado en cada consulta (la misma salida puede aparecer
                           en varias consultas: asi se ve como avanza su venta)
  curva_anticipacion.json  fraccion de la venta del mismo dia que ya estaba vendida a d dias de la salida

Reglas (las mismas de convertir_captura.py):
  - 'capacidad' de la web baja a medida que se venden pasajes; solo en buses que INICIAN en Trujillo
    vendidos = capacidad fisica - disponibles es confiable.
  - En buses de paso la cifra no es confiable (bajo entre dos consultas de la misma salida): se guarda
    en el historial pero NO entra en la curva.
  - La consulta del mismo dia (d = 0) tampoco es la venta final: es lo mas cercano que se observo.
"""
import argparse, csv, datetime as dt, json, statistics as st
from collections import defaultdict
from pathlib import Path

from convertir_captura import SERVICIO, RUTA, cargar

AQUI = Path(__file__).resolve().parent
LIMA = dt.timedelta(hours=-5)                     # la web devuelve 'consultado' en UTC (sufijo Z)
EXCEL_RUTA = {"Trujillo - Lima": "TRU-LIM", "Trujillo - Chimbote": "TRU-CHI", "Trujillo - Piura": "TRU-PIU",
              "Trujillo - Chiclayo": "TRU-CHY", "Trujillo - Huaraz": "TRU-HUA", "Trujillo - Huacho": "TRU-HUC",
              "Trujillo - Chepén": "TRU-CHE", "Trujillo - Pacasmayo": "TRU-PAC"}
EXCEL_SERVICIO = {"Evolution": "cruzero-evolution", "Suite": "cruzero-suite",
                  "Confort Suite": "confort-suite-new", "Confort": "confort-suite"}
TRAMOS_DIAS = 7                                   # horizonte RN-10: d = 0..7

def de_json(ruta):
    """Registros del navegador -> filas normalizadas. Lima tiene dos terminales: el mismo bus se cuenta una vez."""
    filas, vistos = [], set()
    for t in cargar(ruta):
        clave = (t["ruta"], t["salida"], t["servicio"], t["proviene"])
        if clave in vistos: continue
        vistos.add(clave)
        consultado = dt.datetime.fromisoformat(t["consultado"].replace("Z", "")) + LIMA
        filas.append(dict(ruta=RUTA[t["ruta"]], salida=dt.datetime.fromisoformat(t["salida"][:19]),
                          servicio=t["servicio"], proviene=t["proviene"] or "", escalas=t["escalas"],
                          capacidad=t["capacidad"], disponibles=t["disponibles"], precio=t["precio"],
                          consultado=consultado, fuente=ruta.name))
    return filas

def de_excel(ruta):
    """Hoja 'Detalle salidas' del Excel del 09/10. No trae la hora de consulta: se usa la del archivo
    (09/10/2026 16:25, hora de Lima) como aproximacion, declarada en la columna 'fuente'."""
    import openpyxl
    ws = openpyxl.load_workbook(ruta, data_only=True, read_only=True)["Detalle salidas"]
    consultado = dt.datetime(2026, 10, 9, 16, 25)
    filas, vistos = [], set()
    for r in ws.iter_rows(min_row=2, values_only=True):
        if not r[0]: continue
        ruta_, fecha, hora, _l, serv, _t, escalas, proviene, precio, cap, disp = r[:11]
        h = hora.strftime("%H:%M") if hasattr(hora, "strftime") else str(hora)[:5]
        salida = dt.datetime.combine(fecha.date(), dt.time.fromisoformat(h))
        proviene = "" if str(proviene).startswith("Trujillo") else proviene
        clave = (ruta_, salida, serv, proviene)
        if clave in vistos: continue
        vistos.add(clave)
        filas.append(dict(ruta=EXCEL_RUTA[ruta_], salida=salida, servicio=EXCEL_SERVICIO[serv], proviene=proviene,
                          escalas=int(escalas), capacidad=int(cap), disponibles=int(disp), precio=float(precio),
                          consultado=consultado, fuente=Path(ruta).name + " (hora de consulta aproximada)"))
    return filas

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--excel", default=r"D:\Descargas\CruzDelSur_Trujillo_9-15oct2026.xlsx")
    a = ap.parse_args()

    obs = []
    if Path(a.excel).exists():
        obs += de_excel(a.excel)
    else:
        print(f"AVISO: no se encontro {a.excel}; se omite la captura del 09/10.")
    for f in sorted(AQUI.glob("captura_*.json")):
        obs += de_json(f)

    # ------------------------------------------------------------------ historial
    filas = []
    for o in obs:
        cod, fisica = SERVICIO.get(o["servicio"], (o["servicio"], None))
        inicia = not o["proviene"]
        horas = (o["salida"] - o["consultado"]).total_seconds() / 3600
        if horas < 0: continue                     # ya habia partido al consultar
        if inicia and fisica:
            vendidos, base, fiable = max(0, fisica - o["disponibles"]), fisica, 1
        else:
            vendidos, base, fiable = max(0, o["capacidad"] - o["disponibles"]), o["capacidad"], 0
        filas.append({
            "fecha": o["salida"].date().isoformat(), "hora_salida": o["salida"].strftime("%H:%M"),
            "cod_ruta": o["ruta"], "cod_servicio": cod, "proviene_de": o["proviene"] or "Trujillo (inicia aqui)",
            "inicia_en_trujillo": int(inicia), "escalas": o["escalas"],
            "capacidad_web": o["capacidad"], "disponibles": o["disponibles"], "capacidad_fisica": fisica or "",
            "vendidos_estimados": vendidos, "venta_fiable": fiable,
            "ocupacion_pct": round(vendidos * 100 / base, 1) if base else "",
            "precio_desde": o["precio"], "consultado_lima": o["consultado"].strftime("%Y-%m-%d %H:%M"),
            "dias_anticipacion": (o["salida"].date() - o["consultado"].date()).days,
            "horas_anticipacion": round(horas, 1), "fuente": o["fuente"],
        })
    filas.sort(key=lambda f: (f["fecha"], f["hora_salida"], f["cod_ruta"], f["cod_servicio"], f["consultado_lima"]))
    with open(AQUI / "historial_capturas.csv", "w", newline="", encoding="utf-8-sig") as fh:
        w = csv.DictWriter(fh, fieldnames=list(filas[0].keys())); w.writeheader(); w.writerows(filas)

    # ------------------------------------------------------------------ curva de venta anticipada
    # Solo buses que inician en Trujillo. Dos estimaciones:
    #  (a) pares: la MISMA salida vista en dos consultas -> vendidos_antes / vendidos_mismo_dia
    #  (b) corte transversal: ocupacion media por dias de anticipacion / ocupacion media el mismo dia
    fiables = [f for f in filas if f["venta_fiable"]]
    por_salida = defaultdict(list)
    for f in fiables:
        por_salida[(f["fecha"], f["hora_salida"], f["cod_ruta"], f["cod_servicio"])].append(f)
    pares = defaultdict(lambda: [0, 0, 0])        # d -> [vendidos antes, vendidos mismo dia, n]
    for obs_s in por_salida.values():
        cero = [o for o in obs_s if o["dias_anticipacion"] == 0]
        if not cero: continue
        v0 = max(o["vendidos_estimados"] for o in cero)
        for o in obs_s:
            d = o["dias_anticipacion"]
            if d > 0:
                pares[d][0] += o["vendidos_estimados"]; pares[d][1] += v0; pares[d][2] += 1

    ocup = defaultdict(list)
    for f in fiables:
        ocup[min(f["dias_anticipacion"], TRAMOS_DIAS)].append(f["ocupacion_pct"])
    media = {d: st.mean(v) for d, v in ocup.items()}
    curva, detalle = {}, {}
    for d in range(1, TRAMOS_DIAS + 1):
        trans = media.get(d, None) / media[0] if 0 in media and d in media and media[0] else None
        par = pares[d][0] / pares[d][1] if pares[d][1] else None
        # Se prefieren los pares (misma salida); el corte transversal cubre los dias sin pares.
        # Ambas se combinan ponderando por el numero de observaciones.
        n_par, n_tr = pares[d][2], len(ocup.get(d, []))
        if par is not None and trans is not None:
            f = (par * n_par * 3 + trans * n_tr) / (n_par * 3 + n_tr)   # un par vale 3 observaciones sueltas
        else:
            f = par if par is not None else trans
        if f is None: continue
        curva[d] = round(min(1.0, max(0.05, f)), 3)
        detalle[d] = {"pares_misma_salida": n_par, "fraccion_pares": None if par is None else round(par, 3),
                      "observaciones_transversales": n_tr, "fraccion_transversal": None if trans is None else round(trans, 3)}
    # La venta solo puede crecer al acercarse la salida: la curva debe ser no creciente con d.
    for d in sorted(curva)[1:]:
        anterior = max(k for k in curva if k < d)
        curva[d] = min(curva[d], curva[anterior])
    curva[0] = 1.0

    consultas = sorted({f["consultado_lima"][:10] for f in filas})
    out = {
        "generado": dt.datetime.now().strftime("%Y-%m-%d %H:%M"),
        "consultas": consultas, "ultima_consulta": consultas[-1],
        "observaciones": len(filas), "observaciones_fiables": len(fiables),
        "salidas_distintas": len({(f['fecha'], f['hora_salida'], f['cod_ruta'], f['cod_servicio'], f['proviene_de']) for f in filas}),
        "ocupacion_media_pct_por_dias": {str(d): round(media[d], 1) for d in sorted(media)},
        "fraccion_vendida_por_dias": {str(d): curva[d] for d in sorted(curva)},
        "detalle": {str(d): v for d, v in sorted(detalle.items())},
        "advertencia": ("Estimada con pocas consultas (ver 'consultas'). La referencia (d=0) es la venta del mismo dia "
                        "a la hora de la consulta, no la venta final: la proyeccion es un piso razonable, no un techo. "
                        "Solo vale para buses que inician en Trujillo."),
    }
    (AQUI / "curva_anticipacion.json").write_text(json.dumps(out, ensure_ascii=False, indent=1), encoding="utf-8")

    # ------------------------------------------------------------------ resumen
    print(f"historial_capturas.csv: {len(filas)} observaciones de {out['salidas_distintas']} salidas "
          f"({len(fiables)} con venta fiable) · consultas {', '.join(consultas)}")
    print(f"Fechas de salida cubiertas: {filas[0]['fecha']} a {filas[-1]['fecha']} "
          f"({len({f['fecha'] for f in filas})} dias)")
    print("Ocupacion media (buses que inician en Trujillo) por dias de anticipacion:")
    for d in sorted(media):
        print(f"  d={d}: {media[d]:5.1f}%  (n={len(ocup[d])})"
              + (f"  -> fraccion de la venta del mismo dia {curva[d]:.2f}" if d in curva and d else ""))
    print("Pares de la misma salida:", {d: v[2] for d, v in sorted(pares.items())} or "ninguno")

if __name__ == "__main__":
    main()
