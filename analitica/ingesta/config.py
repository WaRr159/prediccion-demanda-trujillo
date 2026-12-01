"""Configuracion por variables de entorno (nunca contrasenas en archivos)."""
import os

def conexion():
    clave = os.environ.get("DB_PASSWORD")
    if not clave:
        raise SystemExit("Falta la variable de entorno DB_PASSWORD (contraseña del usuario cds_pipeline).")
    return dict(host=os.environ.get("DB_HOST", "localhost"), port=int(os.environ.get("DB_PORT", "5432")),
                dbname=os.environ.get("DB_NAME", "cruzdelsur"), user=os.environ.get("DB_USER", "cds_pipeline"),
                password=clave)

def sal_seudonimo():
    """Sal secreta del seudonimo (RN-13). Si no se define, se genera una por ejecucion:
    los seudonimos solo sirven para detectar duplicados dentro de la carga y no se guardan."""
    s = os.environ.get("CDS_SAL_SEUDONIMO")
    if s:
        return s.encode("utf-8")
    return os.urandom(32)
