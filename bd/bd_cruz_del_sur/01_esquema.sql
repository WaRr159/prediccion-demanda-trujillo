-- ============================================================================
--  SISTEMA DE PREDICCIÓN DE DEMANDA HORARIA DE PASAJEROS MEDIANTE IA
--  Transportes Cruz del Sur S.A.C. — Agencia y terminal de Trujillo
--
--  01_esquema.sql — Estructura de la base de datos analítica
--
--  Entregable  : E-02 Base de datos analítica preparada (Acta de Alcance)
--  Paquete EDT : 3.3 Preparación e Integración de Datos
--  Motor       : PostgreSQL 16
--
--  Trazabilidad: cada tabla y columna lleva un COMMENT que referencia el
--  requisito (RF/RNF) o la regla de negocio (RN) que la origina. Esto
--  satisface RNF-13: "El sistema deberá contar con diccionario de datos y
--  documentación del linaje de cada campo desde su origen."
-- ============================================================================

-- Fuerza la codificacion del cliente. Sin esto, psql en Windows usa la pagina
-- de codigos de la consola (cp1252/cp850) y los acentos y la ñ de este archivo
-- llegarian corruptos o provocarian un error de secuencia de bytes invalida.
SET client_encoding = 'UTF8';

DROP SCHEMA IF EXISTS cds CASCADE;
CREATE SCHEMA cds;
SET search_path TO cds, public;

-- Los disparadores y funciones (02_reglas_negocio.sql) consultan tablas sin
-- prefijo de esquema. Para que funcionen con CUALQUIER usuario que se conecte
-- (cds_app, cds_pipeline, el programador desde su cliente), la ruta de busqueda
-- se fija en la base. Aplica a las conexiones nuevas.
DO $ruta$
BEGIN
    EXECUTE format('ALTER DATABASE %I SET search_path = cds, public', current_database());
END
$ruta$;

COMMENT ON SCHEMA cds IS
  'Base de datos analítica del sistema de predicción de demanda horaria. '
  'Modelo dimensional con grano a nivel de tramo (RN-03). '
  'No almacena datos personales identificables de pasajeros (RN-13, RNF-01).';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  1. DIMENSIONES                                                          ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

-- ── DIM_AGENCIA ────────────────────────────────────────────────────────────
-- Existe desde el piloto aunque contenga una sola fila: incorporarla después
-- obligaría a reestructurar la tabla de hechos y reprocesar el histórico.
CREATE TABLE dim_agencia (
    id_agencia      INTEGER      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cod_agencia     VARCHAR(10)  NOT NULL UNIQUE,
    nombre_agencia  VARCHAR(80)  NOT NULL,
    ciudad          VARCHAR(60)  NOT NULL,
    es_piloto       BOOLEAN      NOT NULL DEFAULT FALSE
);
COMMENT ON TABLE  dim_agencia IS 'Agencias en las que opera el sistema. RNF-11: su existencia anticipada permite escalar sin reestructurar el hecho.';
COMMENT ON COLUMN dim_agencia.cod_agencia IS 'Código de la agencia en el sistema de venta de boletos.';
COMMENT ON COLUMN dim_agencia.es_piloto   IS 'Verdadero solo para Trujillo durante el piloto (Acta de Alcance).';


-- ── DIM_TIEMPO ─────────────────────────────────────────────────────────────
CREATE TABLE dim_tiempo (
    id_fecha             INTEGER  PRIMARY KEY,           -- AAAAMMDD
    fecha                DATE     NOT NULL UNIQUE,
    anio                 SMALLINT NOT NULL,
    mes                  SMALLINT NOT NULL CHECK (mes BETWEEN 1 AND 12),
    dia_semana           SMALLINT NOT NULL CHECK (dia_semana BETWEEN 1 AND 7),
    es_fin_semana        BOOLEAN  NOT NULL,
    es_feriado           BOOLEAN  NOT NULL DEFAULT FALSE,
    es_vacacion_escolar  BOOLEAN  NOT NULL DEFAULT FALSE,
    CONSTRAINT ck_tiempo_id_coherente
        CHECK (id_fecha = EXTRACT(YEAR FROM fecha)::INT * 10000
                        + EXTRACT(MONTH FROM fecha)::INT * 100
                        + EXTRACT(DAY FROM fecha)::INT)
);
COMMENT ON TABLE  dim_tiempo IS 'Calendario del análisis. Cubre el histórico más el horizonte de predicción.';
COMMENT ON COLUMN dim_tiempo.dia_semana          IS '1=lunes .. 7=domingo. Variable de mayor peso en el modelo baseline (RF-06).';
COMMENT ON COLUMN dim_tiempo.es_feriado          IS 'Feriado nacional. Variable de eventos, respuesta al riesgo R2 del Acta.';
COMMENT ON COLUMN dim_tiempo.es_vacacion_escolar IS 'Periodo de vacaciones escolares. Altera el patrón de demanda.';


-- ── DIM_FRANJA_HORARIA ─────────────────────────────────────────────────────
CREATE TABLE dim_franja_horaria (
    id_franja             INTEGER     GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    hora_inicio           TIME        NOT NULL,
    hora_fin              TIME        NOT NULL,
    etiqueta_franja       VARCHAR(20) NOT NULL,
    en_ventana_operativa  BOOLEAN     NOT NULL,
    CONSTRAINT ck_franja_orden  CHECK (hora_fin > hora_inicio),
    CONSTRAINT uq_franja_rango  UNIQUE (hora_inicio, hora_fin)
);
COMMENT ON TABLE  dim_franja_horaria IS 'Franjas horarias de una hora. RN-04 acota la predicción a la ventana 06:30-22:30.';
COMMENT ON COLUMN dim_franja_horaria.en_ventana_operativa IS
  'RN-04. Verdadero si la franja cae dentro del horario de atención 06:30-22:30 verificado en el terminal de Trujillo. Las franjas fuera de la ventana no reciben predicción.';


-- ── DIM_RUTA ───────────────────────────────────────────────────────────────
CREATE TABLE dim_ruta (
    id_ruta          INTEGER     GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cod_ruta         VARCHAR(20) NOT NULL UNIQUE,
    ciudad_origen    VARCHAR(60) NOT NULL,
    ciudad_destino   VARCHAR(60) NOT NULL,
    meses_historial  SMALLINT    NOT NULL DEFAULT 0 CHECK (meses_historial >= 0),
    elegible_modelo  BOOLEAN     NOT NULL DEFAULT FALSE,
    activa           BOOLEAN     NOT NULL DEFAULT TRUE,
    CONSTRAINT ck_ruta_distinta CHECK (ciudad_origen <> ciudad_destino)
);
COMMENT ON TABLE  dim_ruta IS 'Catálogo de rutas. RN-12 excluye del modelo las rutas con menos de 24 meses de historial.';
COMMENT ON COLUMN dim_ruta.meses_historial IS 'Meses de historial disponible, calculado durante la ingesta.';
COMMENT ON COLUMN dim_ruta.elegible_modelo IS 'RN-12. Se mantiene por trigger: verdadero solo si meses_historial >= umbral vigente Y activa.';


-- ── DIM_TRAMO ──────────────────────────────────────────────────────────────
-- Dimensión separada de DIM_RUTA porque el grano del modelo es el tramo (RN-03).
CREATE TABLE dim_tramo (
    id_tramo          INTEGER       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_ruta           INTEGER       NOT NULL REFERENCES dim_ruta(id_ruta) ON DELETE RESTRICT,
    orden_tramo       SMALLINT      NOT NULL CHECK (orden_tramo >= 1),
    terminal_origen   VARCHAR(80)   NOT NULL,
    terminal_destino  VARCHAR(80)   NOT NULL,
    km_tramo          DECIMAL(7,2)  NULL CHECK (km_tramo IS NULL OR km_tramo > 0),
    CONSTRAINT uq_tramo_orden UNIQUE (id_ruta, orden_tramo)
);
COMMENT ON TABLE  dim_tramo IS 'Segmentos de cada ruta. RN-03: la ocupación es específica de cada tramo, no de la ruta completa.';
COMMENT ON COLUMN dim_tramo.orden_tramo IS 'Posición del tramo dentro del recorrido. Único por ruta.';


-- ── DIM_SERVICIO ───────────────────────────────────────────────────────────
CREATE TABLE dim_servicio (
    id_servicio         INTEGER     GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cod_servicio        VARCHAR(20) NOT NULL UNIQUE,
    categoria_servicio  VARCHAR(40) NOT NULL,
    capacidad_asientos  SMALLINT    NOT NULL CHECK (capacidad_asientos > 0)
);
COMMENT ON TABLE  dim_servicio IS 'Catálogo de servicios. La capacidad es el denominador del cálculo de ocupación.';
COMMENT ON COLUMN dim_servicio.capacidad_asientos IS 'Debe ser > 0: una capacidad cero produciría división indefinida al calcular la ocupación.';


-- ── DIM_USUARIO ────────────────────────────────────────────────────────────
-- Contiene únicamente usuarios internos (RF-32, RF-33). Ningún dato de pasajeros.
CREATE TABLE dim_usuario (
    id_usuario      INTEGER      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    usuario_acceso  VARCHAR(50)  NOT NULL UNIQUE,
    nombre_completo VARCHAR(120) NOT NULL,
    perfil          VARCHAR(40)  NOT NULL,
    activo          BOOLEAN      NOT NULL DEFAULT TRUE,
    CONSTRAINT ck_usuario_perfil CHECK (perfil IN (
        'coordinador de ruta',
        'jefatura de agencia',
        'responsable de datos e IA',
        'gerencia de operaciones'))
);
COMMENT ON TABLE  dim_usuario IS 'Usuarios internos del sistema. RNF-03: el perfil sustenta el control de acceso por roles.';
COMMENT ON COLUMN dim_usuario.perfil IS 'RNF-03. Los cuatro usuarios definidos en la sección 3.2 del SRS. Lista cerrada.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  2. CONTROL DE CARGAS  (se define antes del hecho por dependencia FK)    ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

CREATE TABLE ejecucion_carga (
    id_ejecucion_carga   BIGINT      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    fecha_hora_inicio    TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP,
    fecha_hora_fin       TIMESTAMP   NULL,
    estado               VARCHAR(20) NOT NULL,
    origen_datos         VARCHAR(60) NOT NULL,
    registros_leidos     INTEGER     NOT NULL DEFAULT 0 CHECK (registros_leidos     >= 0),
    registros_cargados   INTEGER     NOT NULL DEFAULT 0 CHECK (registros_cargados   >= 0),
    registros_rechazados INTEGER     NOT NULL DEFAULT 0 CHECK (registros_rechazados >= 0),
    CONSTRAINT ck_carga_estado CHECK (estado IN ('en ejecucion','exitosa','parcial','fallida')),
    CONSTRAINT ck_carga_fin    CHECK (fecha_hora_fin IS NULL OR fecha_hora_fin >= fecha_hora_inicio),
    CONSTRAINT ck_carga_cuadre CHECK (registros_cargados + registros_rechazados <= registros_leidos)
);
COMMENT ON TABLE  ejecucion_carga IS 'RF-05: registra fecha, hora, estado y resultado de cada proceso de carga. Sustenta el linaje de RNF-13.';
COMMENT ON CONSTRAINT ck_carga_cuadre ON ejecucion_carga IS
  'Lo cargado más lo rechazado no puede superar lo leído. Detecta errores de conteo en el pipeline de ingesta.';


CREATE TABLE rechazo_carga (
    id_rechazo          BIGINT       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_ejecucion_carga  BIGINT       NOT NULL REFERENCES ejecucion_carga(id_ejecucion_carga) ON DELETE CASCADE,
    etapa_pipeline      VARCHAR(30)  NOT NULL,
    motivo_rechazo      VARCHAR(200) NOT NULL,
    registro_origen     VARCHAR(500) NULL,
    CONSTRAINT ck_rechazo_etapa CHECK (etapa_pipeline IN
        ('validacion','limpieza','deduplicacion','carga'))
);
COMMENT ON TABLE rechazo_carga IS 'Reporte de rechazos por etapa del patrón Pipeline (Diseño Arquitectónico, sección 8).';
COMMENT ON COLUMN rechazo_carga.registro_origen IS 'Representación del registro rechazado. RN-13: no debe contener datos personales identificables.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  3. TABLA DE HECHOS                                                      ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

CREATE TABLE hecho_salida_tramo (
    id_salida_tramo         BIGINT       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_agencia              INTEGER      NOT NULL REFERENCES dim_agencia(id_agencia)        ON DELETE RESTRICT,
    id_fecha                INTEGER      NOT NULL REFERENCES dim_tiempo(id_fecha)           ON DELETE RESTRICT,
    id_franja               INTEGER      NOT NULL REFERENCES dim_franja_horaria(id_franja)  ON DELETE RESTRICT,
    id_ruta                 INTEGER      NOT NULL REFERENCES dim_ruta(id_ruta)              ON DELETE RESTRICT,
    id_tramo                INTEGER      NOT NULL REFERENCES dim_tramo(id_tramo)            ON DELETE RESTRICT,
    id_servicio             INTEGER      NOT NULL REFERENCES dim_servicio(id_servicio)      ON DELETE RESTRICT,
    hora_salida_programada  TIME         NOT NULL,
    cod_agencia_origen      VARCHAR(10)  NOT NULL,
    es_servicio_paso        BOOLEAN      NOT NULL,
    asientos_disponibles    SMALLINT     NOT NULL CHECK (asientos_disponibles >= 0),
    boletos_vendidos        SMALLINT     NOT NULL CHECK (boletos_vendidos     >= 0),
    ocupacion_pct           DECIMAL(5,2) NOT NULL CHECK (ocupacion_pct BETWEEN 0 AND 100),
    flag_demanda_censurada  BOOLEAN      NOT NULL DEFAULT FALSE,
    id_ejecucion_carga      BIGINT       NOT NULL REFERENCES ejecucion_carga(id_ejecucion_carga) ON DELETE RESTRICT,

    -- IE-4 / RN-09: una salida física es única por fecha, hora, servicio y tramo.
    -- Evita contar dos veces la misma salida publicada bajo terminales de llegada distintos.
    CONSTRAINT uq_salida_fisica UNIQUE (id_fecha, hora_salida_programada, id_servicio, id_tramo)
);
COMMENT ON TABLE hecho_salida_tramo IS
  'Tabla de hechos. Grano: una salida física en un tramo específico (RN-03). '
  'Es la decisión menos reversible del modelo: cambiarla obliga a reconstruir el histórico completo.';
COMMENT ON COLUMN hecho_salida_tramo.id_agencia             IS 'Agencia desde cuya perspectiva se analiza la salida (la del piloto).';
COMMENT ON COLUMN hecho_salida_tramo.cod_agencia_origen     IS 'Agencia donde el servicio inició su recorrido. Difiere de id_agencia en los servicios de paso. NO es redundante con id_agencia.';
COMMENT ON COLUMN hecho_salida_tramo.es_servicio_paso       IS 'RN-05. Se mantiene por trigger comparando cod_agencia_origen con la agencia del piloto. Los servicios de paso no admiten recomendación de asignación.';
COMMENT ON COLUMN hecho_salida_tramo.asientos_disponibles   IS 'RF-18. Asientos realmente comercializables en este tramo. Insumo de la alerta de disponibilidad insuficiente.';
COMMENT ON COLUMN hecho_salida_tramo.boletos_vendidos       IS 'Variable objetivo del modelo predictivo.';
COMMENT ON COLUMN hecho_salida_tramo.ocupacion_pct          IS 'Porcentaje de ocupación del tramo. Base de los umbrales RN-06 y RN-08.';
COMMENT ON COLUMN hecho_salida_tramo.flag_demanda_censurada IS
  'RN-08. Verdadero cuando ocupacion_pct >= umbral vigente (95%). Se persiste durante la ingesta y NO se recalcula al consultar: '
  'en una salida agotada los boletos vendidos miden capacidad, no demanda, y entrenarían al modelo a subestimar las horas pico.';
COMMENT ON COLUMN hecho_salida_tramo.id_ejecucion_carga     IS 'IR-5 / RNF-13: linaje. Identifica qué carga incorporó el registro.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  4. CICLO PREDICTIVO                                                     ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

CREATE TABLE version_dataset (
    id_version_dataset   INTEGER     GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    etiqueta_version     VARCHAR(30) NOT NULL UNIQUE,
    fecha_generacion     TIMESTAMP   NOT NULL DEFAULT CURRENT_TIMESTAMP,
    rango_historial_ini  DATE        NOT NULL,
    rango_historial_fin  DATE        NOT NULL,
    num_registros        INTEGER     NOT NULL CHECK (num_registros >= 0),
    hash_contenido       VARCHAR(64) NOT NULL,
    CONSTRAINT ck_dataset_rango CHECK (rango_historial_fin >= rango_historial_ini)
);
COMMENT ON TABLE version_dataset IS
  'RNF-08. Versionar el conjunto de datos es indispensable: el mismo algoritmo entrenado sobre datos distintos produce predicciones distintas. '
  'Sin esta tabla, conocer el modelo no bastaría para reproducir una predicción.';
COMMENT ON COLUMN version_dataset.hash_contenido IS 'Huella del contenido. Permite comprobar que el conjunto no fue alterado después del entrenamiento.';


CREATE TABLE version_modelo (
    id_version_modelo       INTEGER      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_version_dataset      INTEGER      NOT NULL REFERENCES version_dataset(id_version_dataset) ON DELETE RESTRICT,
    etiqueta_version        VARCHAR(30)  NOT NULL UNIQUE,
    nombre_algoritmo        VARCHAR(60)  NOT NULL,
    es_baseline             BOOLEAN      NOT NULL DEFAULT FALSE,
    supera_baseline         BOOLEAN      NULL,
    estado_operacion        VARCHAR(20)  NOT NULL DEFAULT 'en entrenamiento',
    fecha_entrenamiento     TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    justificacion_seleccion VARCHAR(500) NULL,
    CONSTRAINT ck_modelo_estado CHECK (estado_operacion IN
        ('en entrenamiento','evaluada','en produccion','retirada')),
    -- RN-11: ningún candidato pasa a operación sin superar al baseline.
    -- El baseline es la referencia y queda exento de la condición.
    CONSTRAINT ck_modelo_rn11 CHECK (
        estado_operacion <> 'en produccion'
        OR es_baseline = TRUE
        OR supera_baseline = TRUE)
);
COMMENT ON TABLE  version_modelo IS 'RF-31, RNF-08. Registro de versiones del modelo. Las versiones se retiran cambiando estado, nunca borrándolas (IR-3).';
COMMENT ON CONSTRAINT ck_modelo_rn11 ON version_modelo IS
  'RN-11: "Ningún modelo candidato puede pasar a operación si no demuestra una mejora medible respecto del baseline." '
  'Implementada como restricción de tabla para que el motor la garantice, no solo la aplicación.';

-- Solo puede existir un baseline y un modelo en producción a la vez.
CREATE UNIQUE INDEX uq_modelo_baseline   ON version_modelo (es_baseline)      WHERE es_baseline = TRUE;
CREATE UNIQUE INDEX uq_modelo_produccion ON version_modelo (estado_operacion) WHERE estado_operacion = 'en produccion';


CREATE TABLE metrica_modelo (
    id_metrica         INTEGER       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_version_modelo  INTEGER       NOT NULL REFERENCES version_modelo(id_version_modelo) ON DELETE RESTRICT,
    nombre_metrica     VARCHAR(20)   NOT NULL,
    valor_metrica      DECIMAL(12,4) NULL,
    tipo_conjunto      VARCHAR(20)   NOT NULL,
    CONSTRAINT ck_metrica_nombre CHECK (nombre_metrica IN ('MAE','RMSE','MAPE','WAPE')),
    CONSTRAINT ck_metrica_conjunto CHECK (tipo_conjunto IN ('entrenamiento','validacion','prueba')),
    CONSTRAINT uq_metrica UNIQUE (id_version_modelo, nombre_metrica, tipo_conjunto)
);
COMMENT ON TABLE  metrica_modelo IS 'RF-08: MAE, RMSE, MAPE y WAPE. Tabla hija y no columnas fijas, para que añadir una métrica no altere la estructura.';
COMMENT ON COLUMN metrica_modelo.valor_metrica IS
  'Admite NULL deliberadamente: el MAPE queda indefinido cuando la demanda observada es cero, situación frecuente en franjas sin actividad. '
  'Un NULL significa "no calculable", distinto de un cero.';


CREATE TABLE prediccion (
    id_prediccion         BIGINT       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_version_modelo     INTEGER      NOT NULL REFERENCES version_modelo(id_version_modelo)   ON DELETE RESTRICT,
    id_fecha              INTEGER      NOT NULL REFERENCES dim_tiempo(id_fecha)                ON DELETE RESTRICT,
    id_franja             INTEGER      NOT NULL REFERENCES dim_franja_horaria(id_franja)       ON DELETE RESTRICT,
    id_tramo              INTEGER      NOT NULL REFERENCES dim_tramo(id_tramo)                 ON DELETE RESTRICT,
    id_servicio           INTEGER      NOT NULL REFERENCES dim_servicio(id_servicio)           ON DELETE RESTRICT,
    demanda_predicha      DECIMAL(8,2) NOT NULL CHECK (demanda_predicha >= 0),
    ic_inferior           DECIMAL(8,2) NOT NULL,
    ic_superior           DECIMAL(8,2) NOT NULL,
    dias_horizonte        SMALLINT     NOT NULL CHECK (dias_horizonte BETWEEN 1 AND 7),
    timestamp_generacion  TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT ck_pred_ic     CHECK (ic_superior >= ic_inferior),
    CONSTRAINT ck_pred_ic_cont CHECK (demanda_predicha BETWEEN ic_inferior AND ic_superior)
);
COMMENT ON TABLE  prediccion IS 'RF-10. Grano idéntico al del hecho, lo que permite la comparación predicho/real de RF-23 por dimensiones conformadas.';
COMMENT ON COLUMN prediccion.dias_horizonte IS 'RN-10: horizonte máximo de siete días. La restricción aplica el límite en el motor, no solo en la aplicación.';
COMMENT ON COLUMN prediccion.timestamp_generacion IS 'RNF-10 y RF-11: el tablero debe mostrar este valor para que el usuario sepa si la información está vigente.';
COMMENT ON CONSTRAINT ck_pred_ic_cont ON prediccion IS 'El valor predicho debe caer dentro de su propio intervalo de confianza. Detecta errores de cálculo del intervalo.';


CREATE TABLE factor_prediccion (
    id_factor           BIGINT       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_prediccion       BIGINT       NOT NULL REFERENCES prediccion(id_prediccion) ON DELETE CASCADE,
    nombre_factor       VARCHAR(60)  NOT NULL,
    contribucion        DECIMAL(8,4) NOT NULL,
    orden_contribucion  SMALLINT     NOT NULL CHECK (orden_contribucion >= 1),
    CONSTRAINT uq_factor_orden UNIQUE (id_prediccion, orden_contribucion)
);
COMMENT ON TABLE factor_prediccion IS 'RF-13, RF-15, RNF-07. Factores explicativos ordenados por contribución, visibles en la misma pantalla de consulta.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  5. PARÁMETROS DE REGLAS DE NEGOCIO                                      ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

CREATE TABLE parametro_regla (
    id_parametro_regla  INTEGER       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cod_regla           VARCHAR(10)   NOT NULL,
    nombre_parametro    VARCHAR(60)   NOT NULL,
    valor_parametro     DECIMAL(10,4) NOT NULL,
    vigente_desde       TIMESTAMP     NOT NULL DEFAULT CURRENT_TIMESTAMP,
    vigente_hasta       TIMESTAMP     NULL,
    CONSTRAINT ck_param_vigencia CHECK (vigente_hasta IS NULL OR vigente_hasta > vigente_desde)
);
COMMENT ON TABLE parametro_regla IS
  'Patrón Specification (Diseño Arquitectónico, sección 8). Permite recalibrar umbrales sin modificar código, '
  'que es la acción de respuesta al riesgo R6 del Acta sobre alertas excesivas. '
  'La vigencia temporal permite además reinterpretar alertas antiguas sabiendo con qué valor fueron evaluadas.';

-- Un solo valor vigente por parámetro.
CREATE UNIQUE INDEX uq_param_vigente
    ON parametro_regla (cod_regla, nombre_parametro)
    WHERE vigente_hasta IS NULL;


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  6. OPERACIÓN Y DECISIÓN                                                 ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

CREATE TABLE alerta (
    id_alerta            BIGINT       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_prediccion        BIGINT       NOT NULL REFERENCES prediccion(id_prediccion)           ON DELETE RESTRICT,
    tipo_alerta          VARCHAR(30)  NOT NULL,
    valor_evaluado       DECIMAL(8,2) NOT NULL,
    id_parametro_regla   INTEGER      NOT NULL REFERENCES parametro_regla(id_parametro_regla) ON DELETE RESTRICT,
    estado_alerta        VARCHAR(20)  NOT NULL DEFAULT 'activa',
    timestamp_deteccion  TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT ck_alerta_tipo   CHECK (tipo_alerta IN
        ('alta demanda','baja demanda','disponibilidad insuficiente')),
    CONSTRAINT ck_alerta_estado CHECK (estado_alerta IN ('activa','atendida','vencida'))
);
COMMENT ON TABLE  alerta IS 'RF-16, RF-17, RF-18. Los tres escenarios previstos. Lista cerrada: el alcance no contempla otros.';
COMMENT ON COLUMN alerta.id_parametro_regla IS 'Umbral vigente con el que se evaluó. Permite reinterpretar la alerta tras una recalibración.';


CREATE TABLE recomendacion (
    id_recomendacion      BIGINT       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_alerta             BIGINT       NOT NULL REFERENCES alerta(id_alerta) ON DELETE RESTRICT,
    texto_recomendacion   VARCHAR(500) NOT NULL,
    es_accionable         BOOLEAN      NOT NULL,
    timestamp_generacion  TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_recomendacion_alerta UNIQUE (id_alerta)
);
COMMENT ON TABLE  recomendacion IS
  'RF-19, RN-01. Separada de ALERTA porque RN-05 exige emitir alerta SIN recomendación en los servicios de paso. '
  'Esa distinción además condiciona la medición: el indicador de adopción solo es correcto si el denominador cuenta las accionables.';
COMMENT ON COLUMN recomendacion.es_accionable IS 'RN-05, RF-20. Falso cuando la salida es un servicio de paso no reprogramable por la agencia. Se mantiene por trigger.';


CREATE TABLE decision (
    id_decision         BIGINT       GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_recomendacion    BIGINT       NOT NULL UNIQUE REFERENCES recomendacion(id_recomendacion) ON DELETE RESTRICT,
    id_usuario          INTEGER      NOT NULL REFERENCES dim_usuario(id_usuario)                ON DELETE RESTRICT,
    clasificacion       VARCHAR(20)  NOT NULL,
    comentario          VARCHAR(500) NULL,
    timestamp_registro  TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT ck_decision_clasif CHECK (clasificacion IN ('aceptada','ajustada','descartada'))
);
COMMENT ON TABLE  decision IS
  'RF-25 a RF-28, RN-15. Hace medible la meta del 70% de decisiones asistidas. '
  'La unicidad de id_recomendacion (IR-4) impide la doble contabilización en el indicador de adopción.';
COMMENT ON COLUMN decision.clasificacion IS 'RF-26. Lista cerrada: impide que la medición de adopción se contamine con categorías improvisadas.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  7. MONITOREO DEL MODELO                                                 ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

CREATE TABLE monitoreo_desempeno (
    id_monitoreo        BIGINT        GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    id_version_modelo   INTEGER       NOT NULL REFERENCES version_modelo(id_version_modelo) ON DELETE RESTRICT,
    id_fecha            INTEGER       NOT NULL REFERENCES dim_tiempo(id_fecha)              ON DELETE RESTRICT,
    error_observado     DECIMAL(12,4) NOT NULL CHECK (error_observado  >= 0),
    error_validacion    DECIMAL(12,4) NOT NULL CHECK (error_validacion >  0),
    ratio_deriva        DECIMAL(8,4)  NOT NULL,
    senal_degradacion   BOOLEAN       NOT NULL DEFAULT FALSE,
    CONSTRAINT uq_monitoreo UNIQUE (id_version_modelo, id_fecha)
);
COMMENT ON TABLE  monitoreo_desempeno IS 'RF-29, RF-30. Componente C11. Señala la degradación pero no ejecuta el reentrenamiento: la decisión de reentrenar es humana.';
COMMENT ON COLUMN monitoreo_desempeno.error_validacion IS 'Debe ser > 0: es el denominador del ratio de deriva.';
COMMENT ON COLUMN monitoreo_desempeno.ratio_deriva     IS 'error_observado / error_validacion. Se mantiene por trigger.';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  8. ÍNDICES                                                              ║
-- ║                                                                          ║
-- ║  Los seis índices especificados en la sección 5.5 del Diseño de Base de  ║
-- ║  Datos, derivados de los criterios de consulta del tablero.              ║
-- ║  Objetivo: respuesta inferior a tres segundos (RNF-06).                  ║
-- ╚══════════════════════════════════════════════════════════════════════════╝

CREATE INDEX ix_hecho_consulta_tablero
    ON hecho_salida_tramo (id_fecha, id_tramo, id_servicio);
COMMENT ON INDEX ix_hecho_consulta_tablero IS
  'RF-21. Filtros de fecha, ruta y franja horaria del tablero.';

CREATE INDEX ix_hecho_ruta_fecha
    ON hecho_salida_tramo (id_ruta, id_fecha);
COMMENT ON INDEX ix_hecho_ruta_fecha IS
  'RF-23. Agregados por ruta para el comparativo de demanda predicha frente a real.';

CREATE INDEX ix_prediccion_vigente
    ON prediccion (id_fecha, id_franja, id_tramo);
COMMENT ON INDEX ix_prediccion_vigente IS
  'RF-10, RF-21. Consulta de predicciones vigentes por franja.';

CREATE INDEX ix_prediccion_modelo
    ON prediccion (id_version_modelo);
COMMENT ON INDEX ix_prediccion_modelo IS
  'RNF-08. Reconstrucción de las predicciones emitidas por una versión de modelo.';

CREATE INDEX ix_alerta_bandeja
    ON alerta (estado_alerta, timestamp_deteccion DESC);
COMMENT ON INDEX ix_alerta_bandeja IS
  'RF-24. Bandeja de alertas activas ordenada por detección.';

CREATE INDEX ix_decision_semana
    ON decision (timestamp_registro);
COMMENT ON INDEX ix_decision_semana IS
  'RF-28. Cálculo del indicador semanal de adopción.';

-- Índice adicional, no previsto en el diseño: acelera el reporte R-09 de
-- demanda censurada por ruta, que recorre solo las filas marcadas.
CREATE INDEX ix_hecho_censurada
    ON hecho_salida_tramo (id_tramo, id_franja)
    WHERE flag_demanda_censurada;
COMMENT ON INDEX ix_hecho_censurada IS
  'R-09. Índice parcial: solo indexa las salidas con demanda censurada (RN-08), que son una minoría de las filas.';
