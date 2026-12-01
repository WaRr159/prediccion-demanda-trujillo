"""
C1 · Etapas del patron Pipeline (Diseño Arquitectonico, seccion 8): validacion, limpieza,
seudonimizacion (RN-13) y deduplicacion. Cada etapa devuelve el registro o un Rechazo.
Los rechazos NUNCA contienen valores de campos: solo archivo, fila, campo y codigo del motivo.
"""
import datetime as dt, hashlib, hmac, re

RE_HORA   = re.compile(r"^([01]\d|2[0-3]):[0-5]\d$")
RE_CORREO = re.compile(r"^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$")
import os
# Codigos de pais aceptados (sin ellos "+51"+8 digitos seria ambiguo: codigo de 1 digito + 9 digitos).
# Se pueden ampliar con la variable de entorno CDS_CODIGOS_PAIS="51,56,57,..."
CODIGOS_PAIS = sorted(os.environ.get("CDS_CODIGOS_PAIS", "1,34,39,44,49,51,52,54,55,56,57,58,591,593,595,598").split(","),
                      key=len, reverse=True)
RE_TEL    = re.compile(r"^\+(?:" + "|".join(c.strip() for c in CODIGOS_PAIS) + r")[0-9]{9}$")   # codigo de pais + 9 digitos
RE_DNI    = re.compile(r"^[0-9]{8}$")

class Rechazo(Exception):
    def __init__(self, etapa, campo, motivo):
        self.etapa, self.campo, self.motivo = etapa, campo, motivo

def _f(r, k): return (r.get(k) or "").strip()

# ----------------------------------------------------------------- VALIDACION (RF-02)
def validar_programacion(r, cat):
    fecha = _fecha(_f(r, "fecha"), "fecha", cat)
    hora = _f(r, "hora_salida")
    if not RE_HORA.match(hora): raise Rechazo("validacion", "hora_salida", "formato_invalido")
    _catalogo(r, cat)
    try: asientos = int(_f(r, "asientos_comercializables"))
    except ValueError: raise Rechazo("validacion", "asientos_comercializables", "no_numerico")
    if asientos <= 0: raise Rechazo("validacion", "asientos_comercializables", "no_positivo")
    if asientos > cat["capacidad"][_f(r, "cod_servicio")]:
        raise Rechazo("validacion", "asientos_comercializables", "supera_capacidad")
    ant = _f(r, "boletos_anticipados")
    if ant:                                           # solo en programacion_futura.csv
        try: ant = int(ant)
        except ValueError: raise Rechazo("validacion", "boletos_anticipados", "no_numerico")
        if ant < 0 or ant > asientos: raise Rechazo("validacion", "boletos_anticipados", "fuera_de_rango")
    else:
        ant = None
    return fecha, hora, asientos, ant

def validar_boleto(r, cat):
    if not _f(r, "id_boleto"): raise Rechazo("validacion", "id_boleto", "vacio")
    fecha = _fecha(_f(r, "fecha_viaje"), "fecha_viaje", cat)
    hora = _f(r, "hora_salida")
    if not RE_HORA.match(hora): raise Rechazo("validacion", "hora_salida", "formato_invalido")
    _catalogo(r, cat)
    for campo in ("nombres", "apellido_paterno"):                       # obligatorios
        if not _f(r, campo): raise Rechazo("validacion", campo, "obligatorio_vacio")
    if not RE_CORREO.match(_f(r, "correo")): raise Rechazo("validacion", "correo", "formato_invalido")
    tel = re.sub(r"[ \-]", "", _f(r, "telefono"))
    if not RE_TEL.match(tel): raise Rechazo("validacion", "telefono", "formato_invalido")
    dni = _f(r, "dni")
    if dni and not RE_DNI.match(dni): raise Rechazo("validacion", "dni", "formato_invalido")   # opcional
    return fecha, hora

def _fecha(txt, campo, cat):
    try: d = dt.date.fromisoformat(txt)
    except ValueError: raise Rechazo("validacion", campo, "fecha_invalida")
    if not (cat["fecha_min"] <= d <= cat["fecha_max"]): raise Rechazo("validacion", campo, "fuera_de_dim_tiempo")
    return d

def _catalogo(r, cat):
    if _f(r, "cod_servicio") not in cat["capacidad"]: raise Rechazo("validacion", "cod_servicio", "no_existe_en_catalogo")
    if _f(r, "cod_ruta") not in cat["rutas"]: raise Rechazo("validacion", "cod_ruta", "no_existe_en_catalogo")
    if _f(r, "cod_agencia_origen") not in cat["agencias"]: raise Rechazo("validacion", "cod_agencia_origen", "no_existe_en_catalogo")
    try: tr = int(_f(r, "orden_tramo"))
    except ValueError: raise Rechazo("validacion", "orden_tramo", "no_numerico")
    if (_f(r, "cod_ruta"), tr) not in cat["tramos"]: raise Rechazo("validacion", "orden_tramo", "no_existe_en_ruta")

# ----------------------------------------------------------------- LIMPIEZA (RF-03)
def limpiar_boleto(r):
    """Normaliza formato. No altera el significado ni inventa valores."""
    return {
        "nombres": " ".join(_f(r, "nombres").upper().split()),
        "apellido_paterno": " ".join(_f(r, "apellido_paterno").upper().split()),
        "apellido_materno": " ".join(_f(r, "apellido_materno").upper().split()),
        "dni": _f(r, "dni"),
        "correo": _f(r, "correo").lower(),
        "telefono": re.sub(r"[ \-]", "", _f(r, "telefono")),
    }

# ----------------------------------------------------------------- SEUDONIMIZACION (RN-13)
def seudonimo(limpio, sal):
    """Token irreversible (HMAC-SHA256 con sal secreta). Sirve solo para detectar el mismo pasajero
    en la misma salida; vive en memoria durante la carga y NO se persiste. Despues de este punto
    los datos personales se descartan."""
    base = "|".join((limpio["dni"], limpio["correo"], limpio["telefono"]))
    return hmac.new(sal, base.encode("utf-8"), hashlib.sha256).digest()[:12]
