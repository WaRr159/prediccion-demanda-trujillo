"""Configuracion del subsistema analitico (modelado). Mismas variables de entorno que la ingesta."""
import os

def conexion():
    clave = os.environ.get("DB_PASSWORD")
    if not clave:
        raise SystemExit("Falta la variable de entorno DB_PASSWORD (contraseña del usuario cds_pipeline).")
    return dict(host=os.environ.get("DB_HOST", "localhost"), port=int(os.environ.get("DB_PORT", "5432")),
                dbname=os.environ.get("DB_NAME", "cruzdelsur"), user=os.environ.get("DB_USER", "cds_pipeline"),
                password=clave)

# --- Supuestos de diseno del modelado (NO provienen del SRS; ver LEEME) ---------------------------------
DIAS_VALIDACION = 90          # particion temporal: ultimos 90 dias = prueba, los 90 previos = validacion
NIVEL_IC = 0.90               # nivel del intervalo de confianza (RF-16 no fija el nivel)
SEMILLA = 2026
