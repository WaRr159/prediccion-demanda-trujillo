#!/usr/bin/env python3
"""
Generador de datos FICTICIOS pero coherentes (Trujillo, piloto Cruz del Sur).

Produce los archivos de origen que consume la ingesta (RF-01):
  datos_origen/catalogos/{agencias,servicios,rutas,tramos}.csv
  datos_origen/programacion_salidas.csv      una fila por salida fisica y tramo
  datos_origen/ventas/ventas_AAAA-MM.csv     una fila por boleto y tramo (con datos personales)
  datos_origen/_control_generador.json       verdad de terreno para pruebas (NO es insumo)

Calibracion: calibracion/calibracion_excel.json (salidas observadas 9-15 oct 2026).
Calendario : calendario/calendario_2024_2026.csv (feriados y vacaciones del usuario).

SUPUESTOS (el Excel solo muestra ventas anticipadas de dias futuros, no ventas finales):
  - ocupacion media, factores por dia/hora/temporada, participacion por ruta y ruido: inventados.
  - capacidad por servicio: estimada del maximo observado (ver calibracion).
Todo es determinista con --semilla. Los DNI/telefonos/correos son aleatorios; los correos usan
dominios reservados (.example) para no apuntar a buzones reales.
"""
import argparse, csv, datetime as dt, json, math, pathlib, random, collections

# ---------------------------------------------------------------- catalogos
AGENCIAS = [("TRU","Terminal Trujillo - Av. Amazonas 437","Trujillo",1),
            ("LIM","Terminal Lima","Lima",0),("CHI","Terminal Chimbote","Chimbote",0),
            ("CHY","Terminal Chiclayo","Chiclayo",0),("PIU","Terminal Piura","Piura",0)]
RUTAS = [("TRU-LIM","Trujillo","Lima"),("TRU-CHI","Trujillo","Chimbote"),("TRU-CHY","Trujillo","Chiclayo"),
         ("TRU-PIU","Trujillo","Piura"),("TRU-PAC","Trujillo","Pacasmayo"),("TRU-HUA","Trujillo","Huaraz"),
         ("TRU-HUC","Trujillo","Huacho"),("TRU-CHE","Trujillo","Chepén")]
TRAMOS = [("TRU-LIM",1,"Trujillo","Chimbote"),("TRU-LIM",2,"Chimbote","Lima")] + \
         [(c,1,o,d) for c,o,d in RUTAS if c != "TRU-LIM"]
CAT_SERVICIO = {"SUI":"Suite","CSU":"Confort Suite","CON":"Confort","EVO":"Evolution"}

# ---------------------------------------------------------------- supuestos de demanda
BASE_SERV = {"EVO":0.62,"SUI":0.60,"CSU":0.62,"CON":0.48}
F_DOW   = {1:0.95,2:0.80,3:0.80,4:0.90,5:1.20,6:1.00,7:1.15}
F_RUTA  = {"TRU-LIM":1.12,"TRU-CHI":0.82,"TRU-PIU":1.00,"TRU-CHY":0.95,"TRU-HUC":0.72,
           "TRU-CHE":0.62,"TRU-PAC":0.62,"TRU-HUA":0.80}
F_TRAMO2 = 0.88
def f_hora(h):
    if h < 5: return 0.85
    if h < 9: return 0.95
    if h < 17: return 0.85
    if h < 19: return 1.0
    return 1.10
NOMBRES_M = "José Luis Carlos Juan Miguel Jorge Pedro César Víctor Manuel Diego Eduardo Fernando Ricardo Alberto Javier Raúl Héctor Óscar Julio Walter Henry Jhon Kevin Brayan Anderson Christian Gustavo Marco Percy Rafael Segundo Wilmer Elmer Edwin Segundo Alonso Renzo Sebastián Mateo".split()
NOMBRES_F = "María Rosa Carmen Ana Luz Elena Juana Sofía Patricia Gladys Milagros Rocío Karen Diana Lucía Mercedes Yesenia Flor Jackeline Silvia Betty Nancy Liliana Verónica Claudia Teresa Marisol Pilar Sara Fiorella Brenda Camila Valeria Daniela Gabriela Isabel Rosario Edith Noemí Yolanda".split()
APELLIDOS = "Quispe Flores Rodríguez Sánchez García Mendoza Ramírez Torres Vásquez Díaz Chávez Castillo Rojas Gonzales Huamán Ramos Pérez López Gutiérrez Reyes Cruz Vargas Salazar Paredes Cabrera Aguilar Silva Medina Espinoza Herrera Rivera Morales Castro Ortiz Valverde Alva Chong Angulo Rimarachín Zavaleta Cueva Lozano Benites Gamboa Pretell Vega Alayo Tello Ruiz Navarro Cáceres Vera León Campos Mejía Carranza Sandoval Bazán Terrones Linares Arroyo Cerna Namay Urbina Siccha Briones Barrantes Culquichicón".split()
CODIGOS_PAIS = [("+51",0.955),("+56",0.012),("+57",0.010),("+58",0.008),("+54",0.007),("+593",0.004),("+1",0.004)]
DOMINIOS = ["correo.example","mail.example","buzon.example","web.example"]

def sin_tilde(s):
    for a,b in zip("áéíóúüñÁÉÍÓÚÑ","aeiouunAEIOUN"): s = s.replace(a,b)
    return s

def temporada(fecha, feriados, vacaciones):
    """Factor de demanda por calendario (supuesto)."""
    f = 1.0
    d1, d2 = fecha + dt.timedelta(days=1), fecha - dt.timedelta(days=1)
    if fecha in feriados: f *= 1.12
    if d1 in feriados: f *= 1.18          # vispera
    if d2 in feriados: f *= 1.10          # retorno
    if fecha in vacaciones: f *= 1.10
    m, d = fecha.month, fecha.day
    if (m == 7 and 25 <= d <= 31) or (m == 12 and d >= 20) or (m == 1 and d <= 3): f *= 1.12
    if m in (1,2,3) and not (fecha in vacaciones): f *= 0.97
    if m == 2: f *= 0.95
    return f

def semana_santa(fecha, feriados):
    # miercoles a domingo de la semana del Jueves/Viernes Santo (marcados "Jueves Santo" en el calendario)
    return False

def construir_personas(rng, n):
    pass

class Pasajeros:
    def __init__(self, rng): self.rng = rng; self.n = 0
    def uno(self):
        r = self.rng; self.n += 1
        fem = r.random() < 0.48
        pool = NOMBRES_F if fem else NOMBRES_M
        nom = r.choice(pool) + (" " + r.choice(pool) if r.random() < 0.35 else "")
        ap1, ap2 = r.choice(APELLIDOS), (r.choice(APELLIDOS) if r.random() < 0.90 else "")
        dni = f"{r.randint(10000000, 79999999)}" if r.random() < 0.80 else ""      # DNI opcional
        cc = r.random(); acum = 0; pref = "+51"
        for c, p in CODIGOS_PAIS:
            acum += p
            if cc <= acum: pref = c; break
        tel = f"{pref}{r.randint(900000000, 999999999)}"
        base = sin_tilde((nom.split()[0] + "." + ap1).lower())
        correo = f"{base}{r.choice(['', str(r.randint(1,99)), str(r.randint(70,2005))])}@{r.choice(DOMINIOS)}"
        return [nom, ap1, ap2, dni, correo, tel]

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--calibracion", default="../calibracion/calibracion_excel.json")
    ap.add_argument("--calendario", default="../calendario/calendario_2024_2026.csv")
    ap.add_argument("--salida", default="../datos_origen")
    ap.add_argument("--desde", default="2024-10-01")
    ap.add_argument("--hasta", default="2026-10-08")
    ap.add_argument("--semilla", type=int, default=2026)
    ap.add_argument("--ruido", type=float, default=0.004, help="fraccion de boletos con defectos inyectados")
    a = ap.parse_args()
    rng = random.Random(a.semilla)
    cal = json.load(open(a.calibracion, encoding="utf-8"))
    out = pathlib.Path(a.salida); (out/"catalogos").mkdir(parents=True, exist_ok=True); (out/"ventas").mkdir(exist_ok=True)
    for f in (out/"ventas").glob("ventas_*.csv"): f.unlink()

    feriados, vacaciones = set(), set()
    with open(a.calendario, encoding="utf-8") as fh:
        for r in csv.DictReader(fh):
            d = dt.date.fromisoformat(r["fecha"])
            if r["es_feriado"] == "1": feriados.add(d)
            if r["es_vacacion_escolar"] == "1": vacaciones.add(d)

    capac = {k: v["capacidad_estimada"] for k, v in cal["servicios"].items()}
    def w(nombre, cab, filas):
        with open(out/"catalogos"/nombre, "w", newline="", encoding="utf-8") as fh:
            c = csv.writer(fh); c.writerow(cab); c.writerows(filas)
    w("agencias.csv", ["cod_agencia","nombre_agencia","ciudad","es_piloto"], AGENCIAS)
    w("servicios.csv", ["cod_servicio","categoria_servicio","capacidad_asientos"],
      [(k, CAT_SERVICIO[k], capac[k]) for k in CAT_SERVICIO])
    w("rutas.csv", ["cod_ruta","ciudad_origen","ciudad_destino"], RUTAS)
    w("tramos.csv", ["cod_ruta","orden_tramo","terminal_origen","terminal_destino"], TRAMOS)

    d0, d1 = dt.date.fromisoformat(a.desde), dt.date.fromisoformat(a.hasta)
    ndias = (d1 - d0).days + 1
    pas = Pasajeros(rng)
    prog_fh = open(out/"programacion_salidas.csv", "w", newline="", encoding="utf-8")
    prog = csv.writer(prog_fh)
    prog.writerow(["fecha","hora_salida","cod_servicio","cod_ruta","orden_tramo","cod_agencia_origen","asientos_comercializables"])
    CAB_V = ["id_boleto","fecha_venta","fecha_viaje","hora_salida","cod_servicio","cod_ruta","orden_tramo",
             "cod_agencia_origen","nombres","apellido_paterno","apellido_materno","dni","correo","telefono"]
    ctl = collections.Counter(); por_ruta = collections.Counter(); censuradas = 0; colisiones = 0
    n_bol = 0
    mes_actual, vfh, vw = None, None, None
    total_hechos = 0
    ruido_tipos = ["duplicado","sin_nombres","telefono_corto","correo_sin_arroba","ruta_desconocida",
                   "fecha_fuera_rango","dni_7_digitos","servicio_desconocido","apellido_vacio"]

    f = d0
    while f <= d1:
        k = (f - d0).days / max(1, ndias - 1)
        tendencia = 0.90 + 0.10 * k                    # el negocio crece suavemente (supuesto)
        plantilla = cal["plantillas_por_dia_semana"][str(f.isoweekday())]
        fs = temporada(f, feriados, vacaciones)
        vistos = set()
        buses = sorted(plantilla, key=lambda b: (b["hora"], b["servicio"]))
        for bus in buses:
            h, mi = map(int, bus["hora"].split(":"))
            hora = f"{h:02d}:{mi:02d}"
            cap = capac[bus["servicio"]]
            # bus con carga correlacionada entre sus tramos (misma salida fisica)
            ruido_bus = math.exp(rng.gauss(0, 0.10))
            for ruta in bus["rutas"]:
                if ruta == "TRU-HUA": continue
                tramos = [1, 2] if ruta == "TRU-LIM" else [1]
                prev_ids = []
                for tr in tramos:
                    clave = (f, hora, bus["servicio"], ruta, tr)
                    if clave in vistos: colisiones += 1; continue
                    vistos.add(clave)
                    occ = (BASE_SERV[bus["servicio"]] * F_DOW[f.isoweekday()] * f_hora(h) * F_RUTA[ruta] *
                           (F_TRAMO2 if tr == 2 else 1.0) * fs * tendencia * ruido_bus * math.exp(rng.gauss(0, 0.10)))
                    disp = cap - (rng.choice([0,0,0,1,2]) if rng.random() < 0.15 else 0)
                    bol = max(0, min(disp, int(round(occ * cap))))
                    if bol / cap * 100 >= 95: censuradas += 1
                    prog.writerow([f.isoformat(), hora, bus["servicio"], ruta, tr, bus["origen"], disp])
                    total_hechos += 1; por_ruta[ruta] += 1
                    # ---- boletos
                    mes = f.strftime("%Y-%m")
                    if mes != mes_actual:
                        if vfh: vfh.close()
                        vfh = open(out/"ventas"/f"ventas_{mes}.csv", "w", newline="", encoding="utf-8")
                        vw = csv.writer(vfh); vw.writerow(CAB_V); mes_actual = mes
                    ids = []
                    reuse = min(len(prev_ids), int(round(0.70 * bol))) if tr == 2 else 0
                    for i in range(bol):
                        if i < reuse:
                            idb, persona = prev_ids[i]
                        else:
                            n_bol += 1; idb = f"B{n_bol:08d}"; persona = pas.uno()
                        ids.append((idb, persona))
                        lead = min(rng.choice([0,0,1,1,2,3,5,7,10,14,21]), (f - d0).days if f > d0 else 0)
                        fila = [idb, (f - dt.timedelta(days=lead)).isoformat(), f.isoformat(), hora,
                                bus["servicio"], ruta, tr, bus["origen"]] + persona
                        ctl["boletos_validos"] += 1
                        # ---- ruido controlado (el boleto defectuoso se informa en el control)
                        if rng.random() < a.ruido:
                            t = rng.choice(ruido_tipos); fila2 = list(fila)
                            if t == "duplicado": vw.writerow(fila); ctl["dup_exacto"] += 1; ctl["duplicado"] += 1; vw.writerow(fila); continue
                            if t == "sin_nombres": fila2[8] = ""
                            elif t == "apellido_vacio": fila2[9] = ""
                            elif t == "telefono_corto": fila2[13] = "+51" + fila2[13][3:][:-1] if fila2[13].startswith("+51") else fila2[13][:-1]
                            elif t == "correo_sin_arroba": fila2[12] = fila2[12].replace("@", "")
                            elif t == "ruta_desconocida": fila2[5] = "TRU-XXX"
                            elif t == "fecha_fuera_rango": fila2[2] = "2027-02-30"
                            elif t == "dni_7_digitos": fila2[11] = "1234567"
                            elif t == "servicio_desconocido": fila2[4] = "ZZZ"
                            ctl["rechazables"] += 1; ctl["boletos_validos"] -= 1; ctl["rech_" + t] += 1
                            vw.writerow(fila2); continue
                        # ---- suciedad CORREGIBLE (limpieza): espacios, mayusculas, formato de telefono
                        if rng.random() < 0.03:
                            fila[8] = "  " + fila[8].upper() + " "; ctl["limpieza_nombre"] += 1
                        if rng.random() < 0.02:
                            fila[12] = fila[12].upper(); ctl["limpieza_correo"] += 1
                        if rng.random() < 0.03 and fila[13].startswith("+51"):
                            t = fila[13]; fila[13] = f"{t[:3]} {t[3:6]} {t[6:9]} {t[9:]}"; ctl["limpieza_telefono"] += 1
                        vw.writerow(fila)
                    prev_ids = ids
        f += dt.timedelta(days=1)
    prog_fh.close()
    if vfh: vfh.close()
    fut = pathlib.Path(a.calibracion).parent / "programacion_futura.csv"
    if fut.is_file():                                   # salidas futuras (Excel 9-15 oct 2026)
        import shutil; shutil.copy(fut, out / "programacion_futura.csv")
    ctl_out = {"semilla": a.semilla, "desde": a.desde, "hasta": a.hasta, "hechos_programados": total_hechos,
               "hechos_por_ruta": dict(por_ruta), "hechos_censurados_esperados": censuradas,
               "colisiones_omitidas": colisiones, "conteos": dict(ctl)}
    json.dump(ctl_out, open(out/"_control_generador.json", "w", encoding="utf-8"), ensure_ascii=False, indent=2)
    print(json.dumps(ctl_out, ensure_ascii=False, indent=2))

if __name__ == "__main__":
    main()
