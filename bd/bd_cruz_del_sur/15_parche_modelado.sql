-- ============================================================================
--  15_parche_modelado.sql — Ajustes para operar con datos reales de carga y predicciones
--  Idempotente. Ejecutar como superusuario (postgres) DESPUES de 13_parche_ingesta.sql.
--
--  1. fn_recomendacion_accionable: la accionabilidad (RN-05) se decide con la salida de ESA
--     fecha y franja. La version anterior miraba cualquier salida del tramo y servicio en toda
--     la historia: con datos reales casi todo quedaba como "servicio de paso".
--  2. v_prediccion_vigente: la prediccion mas reciente por fecha, franja, tramo y servicio.
--     r01 y r04 la usan, de modo que reentrenar no duplica filas en el tablero.
--  3. r04: solo compara fechas ya transcurridas (las salidas futuras traen ventas anticipadas,
--     no la demanda final) y usa la prediccion vigente.
--  4. r09: la censura se mide solo sobre fechas transcurridas.
-- ============================================================================
SET client_encoding = 'UTF8';
SET search_path = cds, public;

-- 1 ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_recomendacion_accionable()
RETURNS TRIGGER AS $$
DECLARE
    v_es_paso BOOLEAN;
BEGIN
    SELECT BOOL_OR(h.es_servicio_paso) INTO v_es_paso
    FROM alerta a
    JOIN prediccion p ON p.id_prediccion = a.id_prediccion
    JOIN hecho_salida_tramo h
           ON h.id_fecha    = p.id_fecha
          AND h.id_franja   = p.id_franja
          AND h.id_tramo    = p.id_tramo
          AND h.id_servicio = p.id_servicio
    WHERE a.id_alerta = NEW.id_alerta;
    -- Si la salida aun no esta en el hecho, se respeta el valor informado por el proceso que genera la alerta.
    IF v_es_paso IS NOT NULL THEN
        NEW.es_accionable := NOT v_es_paso;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- 2 ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW v_prediccion_vigente AS
SELECT DISTINCT ON (p.id_fecha, p.id_franja, p.id_tramo, p.id_servicio) p.*
FROM prediccion p
ORDER BY p.id_fecha, p.id_franja, p.id_tramo, p.id_servicio, p.timestamp_generacion DESC, p.id_prediccion DESC;

CREATE OR REPLACE VIEW r01_prediccion_demanda AS
SELECT  t.fecha,
        f.etiqueta_franja                      AS franja,
        r.cod_ruta                             AS ruta,
        tr.terminal_origen || ' - ' || tr.terminal_destino AS tramo,
        s.cod_servicio                         AS servicio,
        p.demanda_predicha,
        p.ic_inferior,
        p.ic_superior,
        ROUND(p.demanda_predicha * 100 / s.capacidad_asientos, 2) AS ocupacion_estimada_pct,
        p.dias_horizonte,
        p.timestamp_generacion,
        vm.etiqueta_version                    AS version_modelo,
        p.id_prediccion,
        COALESCE(hh.es_servicio_paso, FALSE)   AS es_servicio_paso
FROM v_prediccion_vigente p
JOIN dim_tiempo         t  ON t.id_fecha    = p.id_fecha
JOIN dim_franja_horaria f  ON f.id_franja   = p.id_franja
JOIN dim_tramo          tr ON tr.id_tramo   = p.id_tramo
JOIN dim_ruta           r  ON r.id_ruta     = tr.id_ruta
JOIN dim_servicio       s  ON s.id_servicio = p.id_servicio
JOIN version_modelo     vm ON vm.id_version_modelo = p.id_version_modelo
LEFT JOIN hecho_salida_tramo hh ON hh.id_fecha = p.id_fecha AND hh.id_franja = p.id_franja
                               AND hh.id_tramo = p.id_tramo AND hh.id_servicio = p.id_servicio;

-- 3 ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW r04_predicho_vs_real AS
SELECT  t.fecha,
        f.etiqueta_franja        AS franja,
        r.cod_ruta               AS ruta,
        tr.terminal_origen || ' - ' || tr.terminal_destino AS tramo,
        s.cod_servicio           AS servicio,
        p.demanda_predicha,
        h.boletos_vendidos       AS demanda_real,
        ROUND(h.boletos_vendidos - p.demanda_predicha, 2)       AS desviacion_absoluta,
        ROUND(ABS(h.boletos_vendidos - p.demanda_predicha) * 100
              / NULLIF(h.boletos_vendidos, 0), 2)               AS desviacion_pct,
        h.flag_demanda_censurada,
        CASE WHEN h.flag_demanda_censurada
             THEN 'Demanda censurada: la venta mide capacidad, no demanda real (RN-08)'
             ELSE NULL
        END                      AS advertencia
FROM v_prediccion_vigente p
JOIN hecho_salida_tramo h  ON h.id_fecha    = p.id_fecha
                          AND h.id_franja   = p.id_franja
                          AND h.id_tramo    = p.id_tramo
                          AND h.id_servicio = p.id_servicio
JOIN dim_tiempo         t  ON t.id_fecha    = p.id_fecha
JOIN dim_franja_horaria f  ON f.id_franja   = p.id_franja
JOIN dim_tramo          tr ON tr.id_tramo   = p.id_tramo
JOIN dim_ruta           r  ON r.id_ruta     = tr.id_ruta
JOIN dim_servicio       s  ON s.id_servicio = p.id_servicio
WHERE t.fecha < CURRENT_DATE;

-- 4 ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW r09_censura_por_ruta AS
SELECT  r.cod_ruta                 AS ruta,
        tr.terminal_origen || ' - ' || tr.terminal_destino AS tramo,
        f.etiqueta_franja          AS franja,
        COUNT(*)                   AS salidas_totales,
        SUM(CASE WHEN h.flag_demanda_censurada THEN 1 ELSE 0 END) AS salidas_censuradas,
        ROUND(SUM(CASE WHEN h.flag_demanda_censurada THEN 1 ELSE 0 END) * 100.0
              / COUNT(*), 2)       AS censura_pct,
        ROUND(AVG(h.ocupacion_pct), 2) AS ocupacion_promedio_pct,
        SUM(h.boletos_vendidos)    AS boletos_vendidos
FROM hecho_salida_tramo h
JOIN dim_tiempo         t  ON t.id_fecha   = h.id_fecha AND t.fecha < CURRENT_DATE
JOIN dim_tramo          tr ON tr.id_tramo  = h.id_tramo
JOIN dim_ruta           r  ON r.id_ruta    = tr.id_ruta
JOIN dim_franja_horaria f  ON f.id_franja  = h.id_franja
GROUP BY r.cod_ruta, tr.terminal_origen, tr.terminal_destino, f.etiqueta_franja;

-- 5 ---------------------------------------------------------------------------
-- r05: una alerta 'vencida' (reemplazada por una prediccion mas nueva) sin decision no cuenta como pendiente.
CREATE OR REPLACE VIEW r05_adopcion_semanal AS
SELECT  DATE_TRUNC('week', t.fecha)::DATE                       AS semana,
        COUNT(*) FILTER (WHERE rec.es_accionable)               AS recomendaciones_accionables,
        COUNT(d.id_decision)                                    AS decisiones_registradas,
        COUNT(*) FILTER (WHERE rec.es_accionable
                           AND d.id_decision IS NULL)           AS pendientes_de_decision,
        COUNT(*) FILTER (WHERE d.clasificacion = 'aceptada')    AS aceptadas,
        COUNT(*) FILTER (WHERE d.clasificacion = 'ajustada')    AS ajustadas,
        COUNT(*) FILTER (WHERE d.clasificacion = 'descartada')  AS descartadas,
        ROUND(COUNT(d.id_decision) * 100.0
              / NULLIF(COUNT(*) FILTER (WHERE rec.es_accionable), 0), 1)
                                                                AS adopcion_pct,
        70.0                                                    AS meta_pct
FROM recomendacion rec
JOIN alerta      a ON a.id_alerta      = rec.id_alerta
JOIN prediccion  p ON p.id_prediccion  = a.id_prediccion
JOIN dim_tiempo  t ON t.id_fecha       = p.id_fecha
LEFT JOIN decision d ON d.id_recomendacion = rec.id_recomendacion
WHERE a.estado_alerta <> 'vencida' OR d.id_decision IS NOT NULL
GROUP BY DATE_TRUNC('week', t.fecha);

GRANT SELECT ON ALL TABLES IN SCHEMA cds TO cds_lectura;
\echo '15_parche_modelado aplicado.'
