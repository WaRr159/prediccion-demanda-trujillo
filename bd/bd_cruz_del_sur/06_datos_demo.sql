-- ============================================================================
--  06_datos_demo.sql — Datos de DEMOSTRACIÓN
--
--  ⚠ TODO LO QUE CARGA ESTE SCRIPT ES SINTÉTICO.
--
--  Los datos reales provienen del sistema de venta de boletos de Cruz del Sur
--  y se incorporan en la fase F1 (semanas 1 a 3), una vez confirmada la
--  modalidad de integración en la evaluación de viabilidad (entregable E-01).
--
--  Su propósito es permitir que el equipo pruebe el modelo, las reglas de
--  negocio y los reportes ANTES de disponer del histórico real. Para una
--  instalación de producción, NO ejecutar este script.
--
--  El patrón de demanda reproduce comportamientos conocidos del transporte
--  interprovincial (picos de mañana y de noche, mayor demanda en fin de
--  semana y vísperas de feriado) para que los reportes muestren algo
--  interpretable. Las cifras NO son datos de Cruz del Sur.
-- ============================================================================

-- Fuerza la codificacion del cliente. Sin esto, psql en Windows usa la pagina
-- de codigos de la consola (cp1252/cp850) y los acentos y la ñ de este archivo
-- llegarian corruptos o provocarian un error de secuencia de bytes invalida.
SET client_encoding = 'UTF8';

SET search_path TO cds, public;

-- Semilla fija: la generación es reproducible entre ejecuciones.
SELECT setseed(0.42);

-- ── Ejecución de carga que respalda los hechos ────────────────────────────
INSERT INTO ejecucion_carga (fecha_hora_inicio, fecha_hora_fin, estado,
                             origen_datos, registros_leidos, registros_cargados,
                             registros_rechazados)
VALUES (TIMESTAMP '2026-09-21 02:00', TIMESTAMP '2026-09-21 02:47', 'exitosa',
        'DEMO - datos sinteticos', 0, 0, 0);

-- ── Hechos: 120 días de historial sobre las rutas elegibles ───────────────
-- Solo franjas dentro de la ventana operativa (RN-04) y rutas elegibles (RN-12).
WITH carga AS (SELECT MAX(id_ejecucion_carga) AS id FROM ejecucion_carga),
base AS (
    SELECT  t.id_fecha,
            t.fecha,
            t.dia_semana,
            t.es_feriado,
            f.id_franja,
            f.hora_inicio,
            tr.id_tramo,
            tr.orden_tramo,
            r.cod_ruta,
            s.id_servicio,
            s.capacidad_asientos,
            a.id_agencia,
            EXTRACT(HOUR FROM f.hora_inicio)::INT AS hora
    FROM dim_tiempo         t
    CROSS JOIN dim_franja_horaria f
    JOIN dim_ruta           r  ON r.elegible_modelo
    JOIN dim_tramo          tr ON tr.id_ruta = r.id_ruta
    JOIN dim_servicio       s  ON s.cod_servicio = CASE
                                     WHEN r.cod_ruta = 'TRU-LIM' THEN 'SRV-B'
                                     ELSE 'SRV-A' END
    JOIN dim_agencia        a  ON a.cod_agencia = 'TRU'
    WHERE f.en_ventana_operativa
      AND t.fecha BETWEEN DATE '2026-05-25' AND DATE '2026-09-20'
      -- No todas las franjas tienen salida: se opera una de cada tres horas.
      AND EXTRACT(HOUR FROM f.hora_inicio)::INT % 3 = 0
),
demanda AS (
    SELECT  b.*,
            -- Perfil de demanda sintético:
            --   base por franja  + efecto día de semana + efecto feriado + ruido
            GREATEST(0, LEAST(b.capacidad_asientos,
                ROUND(
                    b.capacidad_asientos *
                    (   CASE WHEN b.hora BETWEEN  6 AND  9 THEN 0.78   -- pico mañana
                             WHEN b.hora BETWEEN 10 AND 16 THEN 0.42   -- valle
                             WHEN b.hora BETWEEN 17 AND 22 THEN 0.86   -- pico noche
                             ELSE 0.35 END
                      + CASE WHEN b.dia_semana IN (5,7) THEN 0.14      -- vie y dom
                             WHEN b.dia_semana = 6      THEN 0.06
                             ELSE 0.00 END
                      + CASE WHEN b.es_feriado THEN 0.10 ELSE 0.00 END
                      + CASE WHEN b.cod_ruta = 'TRU-CHI' THEN -0.22 ELSE 0 END
                      + (random() - 0.5) * 0.18
                    )
                )::INT
            )) AS vendidos
    FROM base b
)
INSERT INTO hecho_salida_tramo (
    id_agencia, id_fecha, id_franja, id_ruta, id_tramo, id_servicio,
    hora_salida_programada, cod_agencia_origen, es_servicio_paso,
    asientos_disponibles, boletos_vendidos, ocupacion_pct,
    flag_demanda_censurada, id_ejecucion_carga)
SELECT  d.id_agencia,
        d.id_fecha,
        d.id_franja,
        (SELECT id_ruta FROM dim_tramo WHERE id_tramo = d.id_tramo),
        d.id_tramo,
        d.id_servicio,
        d.hora_inicio,
        -- Un servicio de cada cuatro se origina fuera de Trujillo: es un
        -- servicio de paso y la agencia no puede reprogramarlo (RN-05).
        CASE WHEN d.hora % 4 = 0 AND d.cod_ruta = 'TRU-LIM' THEN 'PIU' ELSE 'TRU' END,
        FALSE,                                  -- lo calcula el disparador
        d.capacidad_asientos - d.vendidos,
        d.vendidos,
        0,                                      -- lo calcula el disparador
        FALSE,                                  -- lo calcula el disparador
        (SELECT id FROM carga)
FROM demanda d;

-- Cuadrar el conteo de la ejecución de carga con lo realmente insertado.
UPDATE ejecucion_carga ec
SET registros_leidos   = (SELECT COUNT(*) FROM hecho_salida_tramo),
    registros_cargados = (SELECT COUNT(*) FROM hecho_salida_tramo)
WHERE ec.id_ejecucion_carga = (SELECT MAX(id_ejecucion_carga) FROM ejecucion_carga);


-- ── Versión del conjunto de datos ─────────────────────────────────────────
INSERT INTO version_dataset (etiqueta_version, rango_historial_ini,
                             rango_historial_fin, num_registros, hash_contenido)
SELECT 'ds-2026.09.21',
       MIN(t.fecha), MAX(t.fecha), COUNT(*),
       MD5(COUNT(*)::TEXT || COALESCE(SUM(h.boletos_vendidos),0)::TEXT)
FROM hecho_salida_tramo h JOIN dim_tiempo t ON t.id_fecha = h.id_fecha;


-- ── Modelos: baseline + dos candidatos ────────────────────────────────────
-- RN-11: solo pasa a producción el candidato que supera al baseline.
INSERT INTO version_modelo (id_version_dataset, etiqueta_version, nombre_algoritmo,
                            es_baseline, supera_baseline, estado_operacion,
                            justificacion_seleccion)
SELECT id_version_dataset, 'mdl-baseline-1.0',
       'Promedio historico por franja, ruta y dia de semana',
       TRUE, NULL, 'evaluada',
       'Modelo de referencia exigido por RF-06. Es el criterio de aceptacion de los candidatos.'
FROM version_dataset WHERE etiqueta_version = 'ds-2026.09.21';

INSERT INTO version_modelo (id_version_dataset, etiqueta_version, nombre_algoritmo,
                            es_baseline, supera_baseline, estado_operacion,
                            justificacion_seleccion)
SELECT id_version_dataset, 'mdl-cand-A-1.0', 'Regresion con variables de calendario',
       FALSE, FALSE, 'evaluada',
       'Descartado: no demuestra mejora medible frente al baseline (RN-11).'
FROM version_dataset WHERE etiqueta_version = 'ds-2026.09.21';

INSERT INTO version_modelo (id_version_dataset, etiqueta_version, nombre_algoritmo,
                            es_baseline, supera_baseline, estado_operacion,
                            justificacion_seleccion)
SELECT id_version_dataset, 'mdl-cand-B-1.0', 'Arbol potenciado por gradiente',
       FALSE, TRUE, 'en produccion',
       'Seleccionado: reduce el MAE y el WAPE frente al baseline conservando interpretabilidad via factores.'
FROM version_dataset WHERE etiqueta_version = 'ds-2026.09.21';


-- ── Métricas sobre el conjunto de prueba ──────────────────────────────────
-- El MAPE queda NULL deliberadamente: con franjas de demanda cero no es
-- calculable. Es la evidencia que respalda la observación del SRS.
INSERT INTO metrica_modelo (id_version_modelo, nombre_metrica, valor_metrica, tipo_conjunto)
SELECT vm.id_version_modelo, m.nombre, m.valor, 'prueba'
FROM version_modelo vm
JOIN (VALUES
    ('mdl-baseline-1.0', 'MAE',   8.4100),
    ('mdl-baseline-1.0', 'RMSE', 11.2700),
    ('mdl-baseline-1.0', 'MAPE',  NULL::DECIMAL),
    ('mdl-baseline-1.0', 'WAPE',  0.2410),
    ('mdl-cand-A-1.0',   'MAE',   8.3900),
    ('mdl-cand-A-1.0',   'RMSE', 11.3100),
    ('mdl-cand-A-1.0',   'MAPE',  NULL::DECIMAL),
    ('mdl-cand-A-1.0',   'WAPE',  0.2405),
    ('mdl-cand-B-1.0',   'MAE',   6.1200),
    ('mdl-cand-B-1.0',   'RMSE',  8.4400),
    ('mdl-cand-B-1.0',   'MAPE',  NULL::DECIMAL),
    ('mdl-cand-B-1.0',   'WAPE',  0.1760)
) AS m(version, nombre, valor) ON m.version = vm.etiqueta_version;


-- ── Predicciones: 7 días de horizonte (RN-10) ─────────────────────────────
INSERT INTO prediccion (id_version_modelo, id_fecha, id_franja, id_tramo,
                        id_servicio, demanda_predicha, ic_inferior, ic_superior,
                        dias_horizonte)
SELECT  vm.id_version_modelo,
        t.id_fecha,
        h.id_franja,
        h.id_tramo,
        h.id_servicio,
        pred.v,
        GREATEST(0, ROUND(pred.v - 4.5, 2)),
        ROUND(pred.v + 4.5, 2),
        (t.fecha - DATE '2026-09-20')::INT
FROM (SELECT DISTINCT id_franja, id_tramo, id_servicio FROM hecho_salida_tramo) h
CROSS JOIN dim_tiempo t
CROSS JOIN (SELECT id_version_modelo FROM version_modelo
             WHERE estado_operacion = 'en produccion') vm
CROSS JOIN LATERAL (SELECT ROUND((
        (SELECT AVG(boletos_vendidos) FROM hecho_salida_tramo hh
          WHERE hh.id_franja = h.id_franja AND hh.id_tramo = h.id_tramo)
        + (random() - 0.5) * 6)::NUMERIC, 2) AS v) pred
WHERE t.fecha BETWEEN DATE '2026-09-21' AND DATE '2026-09-27';


-- ── Predicciones ya vencidas, para el comparativo R-04 ────────────────────
-- Predicciones emitidas días atrás sobre fechas que ya ocurrieron y que por
-- tanto tienen demanda real registrada. Sin ellas el reporte R-04 (comparar
-- predicho frente a real, RF-23) no tendría nada que comparar.
INSERT INTO prediccion (id_version_modelo, id_fecha, id_franja, id_tramo,
                        id_servicio, demanda_predicha, ic_inferior, ic_superior,
                        dias_horizonte)
SELECT  vm.id_version_modelo,
        h.id_fecha,
        h.id_franja,
        h.id_tramo,
        h.id_servicio,
        pred.v,
        GREATEST(0, ROUND(pred.v - 5.0, 2)),
        ROUND(pred.v + 5.0, 2),
        LEAST(7, GREATEST(1, (t.fecha - DATE '2026-09-13')::INT))
FROM (SELECT DISTINCT id_fecha, id_franja, id_tramo, id_servicio
      FROM hecho_salida_tramo) h
JOIN dim_tiempo t ON t.id_fecha = h.id_fecha
CROSS JOIN (SELECT id_version_modelo FROM version_modelo
             WHERE estado_operacion = 'en produccion') vm
CROSS JOIN LATERAL (SELECT ROUND((
        (SELECT AVG(hh.boletos_vendidos) FROM hecho_salida_tramo hh
          WHERE hh.id_franja = h.id_franja AND hh.id_tramo = h.id_tramo)
        + (random() - 0.5) * 9)::NUMERIC, 2) AS v) pred
WHERE t.fecha BETWEEN DATE '2026-09-14' AND DATE '2026-09-20';


-- ── Factores explicativos (RF-13, RF-15) ──────────────────────────────────
INSERT INTO factor_prediccion (id_prediccion, nombre_factor, contribucion, orden_contribucion)
SELECT p.id_prediccion, f.nombre, ROUND((f.peso + (random()-0.5)*0.4)::NUMERIC, 4), f.orden
FROM prediccion p
CROSS JOIN (VALUES
    ('Dia de la semana',           4.8000, 1),
    ('Franja horaria',             3.2000, 2),
    ('Promedio historico del tramo', 2.1000, 3),
    ('Proximidad a feriado',       1.0000, 4)
) AS f(nombre, peso, orden);


-- ── Alertas sobre las predicciones ────────────────────────────────────────
-- Baja demanda (RN-06): ocupación proyectada < 45 % de la capacidad.
INSERT INTO alerta (id_prediccion, tipo_alerta, valor_evaluado, id_parametro_regla)
SELECT  p.id_prediccion, 'baja demanda',
        ROUND(p.demanda_predicha * 100 / s.capacidad_asientos, 2),
        (SELECT id_parametro_regla FROM parametro_regla
          WHERE cod_regla='RN-06' AND vigente_hasta IS NULL)
FROM prediccion p
JOIN dim_servicio s ON s.id_servicio = p.id_servicio
WHERE p.demanda_predicha * 100 / s.capacidad_asientos
      < (SELECT valor_parametro FROM parametro_regla
          WHERE cod_regla='RN-06' AND vigente_hasta IS NULL);

-- Disponibilidad insuficiente (RF-18): la demanda prevista supera la capacidad.
INSERT INTO alerta (id_prediccion, tipo_alerta, valor_evaluado, id_parametro_regla)
SELECT  p.id_prediccion, 'disponibilidad insuficiente', p.demanda_predicha,
        (SELECT id_parametro_regla FROM parametro_regla
          WHERE cod_regla='RN-08' AND vigente_hasta IS NULL)
FROM prediccion p
JOIN dim_servicio s ON s.id_servicio = p.id_servicio
WHERE p.demanda_predicha >= s.capacidad_asientos * 0.95;


-- ── Recomendaciones (el disparador decide la accionabilidad) ──────────────
INSERT INTO recomendacion (id_alerta, texto_recomendacion, es_accionable)
SELECT  a.id_alerta,
        CASE a.tipo_alerta
            WHEN 'baja demanda' THEN
                'Ocupacion proyectada por debajo del umbral. Evaluar la pertinencia de mantener la frecuencia en esta franja.'
            WHEN 'disponibilidad insuficiente' THEN
                'Demanda proyectada cercana o superior a la capacidad. Evaluar la asignacion de una unidad adicional.'
            ELSE
                'Desviacion respecto del patron historico de la franja. Revisar la programacion.'
        END,
        TRUE                       -- lo recalcula el disparador segun RN-05
FROM alerta a;


-- ── Decisiones del coordinador (RF-25 a RF-28) ────────────────────────────
-- Se registra decisión sobre 8 de cada 10 recomendaciones accionables, de modo
-- que el indicador de adopción quede por encima de la meta del 70 % y el
-- reporte R-05 muestre un caso interpretable. La selección es determinista
-- (módulo sobre el identificador) para que el resultado sea reproducible.
INSERT INTO decision (id_recomendacion, id_usuario, clasificacion, comentario)
SELECT  r.id_recomendacion,
        (SELECT id_usuario FROM dim_usuario WHERE usuario_acceso='coord.tru.01'),
        CASE r.id_recomendacion % 5
            WHEN 0 THEN 'descartada'
            WHEN 1 THEN 'ajustada'
            ELSE        'aceptada'
        END,
        CASE WHEN r.id_recomendacion % 5 = 0
             THEN 'Se mantiene la programacion por compromiso con pasajeros frecuentes.'
             ELSE NULL END
FROM recomendacion r
WHERE r.es_accionable
  AND r.id_recomendacion % 10 < 8;


-- ── Monitoreo del modelo en operación (RF-29, RF-30) ──────────────────────
INSERT INTO monitoreo_desempeno (id_version_modelo, id_fecha, error_observado, error_validacion)
SELECT  vm.id_version_modelo,
        t.id_fecha,
        ROUND((6.12 + (t.fecha - DATE '2026-09-14') * 0.22)::NUMERIC, 4),  -- deriva creciente
        6.1200
FROM version_modelo vm
CROSS JOIN dim_tiempo t
WHERE vm.estado_operacion = 'en produccion'
  AND t.fecha BETWEEN DATE '2026-09-14' AND DATE '2026-09-23';
-- El rango llega hasta el 23/09 a propósito: la deriva cruza el umbral de 1.25
-- en los últimos días, de modo que el reporte R-06 muestre tanto el estado
-- normal como la señal de degradación activada.


-- ── Resumen de la carga ───────────────────────────────────────────────────
DO $$
DECLARE
    v_hechos BIGINT; v_pred BIGINT; v_alertas BIGINT;
    v_rec BIGINT; v_dec BIGINT; v_paso BIGINT; v_cens BIGINT;
BEGIN
    SELECT COUNT(*) INTO v_hechos  FROM hecho_salida_tramo;
    SELECT COUNT(*) INTO v_paso    FROM hecho_salida_tramo WHERE es_servicio_paso;
    SELECT COUNT(*) INTO v_cens    FROM hecho_salida_tramo WHERE flag_demanda_censurada;
    SELECT COUNT(*) INTO v_pred    FROM prediccion;
    SELECT COUNT(*) INTO v_alertas FROM alerta;
    SELECT COUNT(*) INTO v_rec     FROM recomendacion;
    SELECT COUNT(*) INTO v_dec     FROM decision;
    RAISE NOTICE 'DEMO: % hechos (% de paso, % censurados), % predicciones, % alertas, % recomendaciones, % decisiones',
        v_hechos, v_paso, v_cens, v_pred, v_alertas, v_rec, v_dec;
END $$;
