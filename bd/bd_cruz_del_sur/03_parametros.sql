-- ============================================================================
--  03_parametros.sql — Umbrales de las reglas de negocio
--
--  Los valores iniciales son LITERALES de la sección 8 del SRS. No se inventó
--  ninguno. Se cargan antes que las dimensiones porque los disparadores de
--  dim_ruta y hecho_salida_tramo los consultan.
--
--  Patrón Specification: recalibrar un umbral consiste en cerrar la vigencia
--  del valor actual e insertar uno nuevo. No requiere desplegar código, que es
--  la respuesta prevista al riesgo R6 del Acta sobre alertas excesivas.
-- ============================================================================

-- Fuerza la codificacion del cliente. Sin esto, psql en Windows usa la pagina
-- de codigos de la consola (cp1252/cp850) y los acentos y la ñ de este archivo
-- llegarian corruptos o provocarian un error de secuencia de bytes invalida.
SET client_encoding = 'UTF8';

SET search_path TO cds, public;

INSERT INTO parametro_regla (cod_regla, nombre_parametro, valor_parametro) VALUES
    -- RN-06: "ocupación proyectada inferior al 45 % de la capacidad del servicio"
    ('RN-06', 'umbral_baja_demanda_pct',   45.0000),

    -- RN-07: "proyección igual o superior al 125 % del promedio histórico de la franja"
    ('RN-07', 'umbral_alta_demanda_pct',  125.0000),

    -- RN-08: "salidas con ocupación igual o superior al 95 % se marcan como demanda censurada"
    ('RN-08', 'umbral_censura_pct',        95.0000),

    -- RN-10: "el horizonte máximo de predicción es de siete días"
    ('RN-10', 'horizonte_maximo_dias',      7.0000),

    -- RN-12: "rutas con menos de 24 meses de historial quedan excluidas"
    ('RN-12', 'meses_historial_minimo',    24.0000),

    -- Umbral de deriva del modelo.
    -- ATENCIÓN: este valor NO proviene de ningún documento del proyecto.
    -- El SRS (RF-30) exige detectar la degradación pero no fija el umbral.
    -- 1.25 significa "el error en operación supera en 25 % al de validación".
    -- Debe calibrarse con datos reales durante el piloto y confirmarse con el
    -- Responsable de Calidad.
    ('MON',   'umbral_deriva',              1.2500);

-- Verificación: los cinco umbrales de reglas de negocio deben estar vigentes.
DO $$
DECLARE v_n INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_n
    FROM parametro_regla
    WHERE vigente_hasta IS NULL AND cod_regla LIKE 'RN-%';
    IF v_n <> 5 THEN
        RAISE EXCEPTION 'Se esperaban 5 umbrales RN vigentes, hay %.', v_n;
    END IF;
    RAISE NOTICE 'Parametros cargados: 5 umbrales RN + 1 de monitoreo.';
END $$;
