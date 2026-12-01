-- ============================================================================
--  14_vaciar_datos_demo.sql — Elimina los datos de demostracion (06_datos_demo.sql)
--  para cargar el historico real/ficticio-calibrado con la ingesta.
--  Conserva: catalogos (dim_*), parametros de regla, usuarios y credenciales.
--  Elimina : hechos, cargas, versiones de dataset/modelo, predicciones, alertas,
--            recomendaciones, decisiones y monitoreo.
--  Ejecutar como superusuario (postgres). TRUNCATE no dispara las reglas de borrado
--  (IR-2/IR-3) porque se trata de una reinicializacion completa, no de una baja puntual.
-- ============================================================================
SET client_encoding = 'UTF8';
SET search_path = cds, public;
TRUNCATE cds.decision, cds.recomendacion, cds.alerta, cds.monitoreo_desempeno,
         cds.factor_prediccion, cds.prediccion, cds.metrica_modelo, cds.version_modelo,
         cds.version_dataset, cds.hecho_salida_tramo, cds.rechazo_carga, cds.ejecucion_carga
  RESTART IDENTITY;
-- Las rutas vuelven a estado inicial; la ingesta recalcula meses_historial (RN-12).
UPDATE cds.dim_ruta SET meses_historial = 0;
\echo 'Datos de demostracion eliminados.'
