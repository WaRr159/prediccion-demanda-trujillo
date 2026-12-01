-- ============================================================================
--  10_roles_conexion.sql — Usuarios de conexion por componente
--
--  Crea dos usuarios con permisos minimos, ademas de cds_lectura (solo lectura,
--  creado en 02_reglas_negocio.sql):
--
--      cds_app       API / backend del tablero. Lee todo y registra decisiones.
--      cds_pipeline  Carga de datos y modelo. Lee, inserta y actualiza las tablas
--                    de carga, prediccion y monitoreo, y ejecuta
--                    fn_actualizar_historial_rutas(). Nadie puede borrar.
--
--  Los roles son del SERVIDOR, no de la base: un DROP DATABASE no los elimina,
--  y un pg_dump de la base no los incluye. Por eso este script es idempotente.
--
--  Las contrasenas NO estan en este archivo. Se pasan al ejecutarlo:
--
--      psql -U postgres -d cruzdelsur -v ON_ERROR_STOP=1 \
--           -v clave_app=MiClaveApp -v clave_pipeline=MiClavePipe \
--           -v base=cruzdelsur -f 10_roles_conexion.sql
--
--  En PowerShell, igual, en una sola linea. Usar solo letras y numeros.
--  Si un rol ya existe, se conserva su contrasena actual (no se cambia).
--
--  Propuesta de diseno del equipo de datos: ajustar los permisos a como el
--  Diseno Arquitectonico reparta los componentes. No proviene de un requisito
--  explicito del SRS; apoya RNF-03 (control de acceso) con minimo privilegio.
-- ============================================================================

-- En Windows, psql usa la pagina de codigos de la consola por defecto.
SET client_encoding = 'UTF8';

\if :{?clave_app}
\else
  \echo 'ERROR: falta -v clave_app=...'
  \quit
\endif
\if :{?clave_pipeline}
\else
  \echo 'ERROR: falta -v clave_pipeline=...'
  \quit
\endif
\if :{?base}
\else
  \echo 'ERROR: falta -v base=... (nombre de la base, p. ej. cruzdelsur)'
  \quit
\endif

SELECT NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'cds_app')      AS crear_app      \gset
SELECT NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'cds_pipeline') AS crear_pipeline \gset

\if :crear_app
  CREATE ROLE cds_app LOGIN PASSWORD :'clave_app' IN ROLE cds_lectura;
\else
  \echo 'cds_app ya existe: se conserva su contrasena.'
\endif

\if :crear_pipeline
  CREATE ROLE cds_pipeline LOGIN PASSWORD :'clave_pipeline' IN ROLE cds_lectura;
\else
  \echo 'cds_pipeline ya existe: se conserva su contrasena.'
\endif

-- Backend: registra la decision del coordinador (RNF-03 lo valida un trigger).
GRANT INSERT ON cds.decision TO cds_app;

-- Carga y modelo: escribe hechos, predicciones, versiones, alertas y monitoreo.
GRANT INSERT, UPDATE ON
      cds.hecho_salida_tramo, cds.ejecucion_carga, cds.rechazo_carga,
      cds.prediccion, cds.factor_prediccion, cds.version_modelo, cds.version_dataset,
      cds.metrica_modelo, cds.alerta, cds.recomendacion, cds.monitoreo_desempeno
  TO cds_pipeline;

-- Al cerrar cada carga, el pipeline recalcula el historial de las rutas (RN-12).
-- No modifica dim_ruta directamente: solo puede ejecutar esta funcion.
GRANT EXECUTE ON FUNCTION cds.fn_actualizar_historial_rutas() TO cds_pipeline;

-- Solo roles autorizados pueden conectarse a la base.
REVOKE CONNECT ON DATABASE :"base" FROM PUBLIC;
GRANT  CONNECT ON DATABASE :"base" TO cds_lectura;

\echo 'Roles de conexion listos: cds_app, cds_pipeline, cds_lectura.'
