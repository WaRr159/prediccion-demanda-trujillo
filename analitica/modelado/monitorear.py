#!/usr/bin/env python3
"""
Seguimiento del error y deteccion de degradacion (RF-30, RF-31).

    python monitorear.py            # evalua todas las fechas ya transcurridas con prediccion y demanda real

Para cada modelo con predicciones y cada fecha con demanda real observada calcula el WAPE de los ultimos 7 dias
(ventana movil, para no reaccionar a la variacion de un solo dia) sobre las salidas SIN demanda censurada, y lo compara
con el WAPE de validacion del modelo. La base calcula el ratio y marca la senal de degradacion cuando supera el umbral
vigente MON/umbral_deriva (fn_monitoreo_deriva). La senal recomienda evaluar un reentrenamiento: no lo ejecuta (RF-31).
"""
import sys, pathlib, datetime as dt
import numpy as np, pandas as pd, psycopg
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from config import conexion

SQL = """
SELECT p.id_version_modelo, t.fecha, t.id_fecha, p.demanda_predicha, h.boletos_vendidos
FROM cds.v_prediccion_vigente p
JOIN cds.hecho_salida_tramo h ON h.id_fecha=p.id_fecha AND h.id_franja=p.id_franja AND h.id_tramo=p.id_tramo
                              AND h.id_servicio=p.id_servicio
JOIN cds.dim_tiempo t ON t.id_fecha = p.id_fecha
WHERE t.fecha <= cds.fn_fecha_corte_definitiva() AND NOT h.flag_demanda_censurada
"""
# Solo se compara contra ventas DEFINITIVAS: despues de la fecha de corte la base guarda ventas
# anticipadas, que medirian un error falso (parche 16).

def main():
    with psycopg.connect(**conexion()) as cn:
        df = pd.DataFrame(cn.execute(SQL).fetchall(),
                          columns=["id_modelo", "fecha", "id_fecha", "pred", "real"])
        if df.empty:
            print("No hay predicciones con demanda real observada todavia."); return
        df["fecha"] = pd.to_datetime(df["fecha"]); df[["pred", "real"]] = df[["pred", "real"]].astype(float)
        n = 0
        for id_m, g in df.groupby("id_modelo"):
            wv = cn.execute("SELECT valor_metrica FROM cds.metrica_modelo WHERE id_version_modelo=%s "
                            "AND nombre_metrica='WAPE' AND tipo_conjunto='validacion'", (int(id_m),)).fetchone()
            if not wv or not wv[0]:
                print(f"Modelo #{id_m}: sin WAPE de validacion; se omite."); continue
            wv = float(wv[0])
            dias = sorted(g["fecha"].unique())
            for d in dias:
                v = g[(g["fecha"] <= d) & (g["fecha"] > d - pd.Timedelta(days=7))]
                obs = float(np.abs(v["real"] - v["pred"]).sum() / max(v["real"].sum(), 1e-9) * 100)
                idf = int(g.loc[g["fecha"] == d, "id_fecha"].iloc[0])
                cn.execute("INSERT INTO cds.monitoreo_desempeno (id_version_modelo,id_fecha,error_observado,error_validacion,ratio_deriva) "
                           "VALUES (%s,%s,%s,%s,0) ON CONFLICT (id_version_modelo,id_fecha) DO UPDATE "
                           "SET error_observado=EXCLUDED.error_observado, error_validacion=EXCLUDED.error_validacion",
                           (int(id_m), idf, round(obs, 4), round(wv, 4)))
                n += 1
        cn.commit()
        print(f"Monitoreo registrado: {n} filas.")
        for r in cn.execute("SELECT fecha, version_modelo, error_observado, error_validacion, ratio_deriva, diagnostico "
                            "FROM cds.r06_desempeno_modelo ORDER BY fecha").fetchall():
            print(f"  {r[0]} {r[1]:20s} obs {float(r[2]):6.2f}%  val {float(r[3]):6.2f}%  ratio {float(r[4]):.3f}  {r[5]}")

if __name__ == "__main__":
    main()
