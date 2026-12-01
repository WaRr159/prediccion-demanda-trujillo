-- ============================================================================
--  16_parche_requisitos.sql — Soporte en la base para RF-22, RF-24/RF-30 y RF-33
--  Idempotente. Ejecutar como superusuario (postgres) DESPUES de 15_parche_modelado.sql.
--
--  No cambia la estructura documentada de cds (20 tablas, 24 FK, 136 campos):
--  solo agrega un parametro, una funcion, redefine dos vistas y otorga permisos.
--
--  1. Fecha de corte de datos definitivos (decision del equipo, 09/10/2026).
--     hecho_salida_tramo guarda, para las salidas futuras, las ventas ANTICIPADAS
--     del momento de la consulta. No son demanda real. Sin un corte, apenas pasa
--     la fecha, R-04 y el monitoreo las comparan contra la prediccion y muestran
--     errores falsos. El proceso de carga actualiza el corte con la ultima fecha
--     que trae ventas definitivas.
--     parametro_regla.valor_parametro es NUMERIC(10,4): una fecha AAAAMMDD no cabe,
--     por eso se guarda como AAMMDD (261008 = 08/10/2026).
--  2. r04 y r09 comparan solo hasta la fecha de corte.
--  3. Permisos de cds_app para editar umbrales (RF-22) y administrar usuarios y
--     contrasenas (RF-33). Nadie puede borrar: un usuario se desactiva.
--  4. Permiso de cds_pipeline para actualizar la fecha de corte.
-- ============================================================================
SET client_encoding = 'UTF8';
SET search_path = cds, public;

-- 1 ---------------------------------------------------------------------------
INSERT INTO parametro_regla (cod_regla, nombre_parametro, valor_parametro)
SELECT 'DAT', 'fecha_corte_definitiva_aammdd', 261008
WHERE NOT EXISTS (SELECT 1 FROM parametro_regla
                   WHERE cod_regla = 'DAT' AND nombre_parametro = 'fecha_corte_definitiva_aammdd');

CREATE OR REPLACE FUNCTION fn_fecha_corte_definitiva()
RETURNS DATE AS $$
    -- Sin parametro vigente se asume que solo hasta ayer hay datos definitivos.
    SELECT COALESCE(
        (SELECT to_date(lpad(valor_parametro::INT::TEXT, 6, '0'), 'YYMMDD')
           FROM parametro_regla
          WHERE cod_regla = 'DAT' AND nombre_parametro = 'fecha_corte_definitiva_aammdd'
            AND vigente_hasta IS NULL
          ORDER BY vigente_desde DESC LIMIT 1),
        CURRENT_DATE - 1);
$$ LANGUAGE sql STABLE;

COMMENT ON FUNCTION fn_fecha_corte_definitiva() IS
  'Ultima fecha con ventas definitivas. Lo posterior son ventas anticipadas y no se compara contra lo predicho (R-04, R-09, monitoreo).';

-- 2 ---------------------------------------------------------------------------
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
WHERE t.fecha <= fn_fecha_corte_definitiva();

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
JOIN dim_tiempo         t  ON t.id_fecha   = h.id_fecha AND t.fecha <= fn_fecha_corte_definitiva()
JOIN dim_tramo          tr ON tr.id_tramo  = h.id_tramo
JOIN dim_ruta           r  ON r.id_ruta    = tr.id_ruta
JOIN dim_franja_horaria f  ON f.id_franja  = h.id_franja
GROUP BY r.cod_ruta, tr.terminal_origen, tr.terminal_destino, f.etiqueta_franja;

-- 3 ---------------------------------------------------------------------------
-- RF-22: un cambio de umbral cierra la vigencia del valor actual e inserta el nuevo.
GRANT INSERT ON parametro_regla TO cds_app;
GRANT UPDATE (vigente_hasta) ON parametro_regla TO cds_app;

-- RF-33: alta de usuarios, cambio de nombre, perfil y estado. Sin DELETE.
GRANT INSERT ON dim_usuario TO cds_app;
GRANT UPDATE (nombre_completo, perfil, activo) ON dim_usuario TO cds_app;

-- RF-33: contrasena inicial, restablecimiento y cambio por el propio usuario.
-- SELECT sobre la clave hace falta para el WHERE del UPDATE; el hash sigue sin poder leerse
-- directamente (se lee solo a traves de seg.v_autenticacion).
GRANT INSERT ON seg.credencial TO cds_app;
GRANT SELECT (id_usuario) ON seg.credencial TO cds_app;
GRANT UPDATE (hash_contrasena, requiere_cambio, fecha_actualizacion) ON seg.credencial TO cds_app;

-- 4 ---------------------------------------------------------------------------
GRANT INSERT ON parametro_regla TO cds_pipeline;
GRANT UPDATE (vigente_hasta) ON parametro_regla TO cds_pipeline;

GRANT SELECT ON ALL TABLES IN SCHEMA cds TO cds_lectura;

DO $$
BEGIN
    RAISE NOTICE '16_parche_requisitos aplicado. Fecha de corte de datos definitivos: %',
        cds.fn_fecha_corte_definitiva();
END
$$;
