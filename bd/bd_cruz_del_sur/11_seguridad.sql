-- ============================================================================
--  11_seguridad.sql — Credenciales de acceso a la aplicacion (C12)
--
--  POR QUE UN ESQUEMA APARTE
--  dim_usuario guarda quien es cada usuario y que perfil tiene (RNF-03), pero
--  no guarda contrasenas: el modelo dimensional describe el negocio, no el
--  mecanismo de autenticacion. Anadir una columna de contrasena a dim_usuario
--  cambiaria el recuento de 136 campos que declara el documento "Diseno de Base
--  de Datos y Reportes" y haria fallar las pruebas 22, 23 y 25.
--
--  Por eso las credenciales viven en el esquema "seg". El esquema "cds" queda
--  intacto: 20 tablas, 24 claves foraneas y 136 campos, como esta documentado.
--
--  Uso:
--      psql -U postgres -d cruzdelsur -v ON_ERROR_STOP=1 -f 11_seguridad.sql
--
--  Las contrasenas de ejemplo que carga este script son de DESARROLLO. Antes
--  del piloto hay que reemplazarlas. Al final del archivo se explica como.
-- ============================================================================

SET client_encoding = 'UTF8';

CREATE SCHEMA IF NOT EXISTS seg;

COMMENT ON SCHEMA seg IS
  'Credenciales de acceso de la aplicacion (componente C12). Separado de cds para que '
  'el modelo dimensional documentado no cambie al anadir autenticacion.';

CREATE TABLE IF NOT EXISTS seg.credencial (
    id_usuario           INTEGER   PRIMARY KEY
                                   REFERENCES cds.dim_usuario(id_usuario) ON DELETE RESTRICT,
    hash_contrasena      CHAR(60)  NOT NULL CHECK (hash_contrasena LIKE '$2%$%'),
    requiere_cambio      BOOLEAN   NOT NULL DEFAULT TRUE,
    fecha_actualizacion  TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
);

COMMENT ON TABLE  seg.credencial IS
  'Una credencial por usuario del sistema. La identidad y el perfil siguen en cds.dim_usuario.';
COMMENT ON COLUMN seg.credencial.hash_contrasena IS
  'Hash BCrypt de 60 caracteres. NUNCA se almacena la contrasena en claro. '
  'Lo verifica BCryptPasswordEncoder en el backend.';
COMMENT ON COLUMN seg.credencial.requiere_cambio IS
  'Verdadero mientras el usuario conserve la contrasena inicial asignada.';
COMMENT ON COLUMN seg.credencial.fecha_actualizacion IS
  'Ultimo cambio de contrasena. Sustenta la auditoria del control de acceso.';

-- ── Vista que consume el backend ───────────────────────────────────────────
-- Une identidad, perfil y credencial en una sola fila. El backend no necesita
-- conocer la estructura de las dos tablas ni acceder a ellas por separado.
CREATE OR REPLACE VIEW seg.v_autenticacion AS
SELECT u.id_usuario,
       u.usuario_acceso,
       u.nombre_completo,
       u.perfil,
       u.activo,
       c.hash_contrasena,
       c.requiere_cambio
FROM cds.dim_usuario u
JOIN seg.credencial  c ON c.id_usuario = u.id_usuario;

COMMENT ON VIEW seg.v_autenticacion IS
  'Fuente unica de autenticacion y autorizacion del backend (RNF-03). '
  'Devuelve el perfil con el que se resuelve la autorizacion de cada operacion.';

-- ── Credenciales de desarrollo ─────────────────────────────────────────────
-- Hashes BCrypt generados y verificados fuera de la base. Las contrasenas en
-- claro correspondientes estan al final de este archivo, en un comentario,
-- porque son de desarrollo y deben reemplazarse antes del piloto.
INSERT INTO seg.credencial (id_usuario, hash_contrasena)
SELECT u.id_usuario, v.hash
FROM cds.dim_usuario u
JOIN (VALUES
    ('coord.tru.01', '$2a$10$ZIHftPFh7O0NGwmeDsHa4.PJgi.ubNzs/KLUKxRmdRWHIlO8xgU/.'),
    ('coord.tru.02', '$2a$10$27NB712CafXxPG.PzooE4Og459ejYhwgz1IsihwnBi6d5ZQhVUi5G'),
    ('jefe.tru',     '$2a$10$4.ypdoMe1ae4G4IUizGnsOd4m5dUIqDB5ylkP5XGRJctnaYNbsQPS'),
    ('datos.ia',     '$2a$10$Hp2hrvxPPHX3mwmmfuQE1uvkyR9ZUoiCITAqXXI3k7GtKy6xYfDvS'),
    ('ger.ops',      '$2a$10$mzZgNtwCsrPCU.VWy24.uuNKinWa51Vxt6gqBX2KaPtFnj.EFhAa.')
) AS v(usuario, hash) ON v.usuario = u.usuario_acceso
ON CONFLICT (id_usuario) DO NOTHING;

-- ── Permisos ───────────────────────────────────────────────────────────────
-- cds_app es el usuario del backend. Solo puede LEER la vista de autenticacion:
-- no alcanza la tabla de credenciales ni puede modificar hashes. El cambio de
-- contrasena se hace con un usuario administrador, no desde la API.
DO $permisos$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'cds_app') THEN
        GRANT USAGE  ON SCHEMA seg          TO cds_app;
        GRANT SELECT ON seg.v_autenticacion TO cds_app;
    ELSE
        RAISE NOTICE 'El rol cds_app no existe: ejecutar antes 10_roles_conexion.sql.';
    END IF;
END
$permisos$;

REVOKE ALL ON seg.credencial FROM PUBLIC;

DO $resumen$
DECLARE
    v_total INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_total FROM seg.credencial;
    RAISE NOTICE 'Credenciales cargadas: % de % usuarios.',
        v_total, (SELECT COUNT(*) FROM cds.dim_usuario);
END
$resumen$;

-- ============================================================================
--  CONTRASENAS DE DESARROLLO (reemplazar antes del piloto)
--
--      coord.tru.01 / Coord2026
--      coord.tru.02 / Coord2026
--      jefe.tru     / Jefe2026
--      datos.ia     / Datos2026
--      ger.ops      / Geren2026
--
--  Para cambiar una contrasena hay que generar el hash BCrypt fuera de la base
--  (PostgreSQL no lo hace sin la extension pgcrypto) y actualizarlo:
--
--      UPDATE seg.credencial SET hash_contrasena = '<hash>',
--                                requiere_cambio = FALSE,
--                                fecha_actualizacion = CURRENT_TIMESTAMP
--       WHERE id_usuario = (SELECT id_usuario FROM cds.dim_usuario
--                            WHERE usuario_acceso = 'jefe.tru');
--
--  El backend incluye una utilidad para generar el hash. Ver el README.
-- ============================================================================
