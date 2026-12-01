"""Construccion del dataset de modelado a partir de la base (celda = fecha x franja x tramo x servicio)."""
import hashlib
import numpy as np
import pandas as pd
import psycopg

FEATURES_CAT = ["id_tramo", "id_servicio", "dow", "mes"]
FEATURES_NUM = ["es_paso", "hora_ini", "n_salidas", "cap_total", "trend",
                "es_feriado", "es_vispera", "es_post", "es_largo", "es_vacacion"]
FEATURES = FEATURES_CAT + FEATURES_NUM

# Grupos de variables para explicar cada prediccion (RF-19/RF-20): nombre visible -> columnas
GRUPOS = {
    "Día de la semana":        ["dow"],
    "Franja horaria":          ["hora_ini"],
    "Tramo de la ruta":        ["id_tramo"],
    "Servicio":                ["id_servicio", "cap_total", "n_salidas"],
    "Feriado, víspera o feriado largo": ["es_feriado", "es_vispera", "es_post", "es_largo"],
    "Vacaciones escolares":    ["es_vacacion"],
    "Mes del año":             ["mes"],
    "Tendencia de largo plazo": ["trend"],
    "Servicio de paso":        ["es_paso"],
}

SQL_CELDAS = """
SELECT t.fecha, h.id_franja, fr.hora_inicio, h.id_tramo, tr.id_ruta, r.cod_ruta, tr.orden_tramo,
       h.id_servicio, s.cod_servicio,
       COUNT(*)                                        AS n_salidas,
       SUM(h.boletos_vendidos)                         AS boletos,
       SUM(h.asientos_disponibles)                     AS asientos_comercializables,
       SUM(s.capacidad_asientos)                       AS cap_total,
       BOOL_OR(h.es_servicio_paso)                     AS es_paso,
       BOOL_OR(h.flag_demanda_censurada)               AS censurada,
       fr.en_ventana_operativa                         AS en_ventana,
       r.elegible_modelo                               AS elegible,
       t.id_fecha, t.dia_semana AS dow, t.mes,
       t.es_feriado, t.es_vacacion_escolar             AS es_vacacion
FROM cds.hecho_salida_tramo h
JOIN cds.dim_tiempo         t  ON t.id_fecha   = h.id_fecha
JOIN cds.dim_franja_horaria fr ON fr.id_franja = h.id_franja
JOIN cds.dim_tramo          tr ON tr.id_tramo  = h.id_tramo
JOIN cds.dim_ruta           r  ON r.id_ruta    = tr.id_ruta
JOIN cds.dim_servicio       s  ON s.id_servicio = h.id_servicio
WHERE t.fecha BETWEEN %s AND %s
GROUP BY t.fecha, t.id_fecha, t.dia_semana, t.mes, t.es_feriado, t.es_vacacion_escolar,
         h.id_franja, fr.hora_inicio, fr.en_ventana_operativa, h.id_tramo, tr.id_ruta, r.cod_ruta,
         tr.orden_tramo, r.elegible_modelo, h.id_servicio, s.cod_servicio
"""

def _calendario(params, desde, hasta):
    """Variables de calendario por dia (RF-11): feriado, vispera, post-feriado, feriado largo, vacaciones."""
    with psycopg.connect(**params) as cn:
        d = pd.DataFrame(cn.execute(
            "SELECT fecha, es_feriado, es_vacacion_escolar, es_fin_semana FROM cds.dim_tiempo "
            "WHERE fecha BETWEEN %s AND %s ORDER BY fecha",
            (desde - pd.Timedelta(days=3), hasta + pd.Timedelta(days=3))).fetchall(),
            columns=["fecha", "fer", "vac", "fds"])
    d["fecha"] = pd.to_datetime(d["fecha"])
    d = d.set_index("fecha")
    libre = (d["fer"] | d["fds"]).astype(int)
    # Feriado largo: dia libre (feriado o fin de semana) dentro de un bloque de >= 3 dias libres que contiene un feriado
    bloque = (libre != libre.shift()).cumsum()
    tam = libre.groupby(bloque).transform("sum")
    tiene_fer = d["fer"].astype(int).groupby(bloque).transform("max")
    d["es_largo"] = ((libre == 1) & (tam >= 3) & (tiene_fer == 1)).astype(int)
    d["es_vispera"] = d["fer"].shift(-1, fill_value=False).astype(int)
    d["es_post"] = d["fer"].shift(1, fill_value=False).astype(int)
    return d[["es_largo", "es_vispera", "es_post"]]

def cargar_celdas(params, desde, hasta, inicio_serie=pd.Timestamp("2024-10-01")):
    with psycopg.connect(**params) as cn:
        cur = cn.execute(SQL_CELDAS, (desde, hasta))
        cols = [c.name for c in cur.description]
        df = pd.DataFrame(cur.fetchall(), columns=cols)
    if df.empty:
        return df
    df["fecha"] = pd.to_datetime(df["fecha"])
    cal = _calendario(params, df["fecha"].min(), df["fecha"].max())
    df = df.join(cal, on="fecha")
    for c in ("es_paso", "censurada", "es_feriado", "es_vacacion", "en_ventana", "elegible"):
        df[c] = df[c].astype(int)
    for c in ("boletos", "asientos_comercializables", "cap_total", "n_salidas"):
        df[c] = df[c].astype(float)
    df["hora_ini"] = [h.hour + h.minute / 60 for h in df["hora_inicio"]]
    df["trend"] = (df["fecha"] - inicio_serie).dt.days / 365.0
    df["dow"] = df["dow"].astype(int); df["mes"] = df["mes"].astype(int)
    return df.sort_values(["fecha", "hora_ini", "id_tramo", "id_servicio"]).reset_index(drop=True)

def huella(df):
    """Hash del contenido del conjunto de entrenamiento (version_dataset.hash_contenido, RNF-08)."""
    base = df[["id_fecha", "id_franja", "id_tramo", "id_servicio", "boletos", "censurada"]].sort_values(
        ["id_fecha", "id_franja", "id_tramo", "id_servicio"]).to_csv(index=False).encode()
    return hashlib.sha256(base).hexdigest()
