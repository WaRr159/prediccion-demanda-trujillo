"""Ajuste de la prediccion con la venta anticipada ya registrada (capturas de la web, ver capturas/consolidar_capturas.py).

El modelo aprende del historial definitivo (hasta la fecha de corte). Para las salidas futuras la base ya conoce
cuantos pasajes se vendieron al momento de la ultima consulta. Esa informacion se usa solo para SUBIR la prediccion:
  1. piso:       la demanda no puede ser menor que lo ya vendido;
  2. proyeccion: vendido / fraccion que suele estar vendida a d dias de la salida (curva_anticipacion.json),
                 mezclada con el modelo con peso = esa fraccion (cuanto mas cerca de la salida, mas pesa lo vendido).
No se aplica a servicios de paso (la cifra de la web no es confiable) ni a fechas con datos definitivos.
"""
import datetime as dt, json
from pathlib import Path
import numpy as np, pandas as pd

CURVA = Path(__file__).resolve().parents[1] / "capturas" / "curva_anticipacion.json"
FACTOR = "Ventas anticipadas ya registradas"

def cargar_curva(ruta=CURVA):
    """Devuelve (fraccion por dias de anticipacion, fecha de la ultima consulta) o None si no hay capturas."""
    if not Path(ruta).exists():
        return None
    d = json.loads(Path(ruta).read_text(encoding="utf-8"))
    return {int(k): float(v) for k, v in d["fraccion_vendida_por_dias"].items()}, pd.Timestamp(d["ultima_consulta"])

def ajustar(p, fut, corte, curva, consulta):
    """p: prediccion del modelo por celda; fut: celdas futuras (boletos = venta anticipada).
    Devuelve (prediccion ajustada, venta anticipada usada, mascara de celdas ajustables)."""
    p = np.asarray(p, float)
    vendidos = fut["boletos"].to_numpy(float)
    ajustable = ((fut["es_paso"].to_numpy() == 0)
                 & (fut["fecha"] > pd.Timestamp(corte)).to_numpy()
                 & (vendidos > 0))
    dias = (fut["fecha"] - consulta).dt.days.clip(lower=0, upper=max(curva)).to_numpy()
    frac = np.array([curva.get(int(d), curva[max(curva)]) for d in dias])
    proy = np.minimum(vendidos / frac, fut["cap_total"].to_numpy(float))
    mezcla = p + frac * (proy - p)
    ajustada = np.where(ajustable, np.maximum.reduce([p, vendidos, mezcla]), p)
    return ajustada, np.where(ajustable, vendidos, 0.0), ajustable
