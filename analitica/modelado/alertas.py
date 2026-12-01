"""Reglas de alerta y texto de las recomendaciones informativas (RF-04, RF-05, RF-21; RN-01, RN-05, RN-06, RN-07, RN-14).
Ninguna recomendacion propone ni menciona tarifas (RN-14) ni se ejecuta: la decision es del coordinador (RN-01)."""

def evaluar(fila, pred, hist, umbrales):
    """Devuelve (tipo, valor_evaluado, regla, nombre_parametro, texto, es_accionable) o None.
    umbrales: dict con baja_pct (RN-06), alta_pct (RN-07), censura_pct (RN-08, se reutiliza para disponibilidad)."""
    cap = float(fila["cap_total"])
    occ = pred * 100 / cap if cap else 0.0
    if fila["es_paso"]:
        # RN-05: los servicios de paso solo reciben alertas de disponibilidad; no se recomienda asignacion.
        if occ >= umbrales["censura_pct"]:
            restantes = max(0, int(fila["asientos_comercializables"] - fila["boletos"]))
            return ("disponibilidad insuficiente", occ, "RN-08", "umbral_censura_pct",
                    f"Servicio de paso: ocupación proyectada {occ:.0f}% de la capacidad; hoy quedan {restantes} "
                    f"asientos a la venta. La agencia no puede reprogramarlo (RN-05): solo se informa el riesgo "
                    f"de que no haya disponibilidad al llegar a Trujillo.", False)
        return None
    if hist and hist > 0 and pred >= hist * umbrales["alta_pct"] / 100:
        return ("alta demanda", pred * 100 / hist, "RN-07", "umbral_alta_demanda_pct",
                f"Demanda proyectada {pred:.0f} pasajeros, {pred * 100 / hist:.0f}% del promedio histórico de la franja "
                f"({hist:.0f}). Evaluar si la capacidad programada alcanza o si conviene reforzar la franja.", True)
    if occ < umbrales["baja_pct"]:
        return ("baja demanda", occ, "RN-06", "umbral_baja_demanda_pct",
                f"Ocupación proyectada {occ:.0f}% de la capacidad (umbral {umbrales['baja_pct']:.0f}%). "
                f"Evaluar si conviene mantener la frecuencia o reasignar la unidad.", True)
    return None
