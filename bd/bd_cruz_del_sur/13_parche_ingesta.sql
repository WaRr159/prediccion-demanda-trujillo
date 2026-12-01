-- ============================================================================
--  13_parche_ingesta.sql — Habilita la carga de datos (RF-01..RF-05, RF-12)
--  Idempotente. Ejecutar como superusuario (postgres) DESPUES de 10_roles_conexion.sql.
--
--  1. Permisos minimos del rol cds_pipeline sobre catalogos y calendario.
--  2. Guardia RN-13 ampliada: DNI (8 digitos), correo y telefono (9 digitos,
--     con o sin codigo de pais) en el unico campo de texto libre.
--  3. Retira los servicios provisionales SRV-A/B/C si ninguna salida los usa
--     (los reemplazan los servicios reales: EVO, SUI, CSU, CON).
-- ============================================================================
SET client_encoding = 'UTF8';
SET search_path = cds, public;

-- 1. Permisos -----------------------------------------------------------------
GRANT INSERT ON cds.dim_agencia, cds.dim_servicio, cds.dim_ruta, cds.dim_tramo TO cds_pipeline;
GRANT UPDATE (nombre_agencia, ciudad, es_piloto)           ON cds.dim_agencia  TO cds_pipeline;
GRANT UPDATE (categoria_servicio, capacidad_asientos)      ON cds.dim_servicio TO cds_pipeline;
GRANT UPDATE (ciudad_origen, ciudad_destino, activa)       ON cds.dim_ruta     TO cds_pipeline;
GRANT UPDATE (terminal_origen, terminal_destino, km_tramo) ON cds.dim_tramo    TO cds_pipeline;
-- Calendario (SRS 9.2: tabla anual de feriados y vacaciones). Solo estas dos columnas.
GRANT UPDATE (es_feriado, es_vacacion_escolar)             ON cds.dim_tiempo   TO cds_pipeline;
-- Idempotencia de la carga: reemplazar los hechos de una salida ya cargada.
-- (INSERT, UPDATE sobre hecho_salida_tramo ya fue concedido en 10_roles_conexion.sql.)

-- 2. Guardia RN-13 ------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_sin_datos_personales()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.registro_origen ~ '(^|[^0-9])[0-9]{8}([^0-9]|$)'                    -- DNI
       OR NEW.registro_origen ~ '(^|[^0-9])[0-9]{9}([^0-9]|$)'                 -- telefono de 9 digitos
       OR NEW.registro_origen ~ '\+[0-9]{1,3}[ -]?[0-9]{3}[ -]?[0-9]{3}[ -]?[0-9]{3}'  -- telefono con codigo de pais
       OR NEW.registro_origen ~ '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' THEN  -- correo
        RAISE EXCEPTION
          'RN-13 / RNF-01: el registro contiene un posible dato personal identificable. '
          'La seudonimización debe aplicarse durante la ingesta, antes de persistir.';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

COMMENT ON FUNCTION fn_sin_datos_personales IS
  'IN-6 (RN-13, RNF-01). Barrera de última línea sobre el único campo de texto libre del modelo. '
  'Detecta DNI (8 dígitos), correo electrónico y teléfono (9 dígitos, con o sin código de país). '
  'No sustituye la seudonimización del proceso de ingesta: la respalda.';

-- 3. Servicios provisionales -------------------------------------------------
DELETE FROM cds.dim_servicio s
WHERE s.cod_servicio IN ('SRV-A','SRV-B','SRV-C')
  AND NOT EXISTS (SELECT 1 FROM cds.hecho_salida_tramo h WHERE h.id_servicio = s.id_servicio);

\echo '13_parche_ingesta aplicado.'
