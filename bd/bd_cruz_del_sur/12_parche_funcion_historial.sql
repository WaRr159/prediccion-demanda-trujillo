-- Parche: crea fn_actualizar_historial_rutas() (RN-12) tomada tal cual de 02_reglas_negocio.sql.
-- Para bases cargadas con una version anterior de 02. Idempotente (CREATE OR REPLACE).
SET client_encoding = 'UTF8';
SET search_path = cds, public;
CREATE OR REPLACE FUNCTION fn_actualizar_historial_rutas()
RETURNS TABLE (cod_ruta VARCHAR, meses_anterior SMALLINT, meses_nuevo SMALLINT, elegible_modelo BOOLEAN)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = cds, pg_temp
AS $$
BEGIN
    RETURN QUERY
    WITH medido AS (
        SELECT h.id_ruta,
               (EXTRACT(year  FROM age(MAX(t.fecha) + 1, MIN(t.fecha))) * 12
              + EXTRACT(month FROM age(MAX(t.fecha) + 1, MIN(t.fecha))))::SMALLINT AS meses
        FROM hecho_salida_tramo h
        JOIN dim_tiempo t ON t.id_fecha = h.id_fecha
        GROUP BY h.id_ruta
    ),
    previo AS (
        SELECT r.id_ruta, r.meses_historial AS antes
        FROM dim_ruta r JOIN medido m USING (id_ruta)
    ),
    cambio AS (
        UPDATE dim_ruta r SET meses_historial = m.meses
        FROM medido m
        WHERE r.id_ruta = m.id_ruta
        RETURNING r.id_ruta, r.cod_ruta, r.meses_historial, r.elegible_modelo
    )
    SELECT c.cod_ruta, p.antes, c.meses_historial, c.elegible_modelo
    FROM cambio c JOIN previo p USING (id_ruta)
    ORDER BY c.cod_ruta;
END;
$$;

REVOKE ALL ON FUNCTION fn_actualizar_historial_rutas() FROM PUBLIC;

COMMENT ON FUNCTION fn_actualizar_historial_rutas IS
  'RN-12 / RF-05. Recalcula meses_historial de cada ruta a partir de las salidas cargadas; '
  'la elegibilidad se deriva por trigger. La invoca el proceso de carga al cerrar cada ejecucion.';

