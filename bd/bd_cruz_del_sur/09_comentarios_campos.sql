-- ============================================================================
--  09_comentarios_campos.sql — Documentación de los 136 campos
--
--  RNF-13: "El sistema deberá contar con diccionario de datos y documentación
--  del linaje de cada campo desde su origen."
--
--  GENERADO AUTOMÁTICAMENTE a partir del diccionario de datos del documento
--  "Diseño de Base de Datos y Reportes". La descripción de cada columna es
--  literalmente la misma que figura en ese documento, de modo que la base y
--  la documentación no puedan desincronizarse.
--
--  Para regenerar tras un cambio en el documento, volver a ejecutar el
--  extractor y reemplazar este archivo completo.
-- ============================================================================

-- Fuerza la codificacion del cliente. Sin esto, psql en Windows usa la pagina
-- de codigos de la consola (cp1252/cp850) y los acentos y la ñ de este archivo
-- llegarian corruptos o provocarian un error de secuencia de bytes invalida.
SET client_encoding = 'UTF8';

SET search_path TO cds, public;


-- ── DIM_AGENCIA ───────────────────────────────────────────────────────
COMMENT ON COLUMN dim_agencia.id_agencia IS
  'Identificador único de la agencia.';
COMMENT ON COLUMN dim_agencia.cod_agencia IS
  'Código de la agencia en el sistema de venta de boletos.';
COMMENT ON COLUMN dim_agencia.nombre_agencia IS
  'Denominación de la agencia y terminal.';
COMMENT ON COLUMN dim_agencia.ciudad IS
  'Ciudad donde se ubica la agencia.';
COMMENT ON COLUMN dim_agencia.es_piloto IS
  'Indica si la agencia forma parte del alcance del piloto. Verdadero solo para Trujillo.';

-- ── DIM_TIEMPO ────────────────────────────────────────────────────────
COMMENT ON COLUMN dim_tiempo.id_fecha IS
  'Clave de fecha en formato AAAAMMDD.';
COMMENT ON COLUMN dim_tiempo.fecha IS
  'Fecha calendario.';
COMMENT ON COLUMN dim_tiempo.anio IS
  'Año, usado para particionar consultas de largo alcance.';
COMMENT ON COLUMN dim_tiempo.mes IS
  'Mes del año, variable de estacionalidad.';
COMMENT ON COLUMN dim_tiempo.dia_semana IS
  'Día de la semana. Es la variable de mayor peso en el modelo baseline definido en RF-06.';
COMMENT ON COLUMN dim_tiempo.es_fin_semana IS
  'Indica sábado o domingo.';
COMMENT ON COLUMN dim_tiempo.es_feriado IS
  'Feriado nacional. Variable de eventos incorporada como respuesta al riesgo R2 del Acta.';
COMMENT ON COLUMN dim_tiempo.es_vacacion_escolar IS
  'Periodo de vacaciones escolares, que altera el patrón de demanda.';

-- ── DIM_FRANJA_HORARIA ────────────────────────────────────────────────
COMMENT ON COLUMN dim_franja_horaria.id_franja IS
  'Identificador de la franja horaria.';
COMMENT ON COLUMN dim_franja_horaria.hora_inicio IS
  'Hora de inicio de la franja.';
COMMENT ON COLUMN dim_franja_horaria.hora_fin IS
  'Hora de fin de la franja.';
COMMENT ON COLUMN dim_franja_horaria.etiqueta_franja IS
  'Denominación legible de la franja para el tablero, por ejemplo «06:30–07:30».';
COMMENT ON COLUMN dim_franja_horaria.en_ventana_operativa IS
  'Indica si la franja pertenece a la ventana de 06:30 a 22:30 establecida en RN-04. Las franjas fuera de la ventana no reciben predicción.';

-- ── DIM_RUTA ──────────────────────────────────────────────────────────
COMMENT ON COLUMN dim_ruta.id_ruta IS
  'Identificador único de la ruta.';
COMMENT ON COLUMN dim_ruta.cod_ruta IS
  'Código de la ruta en el sistema de venta de boletos.';
COMMENT ON COLUMN dim_ruta.ciudad_origen IS
  'Ciudad de origen de la ruta.';
COMMENT ON COLUMN dim_ruta.ciudad_destino IS
  'Ciudad de destino de la ruta.';
COMMENT ON COLUMN dim_ruta.meses_historial IS
  'Meses de historial disponible para la ruta, calculado en la ingesta.';
COMMENT ON COLUMN dim_ruta.elegible_modelo IS
  'Verdadero cuando meses_historial ≥ 24 y la ruta está activa. Aplica la exclusión de RN-12.';
COMMENT ON COLUMN dim_ruta.activa IS
  'Indica si la ruta tiene salidas programadas vigentes.';

-- ── DIM_TRAMO ─────────────────────────────────────────────────────────
COMMENT ON COLUMN dim_tramo.id_tramo IS
  'Identificador único del tramo.';
COMMENT ON COLUMN dim_tramo.id_ruta IS
  'Ruta a la que pertenece el tramo.';
COMMENT ON COLUMN dim_tramo.orden_tramo IS
  'Posición del tramo dentro del recorrido de la ruta.';
COMMENT ON COLUMN dim_tramo.terminal_origen IS
  'Terminal donde inicia el tramo.';
COMMENT ON COLUMN dim_tramo.terminal_destino IS
  'Terminal donde finaliza el tramo.';
COMMENT ON COLUMN dim_tramo.km_tramo IS
  'Distancia del tramo en kilómetros. Opcional; no interviene en la predicción.';

-- ── DIM_SERVICIO ──────────────────────────────────────────────────────
COMMENT ON COLUMN dim_servicio.id_servicio IS
  'Identificador único del servicio.';
COMMENT ON COLUMN dim_servicio.cod_servicio IS
  'Código del servicio en el sistema de venta de boletos.';
COMMENT ON COLUMN dim_servicio.categoria_servicio IS
  'Categoría comercial del servicio, que condiciona su capacidad.';
COMMENT ON COLUMN dim_servicio.capacidad_asientos IS
  'Número total de asientos del servicio. Denominador de ocupacion_pct.';

-- ── DIM_USUARIO ───────────────────────────────────────────────────────
COMMENT ON COLUMN dim_usuario.id_usuario IS
  'Identificador único del usuario.';
COMMENT ON COLUMN dim_usuario.usuario_acceso IS
  'Identificador de acceso del usuario.';
COMMENT ON COLUMN dim_usuario.nombre_completo IS
  'Nombre del usuario interno.';
COMMENT ON COLUMN dim_usuario.perfil IS
  'Perfil del usuario: coordinador de ruta, jefatura de agencia, responsable de datos e IA o gerencia de operaciones. Sustenta el control de acceso por roles de RNF-03.';
COMMENT ON COLUMN dim_usuario.activo IS
  'Indica si el usuario mantiene acceso vigente.';

-- ── HECHO_SALIDA_TRAMO ────────────────────────────────────────────────
COMMENT ON COLUMN hecho_salida_tramo.id_salida_tramo IS
  'Identificador único del hecho.';
COMMENT ON COLUMN hecho_salida_tramo.id_agencia IS
  'Agencia desde cuya perspectiva se analiza la salida.';
COMMENT ON COLUMN hecho_salida_tramo.id_fecha IS
  'Fecha de la salida.';
COMMENT ON COLUMN hecho_salida_tramo.id_franja IS
  'Franja horaria en la que se ubica la salida.';
COMMENT ON COLUMN hecho_salida_tramo.id_ruta IS
  'Ruta de la salida.';
COMMENT ON COLUMN hecho_salida_tramo.id_tramo IS
  'Tramo específico. Junto con los anteriores define el grano de RN-03.';
COMMENT ON COLUMN hecho_salida_tramo.id_servicio IS
  'Servicio que cubre la salida.';
COMMENT ON COLUMN hecho_salida_tramo.hora_salida_programada IS
  'Hora exacta de salida programada. Junto con la fecha y el servicio determina la unicidad de la salida física según RN-09.';
COMMENT ON COLUMN hecho_salida_tramo.cod_agencia_origen IS
  'Agencia donde el servicio inició su recorrido. Difiere de id_agencia en los servicios de paso.';
COMMENT ON COLUMN hecho_salida_tramo.es_servicio_paso IS
  'Verdadero cuando el servicio se originó en una agencia distinta de la del piloto. Aplica la restricción de RN-05 sobre las recomendaciones.';
COMMENT ON COLUMN hecho_salida_tramo.asientos_disponibles IS
  'Asientos realmente disponibles para comercializar en este tramo. Insumo de la alerta de disponibilidad insuficiente de RF-18.';
COMMENT ON COLUMN hecho_salida_tramo.boletos_vendidos IS
  'Boletos vendidos para este tramo. Es la variable objetivo del modelo.';
COMMENT ON COLUMN hecho_salida_tramo.ocupacion_pct IS
  'Porcentaje de ocupación del tramo. Base de los umbrales de RN-06 y RN-08.';
COMMENT ON COLUMN hecho_salida_tramo.flag_demanda_censurada IS
  'Verdadero cuando ocupacion_pct ≥ 95, conforme a RN-08. Marca los registros en que la venta subestima la demanda real.';
COMMENT ON COLUMN hecho_salida_tramo.id_ejecucion_carga IS
  'Carga que incorporó el registro. Sustenta el linaje exigido por RNF-13.';

-- ── VERSION_DATASET ───────────────────────────────────────────────────
COMMENT ON COLUMN version_dataset.id_version_dataset IS
  'Identificador de la versión del conjunto de datos.';
COMMENT ON COLUMN version_dataset.etiqueta_version IS
  'Etiqueta legible de la versión.';
COMMENT ON COLUMN version_dataset.fecha_generacion IS
  'Momento en que se consolidó el conjunto.';
COMMENT ON COLUMN version_dataset.rango_historial_ini IS
  'Fecha inicial del historial incluido.';
COMMENT ON COLUMN version_dataset.rango_historial_fin IS
  'Fecha final del historial incluido.';
COMMENT ON COLUMN version_dataset.num_registros IS
  'Cantidad de registros que componen el conjunto.';
COMMENT ON COLUMN version_dataset.hash_contenido IS
  'Huella del contenido, que permite verificar que el conjunto no fue alterado.';

-- ── VERSION_MODELO ────────────────────────────────────────────────────
COMMENT ON COLUMN version_modelo.id_version_modelo IS
  'Identificador de la versión del modelo.';
COMMENT ON COLUMN version_modelo.id_version_dataset IS
  'Conjunto de datos con el que se entrenó. Cierra la cadena de reproducibilidad de RNF-08.';
COMMENT ON COLUMN version_modelo.etiqueta_version IS
  'Etiqueta legible de la versión del modelo.';
COMMENT ON COLUMN version_modelo.nombre_algoritmo IS
  'Algoritmo empleado. Permite la comparación homogénea que exige RF-08.';
COMMENT ON COLUMN version_modelo.es_baseline IS
  'Indica si la versión corresponde al modelo baseline de RF-06.';
COMMENT ON COLUMN version_modelo.supera_baseline IS
  'Indica si el candidato demostró mejora medible frente al baseline. Nulo mientras no se evalúe.';
COMMENT ON COLUMN version_modelo.estado_operacion IS
  'Estado de la versión: en entrenamiento, evaluada, en producción o retirada.';
COMMENT ON COLUMN version_modelo.fecha_entrenamiento IS
  'Momento en que concluyó el entrenamiento.';
COMMENT ON COLUMN version_modelo.justificacion_seleccion IS
  'Justificación documentada de la selección, exigida por RF-09.';

-- ── METRICA_MODELO ────────────────────────────────────────────────────
COMMENT ON COLUMN metrica_modelo.id_metrica IS
  'Identificador del registro de métrica.';
COMMENT ON COLUMN metrica_modelo.id_version_modelo IS
  'Versión del modelo evaluada.';
COMMENT ON COLUMN metrica_modelo.nombre_metrica IS
  'Nombre de la métrica: MAE, RMSE, MAPE o WAPE, conforme a RF-08.';
COMMENT ON COLUMN metrica_modelo.valor_metrica IS
  'Valor obtenido. Admite nulo lógico cuando la métrica es indefinida, como el MAPE ante demanda cero.';
COMMENT ON COLUMN metrica_modelo.tipo_conjunto IS
  'Conjunto sobre el que se calculó: entrenamiento, validación o prueba.';

-- ── PREDICCION ────────────────────────────────────────────────────────
COMMENT ON COLUMN prediccion.id_prediccion IS
  'Identificador único de la predicción.';
COMMENT ON COLUMN prediccion.id_version_modelo IS
  'Modelo que generó la predicción. Requisito de RNF-08.';
COMMENT ON COLUMN prediccion.id_fecha IS
  'Fecha predicha.';
COMMENT ON COLUMN prediccion.id_franja IS
  'Franja horaria predicha.';
COMMENT ON COLUMN prediccion.id_tramo IS
  'Tramo predicho.';
COMMENT ON COLUMN prediccion.id_servicio IS
  'Servicio al que corresponde la predicción.';
COMMENT ON COLUMN prediccion.demanda_predicha IS
  'Demanda estimada de pasajeros para el tramo y la franja.';
COMMENT ON COLUMN prediccion.ic_inferior IS
  'Límite inferior del intervalo de confianza, exigido por RF-14.';
COMMENT ON COLUMN prediccion.ic_superior IS
  'Límite superior del intervalo de confianza.';
COMMENT ON COLUMN prediccion.dias_horizonte IS
  'Días de anticipación de la predicción. La restricción aplica el límite de RN-10.';
COMMENT ON COLUMN prediccion.timestamp_generacion IS
  'Momento de generación, que el tablero debe mostrar según RNF-10 y RF-11.';

-- ── FACTOR_PREDICCION ─────────────────────────────────────────────────
COMMENT ON COLUMN factor_prediccion.id_factor IS
  'Identificador del factor.';
COMMENT ON COLUMN factor_prediccion.id_prediccion IS
  'Predicción que el factor explica.';
COMMENT ON COLUMN factor_prediccion.nombre_factor IS
  'Nombre legible del factor, por ejemplo día de la semana o feriado próximo.';
COMMENT ON COLUMN factor_prediccion.contribucion IS
  'Magnitud de la contribución del factor a la predicción.';
COMMENT ON COLUMN factor_prediccion.orden_contribucion IS
  'Posición del factor al ordenarlos por contribución, conforme a RF-15.';

-- ── ALERTA ────────────────────────────────────────────────────────────
COMMENT ON COLUMN alerta.id_alerta IS
  'Identificador de la alerta.';
COMMENT ON COLUMN alerta.id_prediccion IS
  'Predicción sobre la que se detectó la alerta.';
COMMENT ON COLUMN alerta.tipo_alerta IS
  'Tipo: alta demanda (RF-16), baja demanda (RF-17) o disponibilidad insuficiente (RF-18).';
COMMENT ON COLUMN alerta.valor_evaluado IS
  'Valor que activó la alerta, conservado para auditoría.';
COMMENT ON COLUMN alerta.id_parametro_regla IS
  'Umbral vigente con el que se evaluó. Permite reinterpretar alertas antiguas tras una recalibración.';
COMMENT ON COLUMN alerta.estado_alerta IS
  'Estado: activa, atendida o vencida.';
COMMENT ON COLUMN alerta.timestamp_deteccion IS
  'Momento de detección de la alerta.';

-- ── RECOMENDACION ─────────────────────────────────────────────────────
COMMENT ON COLUMN recomendacion.id_recomendacion IS
  'Identificador de la recomendación.';
COMMENT ON COLUMN recomendacion.id_alerta IS
  'Alerta que originó la recomendación.';
COMMENT ON COLUMN recomendacion.texto_recomendacion IS
  'Contenido informativo de la recomendación, conforme a RF-19 y RN-01.';
COMMENT ON COLUMN recomendacion.es_accionable IS
  'Falso cuando la salida corresponde a un servicio de paso no reprogramable por la agencia, según RN-05 y RF-20.';
COMMENT ON COLUMN recomendacion.timestamp_generacion IS
  'Momento de generación de la recomendación.';

-- ── DECISION ──────────────────────────────────────────────────────────
COMMENT ON COLUMN decision.id_decision IS
  'Identificador de la decisión.';
COMMENT ON COLUMN decision.id_recomendacion IS
  'Recomendación sobre la que se decidió. La unicidad impide registrar dos decisiones para la misma recomendación.';
COMMENT ON COLUMN decision.id_usuario IS
  'Usuario que registró la decisión.';
COMMENT ON COLUMN decision.clasificacion IS
  'Clasificación exigida por RF-26: aceptada, ajustada o descartada.';
COMMENT ON COLUMN decision.comentario IS
  'Comentario opcional del coordinador, previsto en RF-27.';
COMMENT ON COLUMN decision.timestamp_registro IS
  'Momento del registro de la decisión.';

-- ── EJECUCION_CARGA ───────────────────────────────────────────────────
COMMENT ON COLUMN ejecucion_carga.id_ejecucion_carga IS
  'Identificador de la ejecución de carga.';
COMMENT ON COLUMN ejecucion_carga.fecha_hora_inicio IS
  'Inicio del proceso de carga.';
COMMENT ON COLUMN ejecucion_carga.fecha_hora_fin IS
  'Fin del proceso. Nulo mientras la carga está en ejecución.';
COMMENT ON COLUMN ejecucion_carga.estado IS
  'Estado: en ejecución, exitosa, parcial o fallida.';
COMMENT ON COLUMN ejecucion_carga.origen_datos IS
  'Fuente de la carga: sistema de venta de boletos o fuente de calendario.';
COMMENT ON COLUMN ejecucion_carga.registros_leidos IS
  'Registros leídos del origen.';
COMMENT ON COLUMN ejecucion_carga.registros_cargados IS
  'Registros incorporados a la base analítica.';
COMMENT ON COLUMN ejecucion_carga.registros_rechazados IS
  'Registros rechazados. Debe coincidir con el conteo en RECHAZO_CARGA.';

-- ── RECHAZO_CARGA ─────────────────────────────────────────────────────
COMMENT ON COLUMN rechazo_carga.id_rechazo IS
  'Identificador del rechazo.';
COMMENT ON COLUMN rechazo_carga.id_ejecucion_carga IS
  'Ejecución en la que se produjo el rechazo.';
COMMENT ON COLUMN rechazo_carga.etapa_pipeline IS
  'Etapa que rechazó el registro: validación, limpieza, deduplicación o carga.';
COMMENT ON COLUMN rechazo_carga.motivo_rechazo IS
  'Causa del rechazo, conforme a RF-02 y RF-03.';
COMMENT ON COLUMN rechazo_carga.registro_origen IS
  'Representación del registro rechazado, sin datos personales identificables.';

-- ── PARAMETRO_REGLA ───────────────────────────────────────────────────
COMMENT ON COLUMN parametro_regla.id_parametro_regla IS
  'Identificador del parámetro.';
COMMENT ON COLUMN parametro_regla.cod_regla IS
  'Regla de negocio a la que corresponde: RN-06, RN-07, RN-08, RN-10 o RN-12.';
COMMENT ON COLUMN parametro_regla.nombre_parametro IS
  'Nombre del parámetro, por ejemplo umbral de baja demanda.';
COMMENT ON COLUMN parametro_regla.valor_parametro IS
  'Valor vigente. Los valores iniciales son los fijados en el SRS: 45 % para RN-06, 125 % para RN-07, 95 % para RN-08, 7 días para RN-10 y 24 meses para RN-12.';
COMMENT ON COLUMN parametro_regla.vigente_desde IS
  'Inicio de vigencia del valor.';
COMMENT ON COLUMN parametro_regla.vigente_hasta IS
  'Fin de vigencia. Nulo para el valor vigente. El historial permite reinterpretar alertas antiguas.';

-- ── MONITOREO_DESEMPENO ───────────────────────────────────────────────
COMMENT ON COLUMN monitoreo_desempeno.id_monitoreo IS
  'Identificador del registro de monitoreo.';
COMMENT ON COLUMN monitoreo_desempeno.id_version_modelo IS
  'Versión del modelo monitoreada.';
COMMENT ON COLUMN monitoreo_desempeno.id_fecha IS
  'Fecha del corte de monitoreo.';
COMMENT ON COLUMN monitoreo_desempeno.error_observado IS
  'Error medido en operación.';
COMMENT ON COLUMN monitoreo_desempeno.error_validacion IS
  'Error obtenido en validación, usado como referencia.';
COMMENT ON COLUMN monitoreo_desempeno.ratio_deriva IS
  'Cociente entre el error observado y el de validación. Base de la detección de degradación de RF-30.';
COMMENT ON COLUMN monitoreo_desempeno.senal_degradacion IS
  'Verdadero cuando el ratio supera el umbral definido. Activa la solicitud de evaluación de reentrenamiento.';


-- ── Verificación: ningún campo puede quedar sin documentar ────────────────
DO $$
DECLARE v_n INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_n
    FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    JOIN pg_attribute a ON a.attrelid = c.oid
    WHERE n.nspname='cds' AND c.relkind='r' AND a.attnum>0 AND NOT a.attisdropped
      AND col_description(c.oid, a.attnum) IS NULL;
    IF v_n > 0 THEN
        RAISE EXCEPTION 'RNF-13 incumplido: % campo(s) sin documentar.', v_n;
    END IF;
    RAISE NOTICE 'RNF-13: los 136 campos estan documentados.';
END $$;