"""Escritura en la base: versiones, metricas, predicciones, factores, alertas, recomendaciones (RF-15, RF-17, RF-19)."""
import psycopg

def _etiqueta_libre(cn, tabla, base):
    et, n = base, 1
    while cn.execute(f"SELECT 1 FROM cds.{tabla} WHERE etiqueta_version = %s", (et,)).fetchone():
        n += 1; et = f"{base}-r{n}"
    return et

def registrar_dataset(cn, fecha_base, desde, hasta, n, huella):
    et = _etiqueta_libre(cn, "version_dataset", f"ds-{fecha_base:%Y.%m.%d}")
    return cn.execute(
        "INSERT INTO cds.version_dataset (etiqueta_version, rango_historial_ini, rango_historial_fin, num_registros, hash_contenido) "
        "VALUES (%s,%s,%s,%s,%s) RETURNING id_version_dataset", (et, desde, hasta, n, huella)).fetchone()[0], et

def registrar_modelo(cn, id_ds, codigo, nombre, es_baseline, fecha_base):
    """El baseline es unico por diseno (indice uq_modelo_baseline): se conserva la fila y se reapunta al dataset nuevo."""
    if es_baseline:
        fila = cn.execute("SELECT id_version_modelo, etiqueta_version FROM cds.version_modelo WHERE es_baseline").fetchone()
        if fila:
            cn.execute("UPDATE cds.version_modelo SET id_version_dataset=%s, fecha_entrenamiento=CURRENT_TIMESTAMP, "
                       "nombre_algoritmo=%s WHERE id_version_modelo=%s", (id_ds, nombre, fila[0]))
            return fila[0], fila[1]
    et = _etiqueta_libre(cn, "version_modelo", f"mdl-{codigo}-{fecha_base:%Y%m%d}")
    return cn.execute(
        "INSERT INTO cds.version_modelo (id_version_dataset, etiqueta_version, nombre_algoritmo, es_baseline, estado_operacion) "
        "VALUES (%s,%s,%s,%s,'en entrenamiento') RETURNING id_version_modelo", (id_ds, et, nombre, es_baseline)).fetchone()[0], et

def registrar_metricas(cn, id_modelo, por_conjunto):
    """por_conjunto: {'entrenamiento': {...}, 'validacion': {...}, 'prueba': {...}} (RF-15)."""
    for conjunto, m in por_conjunto.items():
        for nombre, valor in m.items():
            cn.execute(
                "INSERT INTO cds.metrica_modelo (id_version_modelo, nombre_metrica, valor_metrica, tipo_conjunto) "
                "VALUES (%s,%s,%s,%s) ON CONFLICT (id_version_modelo, nombre_metrica, tipo_conjunto) "
                "DO UPDATE SET valor_metrica = EXCLUDED.valor_metrica",
                (id_modelo, nombre, None if valor != valor else round(valor, 4), conjunto))

def cerrar_evaluacion(cn, id_modelo, supera, justificacion, produccion):
    if produccion:      # IR-3: la version anterior se retira (no se elimina); el indice unico exige hacerlo antes
        cn.execute("UPDATE cds.version_modelo SET estado_operacion='retirada' "
                   "WHERE estado_operacion='en produccion' AND id_version_modelo <> %s", (id_modelo,))
    cn.execute("UPDATE cds.version_modelo SET supera_baseline=%s, justificacion_seleccion=%s, "
               "estado_operacion=%s WHERE id_version_modelo=%s",
               (supera, justificacion[:500], "en produccion" if produccion else "evaluada", id_modelo))

def insertar_prediccion(cn, id_modelo, fila, demanda, ic_inf, ic_sup, horizonte, factores):
    id_p = cn.execute(
        "INSERT INTO cds.prediccion (id_version_modelo,id_fecha,id_franja,id_tramo,id_servicio,demanda_predicha,"
        "ic_inferior,ic_superior,dias_horizonte) VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s) RETURNING id_prediccion",
        (id_modelo, int(fila["id_fecha"]), int(fila["id_franja"]), int(fila["id_tramo"]), int(fila["id_servicio"]),
         demanda, ic_inf, ic_sup, horizonte)).fetchone()[0]
    for orden, (nombre, contrib) in enumerate(factores, start=1):
        cn.execute("INSERT INTO cds.factor_prediccion (id_prediccion,nombre_factor,contribucion,orden_contribucion) "
                   "VALUES (%s,%s,%s,%s)", (id_p, nombre, contrib, orden))
    return id_p

def parametro_vigente(cn, regla, nombre):
    return cn.execute("SELECT id_parametro_regla, valor_parametro FROM cds.parametro_regla "
                      "WHERE cod_regla=%s AND nombre_parametro=%s AND vigente_hasta IS NULL", (regla, nombre)).fetchone()

def insertar_alerta(cn, id_pred, tipo, valor, id_param, texto, es_accionable):
    id_a = cn.execute("INSERT INTO cds.alerta (id_prediccion,tipo_alerta,valor_evaluado,id_parametro_regla) "
                      "VALUES (%s,%s,%s,%s) RETURNING id_alerta", (id_pred, tipo, round(valor, 2), id_param)).fetchone()[0]
    cn.execute("INSERT INTO cds.recomendacion (id_alerta,texto_recomendacion,es_accionable) VALUES (%s,%s,%s)",
               (id_a, texto[:500], es_accionable))
    return id_a

def vencer_alertas_superadas(cn):
    """Una alerta activa cuya prediccion fue reemplazada por una mas reciente deja de estar vigente."""
    return cn.execute("""
        UPDATE cds.alerta a SET estado_alerta = 'vencida'
        WHERE a.estado_alerta = 'activa'
          AND NOT EXISTS (SELECT 1 FROM cds.v_prediccion_vigente v WHERE v.id_prediccion = a.id_prediccion)
        """).rowcount
