"""RF-27: exporta los resultados a una hoja de calculo (.xlsx). Solo lee las vistas r01-r09 (usuario cds_pipeline o cds_lectura).
Uso: python exportar_resultados.py [--salida resultados.xlsx] [--desde AAAA-MM-DD]"""
import argparse, datetime as dt
import pandas as pd, psycopg
from config import conexion

HOJAS = {
    "Predicciones":       "SELECT * FROM cds.r01_prediccion_demanda WHERE fecha >= %(d)s ORDER BY fecha, franja, ruta, tramo",
    "Factores":           "SELECT * FROM cds.r02_factores_prediccion",
    "Alertas":            "SELECT * FROM cds.r03_bandeja_alertas",
    "Predicho vs real":   "SELECT * FROM cds.r04_predicho_vs_real WHERE fecha >= %(d)s ORDER BY fecha, franja, ruta, tramo",
    "Adopcion semanal":   "SELECT * FROM cds.r05_adopcion_semanal ORDER BY semana",
    "Desempeno modelo":   "SELECT * FROM cds.r06_desempeno_modelo ORDER BY fecha",
    "Cargas":             "SELECT * FROM cds.r07_estado_cargas",
    "Comparativo modelos":"SELECT * FROM cds.r08_comparativo_modelos",
}

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--salida", default=f"resultados_{dt.date.today():%Y%m%d}.xlsx")
    ap.add_argument("--desde", default="2000-01-01")
    a = ap.parse_args()
    with psycopg.connect(**conexion()) as cx, pd.ExcelWriter(a.salida, engine="openpyxl") as xw:
        for hoja, sql in HOJAS.items():
            with cx.cursor() as cur:
                cur.execute(sql, {"d": a.desde})
                cols = [c.name for c in cur.description]
                df = pd.DataFrame(cur.fetchall(), columns=cols)
            for c in df.columns:  # Excel no admite fechas con zona horaria
                if hasattr(df[c].dtype, "tz") and df[c].dtype.tz is not None:
                    df[c] = df[c].dt.tz_localize(None)
            df.to_excel(xw, sheet_name=hoja, index=False)
            ws = xw.sheets[hoja]; ws.freeze_panes = "A2"
            for i, c in enumerate(df.columns, 1):
                ancho = max([len(str(c))] + [len(str(v)) for v in df[c].head(200)]) + 2
                ws.column_dimensions[ws.cell(1, i).column_letter].width = min(ancho, 45)
            print(f"  {hoja}: {len(df)} filas")
    print("Archivo:", a.salida)

if __name__ == "__main__":
    main()
