#!/usr/bin/env python3
"""
Entrenamiento, evaluacion, seleccion y prediccion a 7 dias (RF-13..RF-20, RF-05, RF-21).

    set DB_PASSWORD=...        (contraseña de cds_pipeline)
    python entrenar_y_predecir.py                       # fecha base = hoy
    python entrenar_y_predecir.py --fecha-base 2026-10-09
    python entrenar_y_predecir.py --fecha-base 2026-10-01 --retrospectivo   # sin alertas (reconstruccion historica)
    python entrenar_y_predecir.py --ensayo              # evalua y muestra resultados, sin escribir en la base

Con "fecha base" B se usan los datos con fecha < B. Se genera prediccion para B+1 .. B+7 (RN-10) sobre las
salidas que ya estan cargadas (programacion futura), solo en la ventana 06:30-22:30 (RN-04) y en rutas elegibles (RN-12).
Reentrenar = volver a ejecutar este script (RF-18): crea versiones nuevas y retira la anterior.
"""
import argparse, datetime as dt, sys, pathlib
import numpy as np, pandas as pd, psycopg
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from config import conexion, DIAS_VALIDACION, NIVEL_IC, SEMILLA
from datos import cargar_celdas, huella, FEATURES
from modelos import Baseline, CANDIDATOS, metricas, calibrar_intervalo, intervalo, factores
import registro as R
import alertas as AL
import anticipadas as AN

def bootstrap_por_dia(dias, d_abs, n=2000):
    """IC 95 % de la reduccion media del error absoluto (baseline - candidato), remuestreando dias completos."""
    rng = np.random.default_rng(SEMILLA)
    df = pd.DataFrame({"d": dias, "x": d_abs}).groupby("d")["x"].agg(["sum", "count"])
    s, c = df["sum"].to_numpy(), df["count"].to_numpy()
    idx = rng.integers(0, len(s), size=(n, len(s)))
    medias = s[idx].sum(axis=1) / c[idx].sum(axis=1)
    return float(np.quantile(medias, 0.025)), float(np.quantile(medias, 0.975))

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--fecha-base", default=dt.date.today().isoformat())
    ap.add_argument("--horizonte", type=int, default=7)
    ap.add_argument("--retrospectivo", action="store_true")
    ap.add_argument("--ensayo", action="store_true")
    ap.add_argument("--sin-anticipadas", action="store_true", help="no ajustar con la venta anticipada capturada")
    a = ap.parse_args()
    B = pd.Timestamp(a.fecha_base)
    params = conexion()
    H = min(a.horizonte, 7)                                           # RN-10

    print(f"Fecha base {B.date()} · horizonte {H} dias")
    # ------------------------------------------------------------------ datos
    # Se entrena hasta el dia anterior a la fecha base, pero nunca despues de la fecha de corte:
    # lo posterior son ventas anticipadas, no demanda (parche 16).
    with psycopg.connect(**params) as cn:
        corte = cn.execute("SELECT cds.fn_fecha_corte_definitiva()").fetchone()[0]
    hasta = min((B - pd.Timedelta(days=1)).date(), corte)
    if hasta < (B - pd.Timedelta(days=1)).date():
        print(f"Datos definitivos hasta {corte}: se entrena hasta esa fecha.")
    df = cargar_celdas(params, "2024-10-01", hasta)
    df = df[df["elegible"] == 1]                                       # RN-12
    if df.empty: raise SystemExit("No hay datos historicos de rutas elegibles antes de la fecha base.")
    ini_val, ini_prueba = B - pd.Timedelta(days=2 * DIAS_VALIDACION), B - pd.Timedelta(days=DIAS_VALIDACION)
    util = df[df["censurada"] == 0]                                    # RN-08: la demanda censurada no entrena
    tr = util[util["fecha"] < ini_val]
    va = util[(util["fecha"] >= ini_val) & (util["fecha"] < ini_prueba) & (util["en_ventana"] == 1)]
    te = util[(util["fecha"] >= ini_prueba) & (util["en_ventana"] == 1)]
    tr_v = tr[tr["en_ventana"] == 1]
    print(f"Celdas: entrenamiento {len(tr)} · validacion {len(va)} · prueba {len(te)} "
          f"· censuradas excluidas {int(df['censurada'].sum())}")

    # ------------------------------------------------------------------ evaluacion (RF-13, RF-14, RF-15)
    modelos = {"base": Baseline()}
    modelos.update({k: c() for k, c in CANDIDATOS.items()})
    res, ajustados = {}, {}
    for k, m in modelos.items():
        m.fit(tr, tr["boletos"]); ajustados[k] = m
        res[k] = {"entrenamiento": metricas(tr_v["boletos"], m.predict(tr_v)),
                  "validacion": metricas(va["boletos"], m.predict(va)),
                  "prueba": metricas(te["boletos"], m.predict(te))}
    print("\nWAPE % (entrenamiento / validacion / prueba)")
    for k in modelos:
        print(f"  {modelos[k].nombre[:52]:52s} {res[k]['entrenamiento']['WAPE']:6.2f} {res[k]['validacion']['WAPE']:6.2f} {res[k]['prueba']['WAPE']:6.2f}")

    # ------------------------------------------------------------------ seleccion y RN-11
    mejor = min(CANDIDATOS, key=lambda k: res[k]["validacion"]["WAPE"])
    e_base = np.abs(te["boletos"].to_numpy() - ajustados["base"].predict(te))
    sup = {}
    for k in CANDIDATOS:
        e_k = np.abs(te["boletos"].to_numpy() - ajustados[k].predict(te))
        lo, hi = bootstrap_por_dia(te["fecha"].to_numpy(), e_base - e_k)
        mejora_val = res["base"]["validacion"]["WAPE"] - res[k]["validacion"]["WAPE"]
        sup[k] = (mejora_val > 0 and lo > 0, lo, hi, mejora_val)
    elegido = mejor if sup[mejor][0] else "base"
    rel = (1 - res[mejor]["prueba"]["WAPE"] / res["base"]["prueba"]["WAPE"]) * 100
    print(f"\nMejor candidato en validacion: {modelos[mejor].nombre}. "
          f"Mejora en prueba {rel:.1f}% del WAPE; IC95% de la reduccion del error absoluto [{sup[mejor][1]:.3f}, {sup[mejor][2]:.3f}] pasajeros.")
    print(f"RN-11: {'SUPERA al baseline -> pasa a operacion' if elegido != 'base' else 'NO supera al baseline -> opera el baseline'}")

    # ------------------------------------------------------------------ intervalo (RF-16): calibrado con validacion
    q = calibrar_intervalo(va["boletos"], ajustados[elegido].predict(va), NIVEL_IC)
    pi, ps = intervalo(ajustados[elegido].predict(te), q)
    cobertura = float(np.mean((te["boletos"].to_numpy() >= pi) & (te["boletos"].to_numpy() <= ps)) * 100)
    print(f"Intervalo {NIVEL_IC:.0%}: cobertura observada en prueba {cobertura:.1f}%")

    # ------------------------------------------------------------------ modelo final: reajuste con todo < B
    final = (CANDIDATOS[elegido]() if elegido != "base" else Baseline()).fit(util, util["boletos"])
    hist = Baseline().fit(util, util["boletos"])                       # promedio historico de la franja (RN-07)

    # ------------------------------------------------------------------ celdas a predecir
    fut = cargar_celdas(params, (B + pd.Timedelta(days=1)).date(), (B + pd.Timedelta(days=H)).date())
    fut = fut[(fut["en_ventana"] == 1) & (fut["elegible"] == 1)] if not fut.empty else fut   # RN-04, RN-12
    print(f"Celdas a predecir: {len(fut)}")
    if fut.empty:
        print("AVISO: no hay salidas cargadas para el horizonte; cargue la programacion futura primero.")

    # ------------------------------------------------------------------ venta anticipada (capturas de la web)
    curva = None if a.sin_anticipadas else AN.cargar_curva()
    if not fut.empty:
        p_modelo = final.predict(fut)
        if curva:
            p_fut, vend_fut, ajustable = AN.ajustar(p_modelo, fut, corte, *curva)
            if curva[1].date() != B.date():
                print(f"AVISO: la ultima captura es del {curva[1].date()} y la fecha base {B.date()}: "
                      "los dias de anticipacion se cuentan desde la captura.")
            sub = p_fut > p_modelo + 1e-9
            print(f"Venta anticipada: {int(ajustable.sum())} celdas con venta registrada (buses que inician en Trujillo); "
                  f"{int(sub.sum())} predicciones suben, en total +{(p_fut - p_modelo).sum():.0f} pasajeros "
                  f"(vendido {vend_fut.sum():.0f}; modelo {p_modelo[ajustable].sum():.0f} -> {p_fut[ajustable].sum():.0f}).")
        else:
            p_fut, vend_fut = p_modelo, np.zeros(len(fut))
            print("Sin ajuste por venta anticipada" + (" (--sin-anticipadas)." if a.sin_anticipadas else
                  " (no existe capturas/curva_anticipacion.json)."))
    if a.ensayo:
        print("Ensayo: no se escribio nada en la base."); return

    with psycopg.connect(**params) as cn:
        nombres = {"tramo": dict(cn.execute("SELECT id_tramo, terminal_origen||' - '||terminal_destino FROM cds.dim_tramo").fetchall()),
                   "servicio": dict(cn.execute("SELECT id_servicio, cod_servicio FROM cds.dim_servicio").fetchall())}
        # --------------------------------------------------------------- versiones y metricas (RF-15, RF-17)
        id_ds, et_ds = R.registrar_dataset(cn, B.date(), df["fecha"].min().date(), df["fecha"].max().date(), len(util), huella(util))
        ids = {}
        for k, m in modelos.items():
            ids[k], et = R.registrar_modelo(cn, id_ds, k if k != "base" else "base", m.nombre, k == "base", B.date())
            R.registrar_metricas(cn, ids[k], res[k])
        for k in CANDIDATOS:
            ok, lo, hi, mv = sup[k]
            just = (f"WAPE prueba {res[k]['prueba']['WAPE']:.2f}% frente a {res['base']['prueba']['WAPE']:.2f}% del baseline; "
                    f"IC95% de la reduccion del error absoluto [{lo:.3f}, {hi:.3f}] pasajeros. "
                    + ("Supera al baseline (RN-11)." if ok else "No demuestra mejora medible frente al baseline (RN-11)."))
            if k == elegido: just = "Seleccionado: menor WAPE en validacion. " + just
            R.cerrar_evaluacion(cn, ids[k], ok, just, produccion=(k == elegido))
        if elegido == "base":
            R.cerrar_evaluacion(cn, ids["base"], None, "Ningun candidato supera al baseline: opera el modelo de referencia (RN-11).", True)
        else:
            cn.execute("UPDATE cds.version_modelo SET estado_operacion='evaluada', justificacion_seleccion="
                       "COALESCE(justificacion_seleccion,'Modelo de referencia (RF-13): criterio de aceptacion de los candidatos.') "
                       "WHERE id_version_modelo=%s AND estado_operacion <> 'en produccion'", (ids["base"],))
        id_prod = ids[elegido]

        # --------------------------------------------------------------- predicciones, factores, alertas
        n_pred = n_alertas = 0
        if not fut.empty:
            # El intervalo se calibra con el modelo; si la venta anticipada sube la prediccion, la banda se desplaza
            # con ella y su limite inferior nunca queda por debajo de lo ya vendido.
            p = p_fut; lo_, hi_ = intervalo(p_modelo, q)
            lo_, hi_ = lo_ + (p - p_modelo), hi_ + (p - p_modelo)
            lo_ = np.minimum(np.maximum(lo_, vend_fut), p); hi_ = np.maximum(hi_, p)
            fct = factores(final, fut[FEATURES], util[FEATURES], nombres)
            fct = [([(AN.FACTOR, round(float(p[i] - p_modelo[i]), 4))] + f[:4]) if p[i] - p_modelo[i] >= 0.5 else f
                   for i, f in enumerate(fct)]
            h_hist = hist.predict(fut)
            um = {"baja_pct": float(R.parametro_vigente(cn, "RN-06", "umbral_baja_demanda_pct")[1]),
                  "alta_pct": float(R.parametro_vigente(cn, "RN-07", "umbral_alta_demanda_pct")[1]),
                  "censura_pct": float(R.parametro_vigente(cn, "RN-08", "umbral_censura_pct")[1])}
            for i in range(len(fut)):
                f = fut.iloc[i]
                dias = int((f["fecha"] - B).days)
                id_p = R.insertar_prediccion(cn, id_prod, f, round(float(p[i]), 2), round(float(lo_[i]), 2), round(float(hi_[i]), 2), dias, fct[i])
                n_pred += 1
                if not a.retrospectivo:
                    ev = AL.evaluar(f, float(p[i]), float(h_hist[i]), um)
                    if ev:
                        tipo, valor, regla, nombre_p, texto, accionable = ev
                        id_param = R.parametro_vigente(cn, regla, nombre_p)[0]
                        R.insertar_alerta(cn, id_p, tipo, valor, id_param, texto, accionable); n_alertas += 1
            vencidas = R.vencer_alertas_superadas(cn)
        else:
            vencidas = 0
        cn.commit()
    print(f"\nRegistrado: dataset {et_ds} · modelo en produccion #{id_prod} ({modelos[elegido].nombre}) · "
          f"{n_pred} predicciones · {n_alertas} alertas · {vencidas} alertas anteriores vencidas")

if __name__ == "__main__":
    main()
