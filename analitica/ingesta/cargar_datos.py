#!/usr/bin/env python3
"""
Carga de datos historicos (RF-01 .. RF-05, RF-12).

    set DB_PASSWORD=...        (contraseña de cds_pipeline)
    python cargar_datos.py --origen ..\\datos_origen --calendario ..\\calendario\\calendario_2024_2026.csv

Variables: DB_HOST (localhost) DB_PORT (5432) DB_NAME (cruzdelsur) DB_USER (cds_pipeline) DB_PASSWORD
           CDS_SAL_SEUDONIMO (opcional)
--solo-validar ejecuta todo el proceso y revierte al final: muestra que se cargaria sin tocar los datos.
"""
import argparse, sys, pathlib
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from config import conexion, sal_seudonimo
from conector_archivos import ConectorArchivos
from pipeline import Pipeline

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--origen", default="../datos_origen")
    ap.add_argument("--calendario", default="../calendario/calendario_2024_2026.csv")
    ap.add_argument("--solo-validar", action="store_true")
    a = ap.parse_args()
    p = Pipeline(ConectorArchivos(a.origen, a.calendario), conexion(), sal_seudonimo(), solo_validar=a.solo_validar)
    r = p.ejecutar()
    print("\n=== RESUMEN DE LA CARGA ===")
    print(f"Ejecucion #{r['id_ejecucion']}: {r['estado']} en {r['segundos']} s")
    print(f"Registros leidos: {p.leidos} | cargados: {p.cargados} | rechazados: {p.rechazados}")
    for (etapa, campo, motivo), n in sorted(p.conteo_rechazo.items()):
        print(f"  rechazo {etapa:13s} {campo:18s} {motivo:34s} {n}")
    sys.exit(0 if r["estado"] in ("exitosa", "parcial") else 1)

if __name__ == "__main__":
    main()
