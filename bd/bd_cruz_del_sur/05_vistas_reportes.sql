-- ============================================================================
--  05_vistas_reportes.sql — Los diez reportes del Diseño de BD como vistas
--
--  Cada vista corresponde a un reporte R-01 a R-10 e indica el requisito
--  funcional que satisface. Exponer los reportes como vistas permite que el
--  tablero consuma SQL estable aunque el modelo físico evolucione, lo que es
--  coherente con el patrón Repository del Diseño Arquitectónico.
-- ============================================================================

-- Fuerza la codificacion del cliente. Sin esto, psql en Windows usa la pagina
-- de codigos de la consola (cp1252/cp850) y los acentos y la ñ de este archivo
-- llegarian corruptos o provocarian un error de secuencia de bytes invalida.
SET client_encoding = 'UTF8';

SET search_path TO cds, public;

-- ── Vista de apoyo: agregado por franja ───────────────────────────────────
-- Diseño Arquitectónico 9.2: "Las consultas del tablero operan sobre una
-- vista agregada por franja, evitando el recorrido del detalle de boletos".
CREATE OR REPLACE VIEW v_demanda_franja AS
SELECT  h.id_fecha,
        h.id_franja,
        h.id_tramo,
        h.id_servicio,
        COUNT(*)                          AS salidas,
        SUM(h.boletos_vendidos)           AS boletos_vendidos,
        SUM(h.asientos_disponibles)       AS asientos_disponibles,
        ROUND(AVG(h.ocupacion_pct), 2)    AS ocupacion_promedio_pct,
        SUM(CASE WHEN h.flag_demanda_censurada THEN 1 ELSE 0 END) AS salidas_censuradas
FROM hecho_salida_tramo h
GROUP BY h.id_fecha, h.id_franja, h.id_tramo, h.id_servicio;

COMMENT ON VIEW v_demanda_franja IS 'RNF-06. Agregado por franja para evitar el recorrido del detalle en las consultas del tablero.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  R-01 — Predicción de demanda por franja y tramo      RF-10 RF-21 RF-22  ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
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
        p.timestamp_generacion,                -- RNF-10: vigencia del dato
        vm.etiqueta_version                    AS version_modelo,
        -- Clave con la que la fila seleccionada abre el reporte R-02 de esa
        -- prediccion y solo de esa. Va al final de la lista porque
        -- CREATE OR REPLACE VIEW solo admite columnas nuevas al final.
        p.id_prediccion
FROM prediccion p
JOIN dim_tiempo         t  ON t.id_fecha    = p.id_fecha
JOIN dim_franja_horaria f  ON f.id_franja   = p.id_franja
JOIN dim_tramo          tr ON tr.id_tramo   = p.id_tramo
JOIN dim_ruta           r  ON r.id_ruta     = tr.id_ruta
JOIN dim_servicio       s  ON s.id_servicio = p.id_servicio
JOIN version_modelo     vm ON vm.id_version_modelo = p.id_version_modelo;

COMMENT ON VIEW r01_prediccion_demanda IS
  'R-01. Pantalla principal del coordinador de ruta. Filtros previstos: fecha, ruta, franja. '
  'id_prediccion no es un campo que se muestre: es la clave con la que la fila seleccionada '
  'abre el reporte R-02 de esa prediccion y solo de esa. Sin ella, filtrar R-02 por fecha, '
  'franja y ruta devuelve los factores de todos los tramos mezclados.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  R-02 — Detalle explicativo de una predicción   RF-13 RF-14 RF-15 RNF-07 ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
CREATE OR REPLACE VIEW r02_factores_prediccion AS
SELECT  fp.id_prediccion,
        t.fecha,
        f.etiqueta_franja        AS franja,
        r.cod_ruta               AS ruta,
        fp.orden_contribucion,
        fp.nombre_factor,
        fp.contribucion,
        ROUND(fp.contribucion * 100
              / NULLIF(SUM(ABS(fp.contribucion)) OVER (PARTITION BY fp.id_prediccion), 0), 2)
                                 AS contribucion_relativa_pct
FROM factor_prediccion fp
JOIN prediccion         p  ON p.id_prediccion = fp.id_prediccion
JOIN dim_tiempo         t  ON t.id_fecha      = p.id_fecha
JOIN dim_franja_horaria f  ON f.id_franja     = p.id_franja
JOIN dim_tramo          tr ON tr.id_tramo     = p.id_tramo
JOIN dim_ruta           r  ON r.id_ruta       = tr.id_ruta;

COMMENT ON VIEW r02_factores_prediccion IS 'R-02. Panel lateral en la misma pantalla de consulta, sin navegación adicional (RNF-07).';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  R-03 — Bandeja de alertas activas    RF-16..RF-20 RF-24                 ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
CREATE OR REPLACE VIEW r03_bandeja_alertas AS
SELECT  a.id_alerta,
        a.tipo_alerta,
        a.estado_alerta,
        t.fecha,
        f.etiqueta_franja          AS franja,
        r.cod_ruta                 AS ruta,
        tr.terminal_origen || ' - ' || tr.terminal_destino AS tramo,
        a.valor_evaluado,
        pr.cod_regla               AS regla_aplicada,
        pr.valor_parametro         AS umbral_evaluado,
        rec.texto_recomendacion,
        rec.es_accionable,
        CASE WHEN rec.es_accionable
             THEN 'Admite decisión de programación'
             ELSE 'Servicio de paso: no reprogramable por la agencia (RN-05)'
        END                        AS nota_accionabilidad,
        d.clasificacion            AS decision_registrada,
        a.timestamp_deteccion,
        -- Clave con la que el formulario de decision registra la respuesta del
        -- coordinador (RF-25). Va al final porque CREATE OR REPLACE VIEW solo
        -- admite columnas nuevas al final.
        rec.id_recomendacion
FROM alerta a
JOIN prediccion         p   ON p.id_prediccion = a.id_prediccion
JOIN dim_tiempo         t   ON t.id_fecha      = p.id_fecha
JOIN dim_franja_horaria f   ON f.id_franja     = p.id_franja
JOIN dim_tramo          tr  ON tr.id_tramo     = p.id_tramo
JOIN dim_ruta           r   ON r.id_ruta       = tr.id_ruta
JOIN parametro_regla    pr  ON pr.id_parametro_regla = a.id_parametro_regla
LEFT JOIN recomendacion rec ON rec.id_alerta   = a.id_alerta
LEFT JOIN decision      d   ON d.id_recomendacion = rec.id_recomendacion;

COMMENT ON VIEW r03_bandeja_alertas IS 'R-03. Muestra el umbral con el que se evaluó cada alerta, de modo que siga siendo interpretable tras una recalibración.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  R-04 — Comparativo predicho frente a real            RF-23              ║
-- ║  La unión se resuelve por dimensiones conformadas, no por clave foránea. ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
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
FROM prediccion p
JOIN hecho_salida_tramo h  ON h.id_fecha    = p.id_fecha
                          AND h.id_franja   = p.id_franja
                          AND h.id_tramo    = p.id_tramo
                          AND h.id_servicio = p.id_servicio
JOIN dim_tiempo         t  ON t.id_fecha    = p.id_fecha
JOIN dim_franja_horaria f  ON f.id_franja   = p.id_franja
JOIN dim_tramo          tr ON tr.id_tramo   = p.id_tramo
JOIN dim_ruta           r  ON r.id_ruta     = tr.id_ruta
JOIN dim_servicio       s  ON s.id_servicio = p.id_servicio;

COMMENT ON VIEW r04_predicho_vs_real IS
  'R-04. La desviación porcentual es NULL cuando la demanda real es cero: el error porcentual es indefinido en ese caso. '
  'Es la razón por la que el SRS advierte que el MAPE no es adecuado como métrica única.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  R-05 — Indicador semanal de adopción          RF-25 RF-26 RF-28         ║
-- ║  Verificación de la meta del 70 % del objetivo de negocio.               ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
CREATE OR REPLACE VIEW r05_adopcion_semanal AS
SELECT  DATE_TRUNC('week', t.fecha)::DATE                       AS semana,
        COUNT(*) FILTER (WHERE rec.es_accionable)               AS recomendaciones_accionables,
        COUNT(d.id_decision)                                    AS decisiones_registradas,
        COUNT(*) FILTER (WHERE rec.es_accionable
                           AND d.id_decision IS NULL)           AS pendientes_de_decision,
        COUNT(*) FILTER (WHERE d.clasificacion = 'aceptada')    AS aceptadas,
        COUNT(*) FILTER (WHERE d.clasificacion = 'ajustada')    AS ajustadas,
        COUNT(*) FILTER (WHERE d.clasificacion = 'descartada')  AS descartadas,
        -- Denominador: solo las accionables. Incluir las de servicios de paso
        -- bajaría artificialmente el indicador, porque no admiten decisión.
        ROUND(COUNT(d.id_decision) * 100.0
              / NULLIF(COUNT(*) FILTER (WHERE rec.es_accionable), 0), 1)
                                                                AS adopcion_pct,
        70.0                                                    AS meta_pct
FROM recomendacion rec
JOIN alerta      a ON a.id_alerta      = rec.id_alerta
JOIN prediccion  p ON p.id_prediccion  = a.id_prediccion
JOIN dim_tiempo  t ON t.id_fecha       = p.id_fecha
LEFT JOIN decision d ON d.id_recomendacion = rec.id_recomendacion
GROUP BY DATE_TRUNC('week', t.fecha);

COMMENT ON VIEW r05_adopcion_semanal IS
  'R-05. El denominador cuenta solo recomendaciones accionables: las de servicios de paso no admiten decisión de programación (RN-05), '
  'e incluirlas haría que el indicador nunca alcanzara la meta del 70 %.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  R-06 — Desempeño y deriva del modelo                 RF-29 RF-30        ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
CREATE OR REPLACE VIEW r06_desempeno_modelo AS
SELECT  t.fecha,
        vm.etiqueta_version        AS version_modelo,
        vm.nombre_algoritmo,
        vm.estado_operacion,
        m.error_observado,
        m.error_validacion,
        m.ratio_deriva,
        m.senal_degradacion,
        CASE WHEN m.senal_degradacion
             THEN 'Degradación detectada: solicitar evaluación de reentrenamiento'
             ELSE 'Dentro del rango esperado'
        END                        AS diagnostico
FROM monitoreo_desempeno m
JOIN version_modelo vm ON vm.id_version_modelo = m.id_version_modelo
JOIN dim_tiempo     t  ON t.id_fecha           = m.id_fecha;

COMMENT ON VIEW r06_desempeno_modelo IS 'R-06. La señal solicita evaluar un reentrenamiento; no lo ejecuta. La decisión de reentrenar es humana.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  R-07 — Estado de las cargas de datos                 RF-05 RF-02 RF-03  ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
CREATE OR REPLACE VIEW r07_estado_cargas AS
SELECT  ec.id_ejecucion_carga,
        ec.fecha_hora_inicio,
        ec.fecha_hora_fin,
        ec.fecha_hora_fin - ec.fecha_hora_inicio AS duracion,
        ec.estado,
        ec.origen_datos,
        ec.registros_leidos,
        ec.registros_cargados,
        ec.registros_rechazados,
        ROUND(ec.registros_rechazados * 100.0
              / NULLIF(ec.registros_leidos, 0), 2) AS tasa_rechazo_pct,
        (SELECT STRING_AGG(DISTINCT rc.etapa_pipeline, ', ')
           FROM rechazo_carga rc
          WHERE rc.id_ejecucion_carga = ec.id_ejecucion_carga) AS etapas_con_rechazo
FROM ejecucion_carga ec;

COMMENT ON VIEW r07_estado_cargas IS 'R-07. Responde si la información del tablero está actualizada y si alguna carga presentó rechazos.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  R-08 — Comparativo de modelos frente al baseline   RF-07..RF-09 RF-31   ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
CREATE OR REPLACE VIEW r08_comparativo_modelos AS
SELECT  vm.etiqueta_version        AS version_modelo,
        vm.nombre_algoritmo,
        vm.es_baseline,
        vm.estado_operacion,
        vd.etiqueta_version        AS version_dataset,
        MAX(m.valor_metrica) FILTER (WHERE m.nombre_metrica='MAE'  AND m.tipo_conjunto='prueba') AS mae,
        MAX(m.valor_metrica) FILTER (WHERE m.nombre_metrica='RMSE' AND m.tipo_conjunto='prueba') AS rmse,
        MAX(m.valor_metrica) FILTER (WHERE m.nombre_metrica='MAPE' AND m.tipo_conjunto='prueba') AS mape,
        MAX(m.valor_metrica) FILTER (WHERE m.nombre_metrica='WAPE' AND m.tipo_conjunto='prueba') AS wape,
        vm.supera_baseline,
        vm.justificacion_seleccion
FROM version_modelo vm
JOIN version_dataset vd ON vd.id_version_dataset = vm.id_version_dataset
LEFT JOIN metrica_modelo m ON m.id_version_modelo = vm.id_version_modelo
GROUP BY vm.id_version_modelo, vm.etiqueta_version, vm.nombre_algoritmo,
         vm.es_baseline, vm.estado_operacion, vd.etiqueta_version,
         vm.supera_baseline, vm.justificacion_seleccion;

COMMENT ON VIEW r08_comparativo_modelos IS
  'R-08. El MAPE aparece como NULL cuando no es calculable. Esa columna vacía es la evidencia empírica '
  'que sustenta la observación del SRS sobre la inadecuación del MAPE como métrica única.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  R-09 — Ocupación y demanda censurada por ruta        RN-08 · E-01 E-09  ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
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
JOIN dim_tramo          tr ON tr.id_tramo  = h.id_tramo
JOIN dim_ruta           r  ON r.id_ruta    = tr.id_ruta
JOIN dim_franja_horaria f  ON f.id_franja  = h.id_franja
GROUP BY r.cod_ruta, tr.terminal_origen, tr.terminal_destino, f.etiqueta_franja;

COMMENT ON VIEW r09_censura_por_ruta IS
  'R-09. Identifica dónde la venta toca el techo de capacidad. En esas franjas la demanda registrada subestima la real, '
  'por lo que entrenar sin tratarlas enseñaría al modelo a subestimar precisamente las horas pico.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  R-10 — Cobertura de rutas elegibles                  RN-12 · E-01       ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
CREATE OR REPLACE VIEW r10_cobertura_rutas AS
SELECT  r.cod_ruta                 AS ruta,
        r.ciudad_origen,
        r.ciudad_destino,
        r.meses_historial,
        r.activa,
        r.elegible_modelo,
        (SELECT valor_parametro FROM parametro_regla
          WHERE cod_regla='RN-12' AND vigente_hasta IS NULL) AS umbral_meses,
        CASE
            WHEN NOT r.activa                THEN 'Excluida: ruta sin salidas activas'
            WHEN r.meses_historial < (SELECT valor_parametro FROM parametro_regla
                                       WHERE cod_regla='RN-12' AND vigente_hasta IS NULL)
                 THEN 'Excluida: historial insuficiente (RN-12)'
            ELSE 'Elegible para el modelo'
        END                        AS motivo,
        (SELECT COUNT(*) FROM dim_tramo t WHERE t.id_ruta = r.id_ruta) AS tramos
FROM dim_ruta r;

COMMENT ON VIEW r10_cobertura_rutas IS
  'R-10. Responde qué proporción de la operación cubre efectivamente el modelo. Insumo del entregable E-01.';


-- ── Permisos de lectura para el tablero ───────────────────────────────────
GRANT SELECT ON ALL TABLES IN SCHEMA cds TO cds_lectura;
