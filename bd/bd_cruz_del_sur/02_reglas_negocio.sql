-- ============================================================================
--  02_reglas_negocio.sql — Reglas de integridad de negocio (IN-1 a IN-8)
--
--  Las reglas IE (entidad), IR (referencial) e ID (dominio) ya quedaron
--  resueltas en 01_esquema.sql mediante PK, FK y CHECK.
--
--  Este script implementa las reglas que NO pueden expresarse como
--  restricción de columna porque dependen de otras tablas o de un valor
--  parametrizable. Se implementan como funciones y disparadores para que
--  las garantice el motor y no la aplicación: una regla que vive solo en el
--  código se incumple en cuanto otro proceso escriba en la tabla.
-- ============================================================================

-- Fuerza la codificacion del cliente. Sin esto, psql en Windows usa la pagina
-- de codigos de la consola (cp1252/cp850) y los acentos y la ñ de este archivo
-- llegarian corruptos o provocarian un error de secuencia de bytes invalida.
SET client_encoding = 'UTF8';

SET search_path TO cds, public;

-- ── Función auxiliar: valor vigente de un parámetro de regla ───────────────
CREATE OR REPLACE FUNCTION fn_param(p_cod_regla VARCHAR, p_nombre VARCHAR)
RETURNS DECIMAL AS $$
    SELECT valor_parametro
    FROM parametro_regla
    WHERE cod_regla = p_cod_regla
      AND nombre_parametro = p_nombre
      AND vigente_hasta IS NULL;
$$ LANGUAGE SQL STABLE;

COMMENT ON FUNCTION fn_param IS
  'Devuelve el valor vigente de un parámetro de regla. Centraliza la lectura de umbrales '
  'para que ninguna regla lleve el valor escrito en duro.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  IN-1 · RN-08 — Demanda censurada                                        ║
-- ║  IN-4 · RN-05 — Servicios de paso no accionables                         ║
-- ║  Se calculan al insertar o actualizar el hecho, no al consultar.         ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

CREATE OR REPLACE FUNCTION fn_hecho_derivados()
RETURNS TRIGGER AS $$
DECLARE
    v_umbral_censura   DECIMAL;
    v_cod_agencia      VARCHAR(10);
    v_capacidad        SMALLINT;
BEGIN
    -- Ocupación: se recalcula siempre sobre la capacidad del servicio.
    SELECT capacidad_asientos INTO v_capacidad
    FROM dim_servicio WHERE id_servicio = NEW.id_servicio;

    IF NEW.boletos_vendidos > v_capacidad THEN
        RAISE EXCEPTION
          'Boletos vendidos (%) supera la capacidad del servicio (%). Revisar el origen.',
          NEW.boletos_vendidos, v_capacidad;
    END IF;

    NEW.ocupacion_pct := ROUND(NEW.boletos_vendidos::DECIMAL * 100 / v_capacidad, 2);

    -- IN-1 / RN-08: demanda censurada.
    v_umbral_censura := fn_param('RN-08', 'umbral_censura_pct');
    NEW.flag_demanda_censurada := (NEW.ocupacion_pct >= v_umbral_censura);

    -- IN-4 / RN-05: servicio de paso.
    SELECT cod_agencia INTO v_cod_agencia
    FROM dim_agencia WHERE id_agencia = NEW.id_agencia;
    NEW.es_servicio_paso := (NEW.cod_agencia_origen <> v_cod_agencia);

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_hecho_derivados
    BEFORE INSERT OR UPDATE ON hecho_salida_tramo
    FOR EACH ROW EXECUTE FUNCTION fn_hecho_derivados();

COMMENT ON FUNCTION fn_hecho_derivados IS
  'IN-1 (RN-08) e IN-4 (RN-05). Calcula ocupación, marca la demanda censurada y determina '
  'si la salida es un servicio de paso. Se ejecuta en la ingesta para que el entrenamiento '
  'no tenga que recalcular la condición sobre el histórico completo en cada ejecución.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  IN-2 · RN-04 — Ventana operativa 06:30–22:30                            ║
-- ║  IN-3 · RN-12 — Rutas elegibles                                          ║
-- ║  Solo se predice dentro de la ventana y sobre rutas con historial.       ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

CREATE OR REPLACE FUNCTION fn_prediccion_valida()
RETURNS TRIGGER AS $$
DECLARE
    v_en_ventana  BOOLEAN;
    v_elegible    BOOLEAN;
    v_cod_ruta    VARCHAR(20);
BEGIN
    -- IN-2 / RN-04
    SELECT en_ventana_operativa INTO v_en_ventana
    FROM dim_franja_horaria WHERE id_franja = NEW.id_franja;

    IF NOT v_en_ventana THEN
        RAISE EXCEPTION
          'RN-04: no se generan predicciones fuera de la ventana operativa 06:30-22:30 (franja %).',
          NEW.id_franja;
    END IF;

    -- IN-3 / RN-12
    SELECT r.elegible_modelo, r.cod_ruta INTO v_elegible, v_cod_ruta
    FROM dim_tramo t
    JOIN dim_ruta  r ON r.id_ruta = t.id_ruta
    WHERE t.id_tramo = NEW.id_tramo;

    IF NOT v_elegible THEN
        RAISE EXCEPTION
          'RN-12: la ruta % no es elegible (menos de 24 meses de historial o inactiva).',
          v_cod_ruta;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_prediccion_valida
    BEFORE INSERT OR UPDATE ON prediccion
    FOR EACH ROW EXECUTE FUNCTION fn_prediccion_valida();

COMMENT ON FUNCTION fn_prediccion_valida IS
  'IN-2 (RN-04) e IN-3 (RN-12). Impide generar predicciones fuera de la ventana operativa '
  'o sobre rutas excluidas del alcance del modelo durante el piloto.';


-- ── RN-12: mantener elegible_modelo coherente con el umbral vigente ────────
CREATE OR REPLACE FUNCTION fn_ruta_elegible()
RETURNS TRIGGER AS $$
DECLARE
    v_umbral DECIMAL;
BEGIN
    v_umbral := fn_param('RN-12', 'meses_historial_minimo');
    NEW.elegible_modelo := (NEW.meses_historial >= v_umbral AND NEW.activa);
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_ruta_elegible
    BEFORE INSERT OR UPDATE ON dim_ruta
    FOR EACH ROW EXECUTE FUNCTION fn_ruta_elegible();

COMMENT ON FUNCTION fn_ruta_elegible IS
  'RN-12. Deriva la elegibilidad del umbral vigente en lugar de dejarla como dato editable, '
  'de modo que no pueda quedar desincronizada con los meses de historial reales.';


-- ── RN-12: calcular los meses de historial desde los datos cargados ────────
-- El historial de una ruta no se escribe a mano: se mide sobre las salidas
-- realmente cargadas. El proceso de carga llama a esta funcion al cerrar cada
-- ejecucion (RF-05); el disparador anterior recalcula entonces la elegibilidad.
--
-- Cuenta meses calendario completos entre la primera y la ultima salida,
-- incluyendo el ultimo dia. No detecta huecos intermedios en el historico.
-- Las rutas sin salidas cargadas conservan su valor actual.
--
-- SECURITY DEFINER: el usuario de carga no tiene permiso para modificar las
-- dimensiones; solo puede ejecutar esta funcion, que toca unicamente
-- meses_historial. La ruta de busqueda se fija para evitar suplantaciones.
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


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  IN-4 · RN-05 / RF-20 — La recomendación hereda la accionabilidad        ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

CREATE OR REPLACE FUNCTION fn_recomendacion_accionable()
RETURNS TRIGGER AS $$
DECLARE
    v_es_paso BOOLEAN;
BEGIN
    -- La alerta apunta a una predicción; la predicción comparte dimensiones
    -- con el hecho. Se busca si existe alguna salida de paso para ese
    -- tramo, servicio y fecha.
    SELECT COALESCE(BOOL_OR(h.es_servicio_paso), FALSE) INTO v_es_paso
    FROM alerta a
    JOIN prediccion p          ON p.id_prediccion = a.id_prediccion
    LEFT JOIN hecho_salida_tramo h
           ON h.id_tramo    = p.id_tramo
          AND h.id_servicio = p.id_servicio
    WHERE a.id_alerta = NEW.id_alerta;

    NEW.es_accionable := NOT v_es_paso;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_recomendacion_accionable
    BEFORE INSERT ON recomendacion
    FOR EACH ROW EXECUTE FUNCTION fn_recomendacion_accionable();

COMMENT ON FUNCTION fn_recomendacion_accionable IS
  'IN-4 (RN-05, RF-20). Los servicios originados fuera de Trujillo no admiten recomendación '
  'de asignación porque la agencia no puede reprogramarlos. La alerta sí se emite.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  IN-7 · RN-15 — Solo se decide sobre recomendaciones accionables         ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

CREATE OR REPLACE FUNCTION fn_decision_valida()
RETURNS TRIGGER AS $$
DECLARE
    v_accionable BOOLEAN;
    v_perfil     VARCHAR(40);
BEGIN
    SELECT es_accionable INTO v_accionable
    FROM recomendacion WHERE id_recomendacion = NEW.id_recomendacion;

    IF NOT v_accionable THEN
        RAISE EXCEPTION
          'RN-05: la recomendación % no es accionable (servicio de paso); no admite decisión de programación.',
          NEW.id_recomendacion;
    END IF;

    -- RNF-03: solo el coordinador de ruta registra decisiones de programación.
    SELECT perfil INTO v_perfil FROM dim_usuario WHERE id_usuario = NEW.id_usuario;
    IF v_perfil <> 'coordinador de ruta' THEN
        RAISE EXCEPTION
          'RNF-03: el perfil "%" no puede registrar decisiones de programación.', v_perfil;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_decision_valida
    BEFORE INSERT OR UPDATE ON decision
    FOR EACH ROW EXECUTE FUNCTION fn_decision_valida();

COMMENT ON FUNCTION fn_decision_valida IS
  'IN-7 (RN-15) y RNF-03. Impide registrar decisiones sobre recomendaciones no accionables, '
  'lo que distorsionaría el indicador de adopción, y restringe el registro al coordinador de ruta.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  IN-5 · RN-11 — Un solo modelo en producción, y solo si supera baseline  ║
-- ║  (la condición ya está en CHECK; aquí se retira el anterior)             ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

CREATE OR REPLACE FUNCTION fn_modelo_produccion()
RETURNS TRIGGER AS $$
BEGIN
    IF NEW.estado_operacion = 'en produccion' THEN
        -- IR-3: las versiones no se eliminan, se retiran cambiando el estado.
        UPDATE version_modelo
        SET estado_operacion = 'retirada'
        WHERE estado_operacion = 'en produccion'
          AND id_version_modelo <> NEW.id_version_modelo;
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_modelo_produccion
    AFTER INSERT OR UPDATE OF estado_operacion ON version_modelo
    FOR EACH ROW EXECUTE FUNCTION fn_modelo_produccion();

COMMENT ON FUNCTION fn_modelo_produccion IS
  'IN-5 (RN-11) e IR-3. Al promover un modelo a producción retira el anterior cambiando su estado. '
  'Nunca lo elimina: eso rompería la reproducibilidad de las predicciones que ese modelo emitió (RNF-08).';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  IN-6 · RN-13 / RNF-01 — Sin datos personales identificables             ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

CREATE OR REPLACE FUNCTION fn_sin_datos_personales()
RETURNS TRIGGER AS $$
BEGIN
    -- Detecta patrones de DNI (8 dígitos aislados) y de correo electrónico
    -- en el texto del registro rechazado, que es el único campo de texto
    -- libre alimentado desde el sistema de origen.
    IF NEW.registro_origen ~ '(^|[^0-9])[0-9]{8}([^0-9]|$)'
       OR NEW.registro_origen ~ '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' THEN
        RAISE EXCEPTION
          'RN-13 / RNF-01: el registro contiene un posible dato personal identificable. '
          'La seudonimización debe aplicarse durante la ingesta, antes de persistir.';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_sin_datos_personales
    BEFORE INSERT OR UPDATE ON rechazo_carga
    FOR EACH ROW EXECUTE FUNCTION fn_sin_datos_personales();

COMMENT ON FUNCTION fn_sin_datos_personales IS
  'IN-6 (RN-13, RNF-01). Barrera de última línea sobre el único campo de texto libre del modelo. '
  'No sustituye la seudonimización del proceso de ingesta: la respalda. '
  'Aplicarla en la carga y no en la consulta impide que el dato identificable llegue a existir en la base.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  Monitoreo — ratio de deriva y señal de degradación                      ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

CREATE OR REPLACE FUNCTION fn_monitoreo_deriva()
RETURNS TRIGGER AS $$
DECLARE
    v_umbral DECIMAL;
BEGIN
    NEW.ratio_deriva := ROUND(NEW.error_observado / NEW.error_validacion, 4);
    v_umbral := COALESCE(fn_param('MON', 'umbral_deriva'), 1.25);
    NEW.senal_degradacion := (NEW.ratio_deriva >= v_umbral);
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_monitoreo_deriva
    BEFORE INSERT OR UPDATE ON monitoreo_desempeno
    FOR EACH ROW EXECUTE FUNCTION fn_monitoreo_deriva();

COMMENT ON FUNCTION fn_monitoreo_deriva IS
  'RF-29, RF-30. Calcula el ratio de deriva y levanta la señal de degradación. '
  'La señal solicita evaluar un reentrenamiento; no lo ejecuta (patrón Observer, componente C11).';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  IN-8 · RN-02 / RNF-09 — Integración de solo lectura                     ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
--
--  Esta regla NO se implementa aquí porque no es implementable en esta base
--  de datos: se refiere a que el sistema no escriba en el sistema de VENTA
--  DE BOLETOS, que es una base de datos externa.
--
--  Se aplica con credenciales sin permiso de escritura en el motor de ORIGEN
--  (Diseño Arquitectónico, sección 9.1). Lo que sí corresponde hacer aquí es
--  crear el rol de solo lectura con el que el sistema consultará esta base.

-- Idempotente: los roles son del servidor, no de la base, y sobreviven a un
-- DROP DATABASE. Sin esta guarda, recargar los scripts fallaria aqui.
DO $rol$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'cds_lectura') THEN
        CREATE ROLE cds_lectura NOLOGIN;
    END IF;
END
$rol$;
GRANT USAGE ON SCHEMA cds TO cds_lectura;
GRANT SELECT ON ALL TABLES IN SCHEMA cds TO cds_lectura;
ALTER DEFAULT PRIVILEGES IN SCHEMA cds GRANT SELECT ON TABLES TO cds_lectura;

COMMENT ON ROLE cds_lectura IS
  'Rol de solo lectura para consultas del tablero y de reportes. '
  'IN-8 (RN-02, RNF-09) se aplica además con credenciales de solo lectura en el sistema de venta de boletos, '
  'que es externo a esta base de datos.';
