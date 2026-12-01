-- ============================================================================
--  07_verificacion.sql — Pruebas de las reglas de negocio
--
--  No comprueba que la base "se creó": comprueba que RECHAZA lo que debe
--  rechazar. Una restricción que nunca se intenta violar no está verificada.
--
--  Cada prueba intenta una operación prohibida y espera que el motor la
--  bloquee. Si alguna pasara sin error, la regla no estaría implementada.
-- ============================================================================

-- Fuerza la codificacion del cliente. Sin esto, psql en Windows usa la pagina
-- de codigos de la consola (cp1252/cp850) y los acentos y la ñ de este archivo
-- llegarian corruptos o provocarian un error de secuencia de bytes invalida.
SET client_encoding = 'UTF8';

SET search_path TO cds, public;
\set ON_ERROR_STOP off

CREATE TEMP TABLE resultado_pruebas (
    n          SERIAL,
    regla      TEXT,
    prueba     TEXT,
    esperado   TEXT,
    obtenido   TEXT,
    veredicto  TEXT
);

CREATE OR REPLACE FUNCTION pg_temp.probar_rechazo(
    p_regla TEXT, p_prueba TEXT, p_sql TEXT)
RETURNS VOID AS $$
DECLARE v_msg TEXT;
BEGIN
    BEGIN
        EXECUTE p_sql;
        INSERT INTO resultado_pruebas (regla, prueba, esperado, obtenido, veredicto)
        VALUES (p_regla, p_prueba, 'rechazo', 'ACEPTADO', 'FALLA');
    EXCEPTION WHEN OTHERS THEN
        v_msg := LEFT(REPLACE(SQLERRM, E'\n', ' '), 70);
        INSERT INTO resultado_pruebas (regla, prueba, esperado, obtenido, veredicto)
        VALUES (p_regla, p_prueba, 'rechazo', v_msg, 'OK');
    END;
END;
$$ LANGUAGE plpgsql;


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  Pruebas de rechazo                                                      ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
-- Las llamadas van dentro de un unico bloque DO: produce una sola linea de
-- salida en vez de una tabla vacia por prueba, y funciona igual en Windows,
-- macOS y Linux (un redireccionamiento a /dev/null no existe en Windows).
DO $ejecutar$
BEGIN

-- RN-10 · horizonte máximo de siete días
PERFORM pg_temp.probar_rechazo('RN-10', 'Prediccion con horizonte de 8 dias', $q$
    INSERT INTO prediccion (id_version_modelo, id_fecha, id_franja, id_tramo,
                            id_servicio, demanda_predicha, ic_inferior, ic_superior,
                            dias_horizonte)
    SELECT (SELECT id_version_modelo FROM version_modelo WHERE estado_operacion='en produccion'),
           (SELECT id_fecha FROM dim_tiempo WHERE fecha = DATE '2026-09-25'),
           (SELECT id_franja FROM dim_franja_horaria WHERE en_ventana_operativa LIMIT 1),
           (SELECT id_tramo FROM dim_tramo LIMIT 1),
           (SELECT id_servicio FROM dim_servicio LIMIT 1),
           30, 25, 35, 8
$q$);

-- RN-04 · ventana operativa 06:30-22:30
PERFORM pg_temp.probar_rechazo('RN-04', 'Prediccion fuera de la ventana operativa', $q$
    INSERT INTO prediccion (id_version_modelo, id_fecha, id_franja, id_tramo,
                            id_servicio, demanda_predicha, ic_inferior, ic_superior,
                            dias_horizonte)
    SELECT (SELECT id_version_modelo FROM version_modelo WHERE estado_operacion='en produccion'),
           (SELECT id_fecha FROM dim_tiempo WHERE fecha = DATE '2026-09-25'),
           (SELECT id_franja FROM dim_franja_horaria WHERE NOT en_ventana_operativa LIMIT 1),
           (SELECT id_tramo FROM dim_tramo LIMIT 1),
           (SELECT id_servicio FROM dim_servicio LIMIT 1),
           30, 25, 35, 5
$q$);

-- RN-12 · rutas sin historial suficiente
PERFORM pg_temp.probar_rechazo('RN-12', 'Prediccion sobre ruta no elegible', $q$
    INSERT INTO prediccion (id_version_modelo, id_fecha, id_franja, id_tramo,
                            id_servicio, demanda_predicha, ic_inferior, ic_superior,
                            dias_horizonte)
    SELECT (SELECT id_version_modelo FROM version_modelo WHERE estado_operacion='en produccion'),
           (SELECT id_fecha FROM dim_tiempo WHERE fecha = DATE '2026-09-25'),
           (SELECT id_franja FROM dim_franja_horaria WHERE en_ventana_operativa LIMIT 1),
           (SELECT t.id_tramo FROM dim_tramo t JOIN dim_ruta r ON r.id_ruta=t.id_ruta
             WHERE NOT r.elegible_modelo LIMIT 1),
           (SELECT id_servicio FROM dim_servicio LIMIT 1),
           30, 25, 35, 5
$q$);

-- RN-11 · ningún candidato pasa a produccion sin superar al baseline
PERFORM pg_temp.probar_rechazo('RN-11', 'Modelo a produccion sin superar baseline', $q$
    INSERT INTO version_modelo (id_version_dataset, etiqueta_version, nombre_algoritmo,
                                es_baseline, supera_baseline, estado_operacion)
    SELECT id_version_dataset, 'mdl-prueba-rn11', 'Algoritmo de prueba',
           FALSE, FALSE, 'en produccion'
    FROM version_dataset LIMIT 1
$q$);

-- RN-09 / IE-4 · unicidad de la salida fisica
PERFORM pg_temp.probar_rechazo('RN-09', 'Salida fisica duplicada', $q$
    INSERT INTO hecho_salida_tramo (id_agencia, id_fecha, id_franja, id_ruta, id_tramo,
        id_servicio, hora_salida_programada, cod_agencia_origen, es_servicio_paso,
        asientos_disponibles, boletos_vendidos, ocupacion_pct, flag_demanda_censurada,
        id_ejecucion_carga)
    SELECT id_agencia, id_fecha, id_franja, id_ruta, id_tramo, id_servicio,
           hora_salida_programada, cod_agencia_origen, es_servicio_paso,
           asientos_disponibles, boletos_vendidos, ocupacion_pct,
           flag_demanda_censurada, id_ejecucion_carga
    FROM hecho_salida_tramo LIMIT 1
$q$);

-- RN-05 · no se decide sobre recomendaciones no accionables
PERFORM pg_temp.probar_rechazo('RN-05', 'Decision sobre servicio de paso', $q$
    INSERT INTO decision (id_recomendacion, id_usuario, clasificacion)
    SELECT r.id_recomendacion,
           (SELECT id_usuario FROM dim_usuario WHERE usuario_acceso='coord.tru.01'),
           'aceptada'
    FROM recomendacion r
    WHERE NOT r.es_accionable
      AND NOT EXISTS (SELECT 1 FROM decision d WHERE d.id_recomendacion=r.id_recomendacion)
    LIMIT 1
$q$);

-- RN-13 / RNF-01 · sin datos personales identificables
PERFORM pg_temp.probar_rechazo('RN-13', 'Registro con documento de identidad', $q$
    INSERT INTO rechazo_carga (id_ejecucion_carga, etapa_pipeline, motivo_rechazo, registro_origen)
    SELECT MAX(id_ejecucion_carga), 'validacion', 'Prueba de barrera',
           'pasajero=45218876; ruta=TRU-LIM'
    FROM ejecucion_carga
$q$);

PERFORM pg_temp.probar_rechazo('RN-13', 'Registro con correo electronico', $q$
    INSERT INTO rechazo_carga (id_ejecucion_carga, etapa_pipeline, motivo_rechazo, registro_origen)
    SELECT MAX(id_ejecucion_carga), 'validacion', 'Prueba de barrera',
           'contacto=juan.perez@correo.com; ruta=TRU-LIM'
    FROM ejecucion_carga
$q$);

-- RNF-03 · solo el coordinador de ruta registra decisiones
PERFORM pg_temp.probar_rechazo('RNF-03', 'Decision registrada por perfil no autorizado', $q$
    INSERT INTO decision (id_recomendacion, id_usuario, clasificacion)
    SELECT r.id_recomendacion,
           (SELECT id_usuario FROM dim_usuario WHERE usuario_acceso='ger.ops'),
           'aceptada'
    FROM recomendacion r
    WHERE r.es_accionable
      AND NOT EXISTS (SELECT 1 FROM decision d WHERE d.id_recomendacion=r.id_recomendacion)
    LIMIT 1
$q$);

-- IR-4 · una recomendacion no admite dos decisiones
PERFORM pg_temp.probar_rechazo('IR-4', 'Segunda decision sobre la misma recomendacion', $q$
    INSERT INTO decision (id_recomendacion, id_usuario, clasificacion)
    SELECT d.id_recomendacion,
           (SELECT id_usuario FROM dim_usuario WHERE usuario_acceso='coord.tru.02'),
           'ajustada'
    FROM decision d LIMIT 1
$q$);

-- IR-2 · las dimensiones no se borran en cascada
PERFORM pg_temp.probar_rechazo('IR-2', 'Borrado de dimension con hechos asociados', $q$
    DELETE FROM dim_servicio WHERE id_servicio = (SELECT MIN(id_servicio) FROM hecho_salida_tramo)
$q$);

-- IR-3 · las versiones de modelo no se eliminan
PERFORM pg_temp.probar_rechazo('IR-3', 'Borrado de modelo con predicciones emitidas', $q$
    DELETE FROM version_modelo WHERE estado_operacion = 'en produccion'
$q$);

-- ID-3 · intervalo de confianza coherente
PERFORM pg_temp.probar_rechazo('ID-3', 'Intervalo de confianza invertido', $q$
    INSERT INTO prediccion (id_version_modelo, id_fecha, id_franja, id_tramo,
                            id_servicio, demanda_predicha, ic_inferior, ic_superior,
                            dias_horizonte)
    SELECT (SELECT id_version_modelo FROM version_modelo WHERE estado_operacion='en produccion'),
           (SELECT id_fecha FROM dim_tiempo WHERE fecha = DATE '2026-09-26'),
           (SELECT id_franja FROM dim_franja_horaria WHERE en_ventana_operativa LIMIT 1),
           (SELECT t.id_tramo FROM dim_tramo t JOIN dim_ruta r ON r.id_ruta=t.id_ruta
             WHERE r.elegible_modelo LIMIT 1),
           (SELECT id_servicio FROM dim_servicio LIMIT 1),
           30, 40, 20, 6
$q$);

-- ID-5 · clasificacion de decision fuera de la lista cerrada
PERFORM pg_temp.probar_rechazo('ID-5', 'Clasificacion de decision no permitida', $q$
    INSERT INTO decision (id_recomendacion, id_usuario, clasificacion)
    SELECT r.id_recomendacion,
           (SELECT id_usuario FROM dim_usuario WHERE usuario_acceso='coord.tru.01'),
           'tal vez'
    FROM recomendacion r
    WHERE r.es_accionable
      AND NOT EXISTS (SELECT 1 FROM decision d WHERE d.id_recomendacion=r.id_recomendacion)
    LIMIT 1
$q$);

-- ID-7 · perfil de usuario fuera de la lista cerrada
PERFORM pg_temp.probar_rechazo('ID-7', 'Perfil de usuario no definido en el SRS', $q$
    INSERT INTO dim_usuario (usuario_acceso, nombre_completo, perfil)
    VALUES ('prueba.rol', 'Usuario de prueba', 'administrador general')
$q$);

-- Coherencia fisica · boletos vendidos por encima de la capacidad
PERFORM pg_temp.probar_rechazo('COH', 'Boletos vendidos sobre la capacidad', $q$
    INSERT INTO hecho_salida_tramo (id_agencia, id_fecha, id_franja, id_ruta, id_tramo,
        id_servicio, hora_salida_programada, cod_agencia_origen, es_servicio_paso,
        asientos_disponibles, boletos_vendidos, ocupacion_pct, flag_demanda_censurada,
        id_ejecucion_carga)
    SELECT (SELECT id_agencia FROM dim_agencia WHERE cod_agencia='TRU'),
           (SELECT id_fecha FROM dim_tiempo WHERE fecha = DATE '2026-09-19'),
           (SELECT id_franja FROM dim_franja_horaria WHERE en_ventana_operativa LIMIT 1),
           (SELECT id_ruta FROM dim_ruta WHERE cod_ruta='TRU-LIM'),
           (SELECT t.id_tramo FROM dim_tramo t JOIN dim_ruta r ON r.id_ruta=t.id_ruta
             WHERE r.cod_ruta='TRU-LIM' LIMIT 1),
           -- Un servicio que exista: con 'SRV-B' (de los datos demo, ya borrados) el
           -- rechazo venia del id_servicio nulo y no de la regla de capacidad.
           (SELECT id_servicio FROM dim_servicio WHERE cod_servicio='EVO'),
           TIME '23:00', 'TRU', FALSE, 0, 999, 0, FALSE,
           (SELECT MAX(id_ejecucion_carga) FROM ejecucion_carga)
$q$);

END $ejecutar$;


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  Pruebas de cálculo automático                                           ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
DO $$
DECLARE
    v_mal_censura   INTEGER;
    v_mal_paso      INTEGER;
    v_mal_ocup      INTEGER;
    v_umbral        DECIMAL;
BEGIN
    v_umbral := fn_param('RN-08','umbral_censura_pct');

    -- RN-08: el marcado de censura coincide con el umbral vigente
    SELECT COUNT(*) INTO v_mal_censura FROM hecho_salida_tramo
    WHERE flag_demanda_censurada <> (ocupacion_pct >= v_umbral);

    -- RN-05: es_servicio_paso coincide con la agencia de origen
    SELECT COUNT(*) INTO v_mal_paso FROM hecho_salida_tramo h
    JOIN dim_agencia a ON a.id_agencia = h.id_agencia
    WHERE h.es_servicio_paso <> (h.cod_agencia_origen <> a.cod_agencia);

    -- Ocupación recalculada sobre la capacidad del servicio
    SELECT COUNT(*) INTO v_mal_ocup FROM hecho_salida_tramo h
    JOIN dim_servicio s ON s.id_servicio = h.id_servicio
    WHERE h.ocupacion_pct <> ROUND(h.boletos_vendidos::DECIMAL*100/s.capacidad_asientos, 2);

    INSERT INTO resultado_pruebas (regla, prueba, esperado, obtenido, veredicto) VALUES
      ('RN-08','Marcado de demanda censurada coherente','0 filas mal marcadas',
        v_mal_censura || ' filas', CASE WHEN v_mal_censura=0 THEN 'OK' ELSE 'FALLA' END),
      ('RN-05','Deteccion de servicio de paso coherente','0 filas mal marcadas',
        v_mal_paso || ' filas',    CASE WHEN v_mal_paso=0    THEN 'OK' ELSE 'FALLA' END),
      ('CALC','Ocupacion recalculada sobre capacidad','0 filas mal calculadas',
        v_mal_ocup || ' filas',    CASE WHEN v_mal_ocup=0    THEN 'OK' ELSE 'FALLA' END);
END $$;

-- RNF-08 · cadena de reproducibilidad completa
DO $$
DECLARE v_huerfanas INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_huerfanas
    FROM prediccion p
    LEFT JOIN version_modelo  vm ON vm.id_version_modelo  = p.id_version_modelo
    LEFT JOIN version_dataset vd ON vd.id_version_dataset = vm.id_version_dataset
    WHERE vm.id_version_modelo IS NULL
       OR vd.id_version_dataset IS NULL
       OR vd.hash_contenido IS NULL;

    INSERT INTO resultado_pruebas (regla, prueba, esperado, obtenido, veredicto)
    VALUES ('RNF-08','Toda prediccion reconstruible hasta su dataset',
            '0 predicciones sin cadena', v_huerfanas || ' predicciones',
            CASE WHEN v_huerfanas=0 THEN 'OK' ELSE 'FALLA' END);
END $$;

-- RNF-13 · todas las tablas y todos los campos documentados
DO $$
DECLARE
    v_tablas_sin INTEGER;
    v_campos_sin INTEGER;
    v_campos_tot INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_tablas_sin
    FROM information_schema.tables t
    WHERE t.table_schema='cds' AND t.table_type='BASE TABLE'
      AND obj_description(('cds.'||t.table_name)::regclass, 'pg_class') IS NULL;

    SELECT COUNT(*) FILTER (WHERE col_description(c.oid, a.attnum) IS NULL),
           COUNT(*)
      INTO v_campos_sin, v_campos_tot
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_attribute a ON a.attrelid = c.oid
    WHERE n.nspname='cds' AND c.relkind='r' AND a.attnum>0 AND NOT a.attisdropped;

    INSERT INTO resultado_pruebas (regla, prueba, esperado, obtenido, veredicto) VALUES
      ('RNF-13','Todas las tablas con descripcion documentada',
       '0 tablas sin comentario', v_tablas_sin || ' de 20 tablas',
       CASE WHEN v_tablas_sin=0 THEN 'OK' ELSE 'FALLA' END),
      ('RNF-13','Todos los campos con descripcion documentada',
       '0 campos sin comentario', v_campos_sin || ' de ' || v_campos_tot || ' campos',
       CASE WHEN v_campos_sin=0 THEN 'OK' ELSE 'FALLA' END);
END $$;

-- Correspondencia con el documento de diseño: 20 tablas, 24 FK, 136 campos.
DO $$
DECLARE v_t INTEGER; v_f INTEGER; v_c INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_t FROM information_schema.tables
     WHERE table_schema='cds' AND table_type='BASE TABLE';
    SELECT COUNT(*) INTO v_f FROM pg_constraint con
      JOIN pg_class r ON r.oid=con.conrelid
      JOIN pg_namespace n ON n.oid=r.relnamespace
     WHERE n.nspname='cds' AND con.contype='f';
    SELECT COUNT(*) INTO v_c FROM information_schema.columns c
      JOIN information_schema.tables t USING (table_schema, table_name)
     WHERE c.table_schema='cds' AND t.table_type='BASE TABLE';

    INSERT INTO resultado_pruebas (regla, prueba, esperado, obtenido, veredicto) VALUES
      ('DOC','Tablas segun el Diseño de Base de Datos','20 tablas', v_t || ' tablas',
       CASE WHEN v_t=20 THEN 'OK' ELSE 'FALLA' END),
      ('DOC','Claves foraneas segun el diseño','24 FK', v_f || ' FK',
       CASE WHEN v_f=24 THEN 'OK' ELSE 'FALLA' END),
      ('DOC','Campos segun el diccionario de datos','136 campos', v_c || ' campos',
       CASE WHEN v_c=136 THEN 'OK' ELSE 'FALLA' END);
END $$;


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  Resultados                                                              ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
\echo ''
\echo '═══════════════════════════════════════════════════════════════════════'
\echo '  VERIFICACION DE REGLAS DE NEGOCIO'
\echo '═══════════════════════════════════════════════════════════════════════'
SELECT n, regla, prueba, veredicto, obtenido
FROM resultado_pruebas ORDER BY n;

\echo ''
SELECT  COUNT(*)                                   AS pruebas,
        COUNT(*) FILTER (WHERE veredicto='OK')     AS correctas,
        COUNT(*) FILTER (WHERE veredicto='FALLA')  AS fallidas
FROM resultado_pruebas;

-- Corta la ejecución si alguna prueba falló.
DO $$
DECLARE v_f INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_f FROM resultado_pruebas WHERE veredicto='FALLA';
    IF v_f > 0 THEN
        RAISE EXCEPTION '% prueba(s) fallida(s): la base NO cumple las reglas de negocio.', v_f;
    END IF;
    RAISE NOTICE 'Todas las pruebas pasaron. Las reglas de negocio se aplican correctamente.';
END $$;
