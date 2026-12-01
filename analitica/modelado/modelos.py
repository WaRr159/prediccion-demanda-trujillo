"""Baseline (RF-13), candidatos (RF-14), metricas (RF-15), intervalo (RF-16) y factores (RF-19)."""
import numpy as np
import pandas as pd
from sklearn.compose import ColumnTransformer
from sklearn.ensemble import HistGradientBoostingRegressor, RandomForestRegressor
from sklearn.linear_model import Ridge
from sklearn.pipeline import make_pipeline
from sklearn.preprocessing import OneHotEncoder, StandardScaler

from datos import FEATURES, FEATURES_CAT, FEATURES_NUM, GRUPOS
from config import SEMILLA

# ---------------------------------------------------------------------------------------------- baseline
class Baseline:
    """Replica el metodo actual: promedio historico por franja, ruta (tramo) y dia de la semana.
    Se agrega el servicio cuando hay >= 3 observaciones; si no, se degrada a niveles mas generales."""
    nombre = "Promedio histórico por franja, tramo y día de la semana"
    MIN_OBS = 3

    def fit(self, df, y):
        d = df.assign(y=np.asarray(y))
        self.n0 = d["y"].mean()
        def tabla(llaves):
            g = d.groupby(llaves)["y"].agg(["mean", "count"])
            return g[g["count"] >= self.MIN_OBS]["mean"].to_dict()
        self.t1 = tabla(["id_tramo", "id_servicio", "hora_ini", "dow"])
        self.t2 = tabla(["id_tramo", "hora_ini", "dow"])
        self.t3 = tabla(["id_tramo", "dow"])
        return self

    def predict(self, df):
        out = []
        for tr, sv, h, w in zip(df["id_tramo"], df["id_servicio"], df["hora_ini"], df["dow"]):
            v = self.t1.get((tr, sv, h, w))
            if v is None: v = self.t2.get((tr, h, w))
            if v is None: v = self.t3.get((tr, w), self.n0)
            out.append(v)
        return np.asarray(out, dtype=float)

# ---------------------------------------------------------------------------------------------- candidatos
class LogRidge:
    """Candidato A: regresion lineal regularizada (Ridge) sobre log(1+demanda) con calendario e interacciones basicas."""
    nombre = "Regresión Ridge con variables de calendario"
    def fit(self, df, y):
        pre = ColumnTransformer([
            ("cat", OneHotEncoder(handle_unknown="ignore"), FEATURES_CAT + ["hora_ini"]),
            ("num", StandardScaler(), [c for c in FEATURES_NUM if c != "hora_ini"])])
        self.m = make_pipeline(pre, Ridge(alpha=3.0)).fit(df[FEATURES], np.log1p(np.asarray(y)))
        return self
    def predict(self, df):
        return np.clip(np.expm1(self.m.predict(df[FEATURES])), 0, None)

class Bosque:
    """Candidato B: bosque aleatorio."""
    nombre = "Bosque aleatorio"
    def fit(self, df, y):
        self.m = RandomForestRegressor(n_estimators=300, min_samples_leaf=3, max_features=0.7,
                                       n_jobs=-1, random_state=SEMILLA).fit(df[FEATURES], np.asarray(y))
        return self
    def predict(self, df):
        return np.clip(self.m.predict(df[FEATURES]), 0, None)

class ArbolPotenciado:
    """Candidato C: arbol potenciado por gradiente (HistGradientBoosting, perdida de Poisson: la demanda es un conteo)."""
    nombre = "Árbol potenciado por gradiente"
    def fit(self, df, y):
        mascara = [c in FEATURES_CAT for c in FEATURES]
        self.m = HistGradientBoostingRegressor(loss="poisson", learning_rate=0.06, max_iter=400, max_leaf_nodes=24,
                                               min_samples_leaf=20, l2_regularization=1.0,
                                               categorical_features=mascara, random_state=SEMILLA)
        self.m.fit(df[FEATURES], np.asarray(y))
        return self
    def predict(self, df):
        return np.clip(self.m.predict(df[FEATURES]), 0, None)

CANDIDATOS = {"ridge": LogRidge, "rf": Bosque, "hgb": ArbolPotenciado}

# ---------------------------------------------------------------------------------------------- metricas
def metricas(y, p):
    y, p = np.asarray(y, float), np.asarray(p, float)
    e = y - p
    pos = y > 0
    return {"MAE": float(np.mean(np.abs(e))),
            "RMSE": float(np.sqrt(np.mean(e ** 2))),
            "MAPE": float(np.mean(np.abs(e[pos]) / y[pos]) * 100) if pos.any() else float("nan"),
            "WAPE": float(np.sum(np.abs(e)) / max(np.sum(y), 1e-9) * 100)}

# ---------------------------------------------------------------------------------------------- intervalo
def calibrar_intervalo(y_val, p_val, nivel):
    """Conforme dividido con escala heterocedastica: |error| / sqrt(prediccion+1). Devuelve el cuantil q;
    el intervalo de una prediccion p es p +- q*sqrt(p+1)."""
    s = np.abs(np.asarray(y_val, float) - np.asarray(p_val, float)) / np.sqrt(np.asarray(p_val, float) + 1)
    n = len(s)
    return float(np.quantile(s, min(1.0, np.ceil((n + 1) * nivel) / n)))

def intervalo(p, q):
    p = np.asarray(p, float)
    h = q * np.sqrt(p + 1)
    return np.clip(p - h, 0, None), p + h

# ---------------------------------------------------------------------------------------------- factores
_ETIQ_DOW = {1: "lunes", 2: "martes", 3: "miércoles", 4: "jueves", 5: "viernes", 6: "sábado", 7: "domingo"}
_ETIQ_MES = {1: "enero", 2: "febrero", 3: "marzo", 4: "abril", 5: "mayo", 6: "junio", 7: "julio",
             8: "agosto", 9: "septiembre", 10: "octubre", 11: "noviembre", 12: "diciembre"}

def _etiqueta(grupo, fila, nombres):
    if grupo == "Día de la semana": return f"Día de la semana: {_ETIQ_DOW[int(fila['dow'])]}"
    if grupo == "Franja horaria":
        h = fila["hora_ini"]; return f"Franja horaria: {int(h):02d}:{int(round((h % 1) * 60)):02d}"
    if grupo == "Tramo de la ruta": return f"Tramo: {nombres['tramo'].get(int(fila['id_tramo']), fila['id_tramo'])}"
    if grupo == "Servicio": return f"Servicio: {nombres['servicio'].get(int(fila['id_servicio']), fila['id_servicio'])}"
    if grupo.startswith("Feriado"):
        if fila["es_feriado"]: return "Feriado nacional"
        if fila["es_vispera"]: return "Víspera de feriado"
        if fila["es_post"]: return "Día posterior a feriado"
        if fila["es_largo"]: return "Fin de semana largo"
        return "Sin feriado cercano"
    if grupo == "Vacaciones escolares": return "Vacaciones escolares" if fila["es_vacacion"] else "Periodo escolar"
    if grupo == "Mes del año": return f"Mes: {_ETIQ_MES[int(fila['mes'])]}"
    if grupo == "Tendencia de largo plazo": return "Tendencia de largo plazo"
    if grupo == "Servicio de paso": return "Servicio de paso" if fila["es_paso"] else "Servicio que inicia en Trujillo"
    return grupo

def factores(modelo, df_pred, df_fondo, nombres, top=5, n_fondo=25):
    """Contribucion de cada grupo de variables a la prediccion: prediccion - promedio de las predicciones
    al reemplazar ese grupo por valores observados en el entrenamiento (efecto marginal, en pasajeros).
    No es una descomposicion aditiva exacta; ordena los factores por magnitud (RF-20)."""
    rng = np.random.default_rng(SEMILLA)
    fondo = df_fondo.sample(min(n_fondo, len(df_fondo)), random_state=SEMILLA).reset_index(drop=True)
    base = modelo.predict(df_pred)
    contrib = {}
    for g, cols in GRUPOS.items():
        acum = np.zeros(len(df_pred))
        for i in range(len(fondo)):
            alt = df_pred.copy()
            for c in cols: alt[c] = fondo.loc[i, c]
            acum += modelo.predict(alt)
        contrib[g] = base - acum / len(fondo)
    out = []
    for k in range(len(df_pred)):
        fila = df_pred.iloc[k]
        lista = sorted(((g, float(contrib[g][k])) for g in GRUPOS), key=lambda t: -abs(t[1]))[:top]
        out.append([(_etiqueta(g, fila, nombres)[:60], round(c, 4)) for g, c in lista])
    return out
