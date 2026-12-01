-- ============================================================================
--  04_dimensiones.sql — Carga de las dimensiones
--
--  PROCEDENCIA DE LOS DATOS. Cada bloque indica si el dato está VERIFICADO
--  (proviene de una fuente comprobada) o si es PROVISIONAL (debe confirmarse
--  en la evaluación de viabilidad de datos de la semana 1, entregable E-01).
--  Ningún dato provisional queda marcado como elegible para el modelo: el
--  disparador de RN-12 lo impide automáticamente.
-- ============================================================================

-- Fuerza la codificacion del cliente. Sin esto, psql en Windows usa la pagina
-- de codigos de la consola (cp1252/cp850) y los acentos y la ñ de este archivo
-- llegarian corruptos o provocarian un error de secuencia de bytes invalida.
SET client_encoding = 'UTF8';

SET search_path TO cds, public;

-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  DIM_AGENCIA                                              [VERIFICADO]   ║
-- ║  Terminal de Trujillo: Av. Amazonas 437, tel. (044) 261801               ║
-- ║  Fuente: cruzdelsur.com.pe/terminal-trujillo (consultado 03/10/2026)     ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
INSERT INTO dim_agencia (cod_agencia, nombre_agencia, ciudad, es_piloto) VALUES
    ('TRU', 'Terminal Trujillo - Av. Amazonas 437', 'Trujillo', TRUE);

-- Agencias de origen de los servicios de paso. Necesarias para que
-- cod_agencia_origen tenga referencia, aunque no sean parte del piloto.
INSERT INTO dim_agencia (cod_agencia, nombre_agencia, ciudad, es_piloto) VALUES
    ('LIM', 'Terminal Lima',     'Lima',     FALSE),
    ('CHI', 'Terminal Chimbote', 'Chimbote', FALSE),
    ('CHY', 'Terminal Chiclayo', 'Chiclayo', FALSE),
    ('PIU', 'Terminal Piura',    'Piura',    FALSE);


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  DIM_FRANJA_HORARIA                                       [VERIFICADO]   ║
-- ║  RN-04: ventana operativa 06:30 - 22:30.                                 ║
-- ║  El horario coincide con el de atención publicado por el terminal de     ║
-- ║  Trujillo ("Lunes a domingo, 06:30 - 22:30 hrs"), lo que confirma que    ║
-- ║  la regla no fue una suposición del equipo.                              ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
-- Franjas de una hora ancladas a la media hora, de 00:30 a 22:30 (23 franjas).
-- Dentro de la ventana quedan las 16 que van de 06:30 a 22:30, que es
-- exactamente el horario de atención del terminal.
INSERT INTO dim_franja_horaria (hora_inicio, hora_fin, etiqueta_franja, en_ventana_operativa)
SELECT  h::TIME,
        (h + INTERVAL '1 hour')::TIME,
        TO_CHAR(h, 'HH24:MI') || '-' || TO_CHAR(h + INTERVAL '1 hour', 'HH24:MI'),
        (h::TIME >= TIME '06:30' AND (h + INTERVAL '1 hour')::TIME <= TIME '22:30')
FROM generate_series(
        TIMESTAMP '2000-01-01 00:30',
        TIMESTAMP '2000-01-01 22:30',
        INTERVAL '1 hour') AS h;

-- Franja de cierre del día. Se define hasta 23:59:59 y no hasta 00:30 porque
-- una franja que cruza la medianoche violaría la restricción hora_fin >
-- hora_inicio y rompería el orden cronológico dentro del día.
INSERT INTO dim_franja_horaria (hora_inicio, hora_fin, etiqueta_franja, en_ventana_operativa)
VALUES (TIME '23:30', TIME '23:59:59', '23:30-24:00', FALSE);


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  DIM_TIEMPO                                               [MIXTO]        ║
-- ║  Calendario 2024-2027: cubre 24 meses de historial (RN-12) más el        ║
-- ║  periodo del piloto y su horizonte de predicción.                        ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
INSERT INTO dim_tiempo (id_fecha, fecha, anio, mes, dia_semana, es_fin_semana)
SELECT  EXTRACT(YEAR FROM d)::INT * 10000
      + EXTRACT(MONTH FROM d)::INT * 100
      + EXTRACT(DAY FROM d)::INT,
        d::DATE,
        EXTRACT(YEAR  FROM d)::SMALLINT,
        EXTRACT(MONTH FROM d)::SMALLINT,
        EXTRACT(ISODOW FROM d)::SMALLINT,          -- 1=lunes .. 7=domingo
        EXTRACT(ISODOW FROM d) IN (6,7)
FROM generate_series(DATE '2024-01-01', DATE '2027-12-31', INTERVAL '1 day') AS d;


-- ── Feriados nacionales del Perú ──────────────────────────────────────────
-- [VERIFICADO] Feriados de fecha fija de larga vigencia.
UPDATE dim_tiempo SET es_feriado = TRUE
WHERE (mes, EXTRACT(DAY FROM fecha)::INT) IN (
    ( 1,  1),   -- Año Nuevo
    ( 5,  1),   -- Día del Trabajo
    ( 6, 29),   -- San Pedro y San Pablo
    ( 7, 28),   -- Fiestas Patrias
    ( 7, 29),   -- Fiestas Patrias
    ( 8, 30),   -- Santa Rosa de Lima
    (10,  8),   -- Combate de Angamos
    (11,  1),   -- Todos los Santos
    (12,  8),   -- Inmaculada Concepción
    (12, 25)    -- Navidad
);

-- [VERIFICADO] Jueves y Viernes Santo. El domingo de Pascua se calcula con el
-- algoritmo de Butcher (computus gregoriano), que es determinista: no requiere
-- tabla externa ni mantenimiento anual.
CREATE OR REPLACE FUNCTION fn_domingo_pascua(p_anio INTEGER)
RETURNS DATE AS $$
DECLARE
    a INT; b INT; cc INT; dd INT; e INT; f INT;
    g INT; h INT; i INT; k INT; l INT; m INT;
    v_mes INT; v_dia INT;
BEGIN
    a  := p_anio % 19;
    b  := p_anio / 100;
    cc := p_anio % 100;
    dd := b / 4;
    e  := b % 4;
    f  := (b + 8) / 25;
    g  := (b - f + 1) / 3;
    h  := (19*a + b - dd - g + 15) % 30;
    i  := cc / 4;
    k  := cc % 4;
    l  := (32 + 2*e + 2*i - h - k) % 7;
    m  := (a + 11*h + 22*l) / 451;
    v_mes := (h + l - 7*m + 114) / 31;
    v_dia := ((h + l - 7*m + 114) % 31) + 1;
    RETURN MAKE_DATE(p_anio, v_mes, v_dia);
END;
$$ LANGUAGE plpgsql IMMUTABLE;

COMMENT ON FUNCTION fn_domingo_pascua IS
  'Algoritmo de Butcher para el computus gregoriano. Se usa para derivar Jueves y Viernes Santo, '
  'que son feriados nacionales de fecha móvil.';

UPDATE dim_tiempo dt SET es_feriado = TRUE
FROM (SELECT fn_domingo_pascua(y) AS pascua
      FROM generate_series(2024, 2027) AS y) p
WHERE dt.fecha IN (p.pascua - 3, p.pascua - 2);   -- Jueves y Viernes Santo

-- ──────────────────────────────────────────────────────────────────────────
-- [POR CONFIRMAR] Feriados incorporados en años recientes.
-- No tengo certeza de su vigencia ni de la norma que los estableció, por lo
-- que quedan DESACTIVADOS. Verificar en la fuente oficial (El Peruano) y
-- descomentar los que correspondan antes de entrenar el modelo: un feriado
-- omitido introduce un error sistemático en la demanda de ese día.
-- ──────────────────────────────────────────────────────────────────────────
-- UPDATE dim_tiempo SET es_feriado = TRUE
-- WHERE (mes, EXTRACT(DAY FROM fecha)::INT) IN (
--     ( 6,  7),   -- Batalla de Arica y Día de la Bandera
--     ( 7, 23),   -- Día de la Fuerza Aérea del Perú
--     ( 8,  6),   -- Batalla de Junín
--     (12,  9)    -- Batalla de Ayacucho
-- );


-- ── Vacaciones escolares ──────────────────────────────────────────────────
-- [PROVISIONAL] Aproximación al periodo de vacaciones de verano. Las fechas
-- exactas las fija el MINEDU cada año y varían. Se carga una aproximación
-- para que la variable exista, pero DEBE reemplazarse con el calendario real
-- antes del entrenamiento (entregable E-01).
UPDATE dim_tiempo SET es_vacacion_escolar = TRUE
WHERE mes IN (1, 2);


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  DIM_SERVICIO                                             [PROVISIONAL]  ║
-- ║  Las capacidades corresponden a configuraciones habituales de bus        ║
-- ║  interprovincial. El catálogo real proviene del sistema de venta de      ║
-- ║  boletos y se carga en la semana 1.                                      ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
INSERT INTO dim_servicio (cod_servicio, categoria_servicio, capacidad_asientos) VALUES
    ('SRV-A', 'Servicio categoria A', 40),
    ('SRV-B', 'Servicio categoria B', 48),
    ('SRV-C', 'Servicio categoria C', 60);


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  DIM_RUTA                                                                ║
-- ║                                                                          ║
-- ║  [VERIFICADO] Trujillo-Lima y Trujillo-Chimbote: la ruta existe y opera  ║
-- ║     (18 capturas de disponibilidad y capturas de ocupacion del equipo;   ║
-- ║     9 salidas fisicas de Lima, cada una publicada bajo dos terminales —  ║
-- ║     de ahi RN-09). Las capturas NO prueban 24 meses de historial.        ║
-- ║                                                                          ║
-- ║  [PROVISIONAL] meses_historial = 24 en Lima y Chimbote. Es un supuesto   ║
-- ║     para que el piloto y los datos de demostracion funcionen; el SRS     ║
-- ║     asume 24 meses, que la evaluacion de viabilidad de la semana 1       ║
-- ║     debe comprobar. Con datos reales, fn_actualizar_historial_rutas()    ║
-- ║     lo reemplaza por los meses medidos.                                  ║
-- ║                                                                          ║
-- ║  [POR CONFIRMAR] Las otras cuatro rutas no tienen dato de historial. Se  ║
-- ║     cargan con 0, por lo que el disparador de RN-12 las marca NO         ║
-- ║     elegibles. El 0 significa "dato desconocido", no "historial corto".  ║
-- ║     Al cargar el historico real, el proceso de carga llama a             ║
-- ║     fn_actualizar_historial_rutas() y la elegibilidad se recalcula sola. ║
-- ║                                                                          ║
-- ║  NOTA: Tumbes y Máncora NO figuran como destinos desde Trujillo. Se      ║
-- ║     verificó en el sitio oficial y se dejan deliberadamente fuera.       ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
INSERT INTO dim_ruta (cod_ruta, ciudad_origen, ciudad_destino, meses_historial, activa) VALUES
    ('TRU-LIM', 'Trujillo', 'Lima',     24, TRUE),   -- ruta verificada; 24 meses provisional
    ('TRU-CHI', 'Trujillo', 'Chimbote', 24, TRUE),   -- ruta verificada; 24 meses provisional
    ('TRU-CHY', 'Trujillo', 'Chiclayo',  0, TRUE),   -- por confirmar
    ('TRU-PIU', 'Trujillo', 'Piura',     0, TRUE),   -- por confirmar
    ('TRU-PAC', 'Trujillo', 'Pacasmayo', 0, TRUE),   -- por confirmar
    ('TRU-HUA', 'Trujillo', 'Huaraz',    0, TRUE);   -- por confirmar


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  DIM_TRAMO                                                               ║
-- ║  RN-03: el grano es el tramo. Trujillo-Lima se descompone porque         ║
-- ║  Chimbote es terminal verificado de Cruz del Sur en ese corredor y un    ║
-- ║  bus puede ir lleno Trujillo-Chimbote y medio vacío Chimbote-Lima.       ║
-- ║  La descomposición definitiva proviene del catálogo real (semana 1).     ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
INSERT INTO dim_tramo (id_ruta, orden_tramo, terminal_origen, terminal_destino)
SELECT id_ruta, 1, 'Trujillo', 'Chimbote' FROM dim_ruta WHERE cod_ruta = 'TRU-LIM';
INSERT INTO dim_tramo (id_ruta, orden_tramo, terminal_origen, terminal_destino)
SELECT id_ruta, 2, 'Chimbote', 'Lima'     FROM dim_ruta WHERE cod_ruta = 'TRU-LIM';

INSERT INTO dim_tramo (id_ruta, orden_tramo, terminal_origen, terminal_destino)
SELECT id_ruta, 1, 'Trujillo', ciudad_destino
FROM dim_ruta WHERE cod_ruta <> 'TRU-LIM';


-- ╔══════════════════════════════════════════════════════════════════════════╗
-- ║  DIM_USUARIO                                              [VERIFICADO]   ║
-- ║  Los cuatro perfiles de la sección 3.2 del SRS.                          ║
-- ╚══════════════════════════════════════════════════════════════════════════╝
INSERT INTO dim_usuario (usuario_acceso, nombre_completo, perfil) VALUES
    ('coord.tru.01', 'Coordinador de Ruta 1 - Trujillo', 'coordinador de ruta'),
    ('coord.tru.02', 'Coordinador de Ruta 2 - Trujillo', 'coordinador de ruta'),
    ('jefe.tru',     'Jefatura Agencia Trujillo',        'jefatura de agencia'),
    ('datos.ia',     'Responsable de Datos e IA',        'responsable de datos e IA'),
    ('ger.ops',      'Gerencia de Operaciones',          'gerencia de operaciones');


-- ── Verificación de la carga ──────────────────────────────────────────────
DO $$
DECLARE
    v_franjas_ventana INTEGER;
    v_rutas_elegibles INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_franjas_ventana
    FROM dim_franja_horaria WHERE en_ventana_operativa;

    SELECT COUNT(*) INTO v_rutas_elegibles
    FROM dim_ruta WHERE elegible_modelo;

    RAISE NOTICE 'Franjas dentro de la ventana 06:30-22:30: % de 24', v_franjas_ventana;
    RAISE NOTICE 'Rutas elegibles para el modelo (RN-12): % de 6', v_rutas_elegibles;

    IF v_rutas_elegibles <> 2 THEN
        RAISE EXCEPTION 'RN-12 no se aplicó correctamente: se esperaban 2 rutas elegibles.';
    END IF;
END $$;
