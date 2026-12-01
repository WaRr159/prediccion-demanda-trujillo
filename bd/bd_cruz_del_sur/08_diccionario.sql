-- ============================================================================
--  08_diccionario.sql — Exporta el diccionario de datos desde el catálogo
--
--  No es un documento escrito a mano: se genera leyendo la propia base. Si
--  alguien agrega una columna sin documentarla, aparece aquí sin descripción.
--  Esto mantiene sincronizados el documento "Diseño de Base de Datos y
--  Reportes" y la implementación, y satisface RNF-13.
--
--  Uso:
--      psql -d cruzdelsur -f 08_diccionario.sql > diccionario_datos.txt
--      psql -d cruzdelsur -A -F';' -f 08_diccionario.sql > diccionario.csv
-- ============================================================================

-- Fuerza la codificacion del cliente. Sin esto, psql en Windows usa la pagina
-- de codigos de la consola (cp1252/cp850) y los acentos y la ñ de este archivo
-- llegarian corruptos o provocarian un error de secuencia de bytes invalida.
SET client_encoding = 'UTF8';

SET search_path TO cds, public;

\echo '═══════════════════════════════════════════════════════════════════════'
\echo '  DICCIONARIO DE DATOS — generado desde el catálogo de PostgreSQL'
\echo '═══════════════════════════════════════════════════════════════════════'
\echo ''

SELECT
    c.relname                                           AS tabla,
    a.attnum                                            AS n,
    a.attname                                           AS campo,
    UPPER(SPLIT_PART(FORMAT_TYPE(a.atttypid, a.atttypmod), '(', 1)) AS tipo_dato,
    COALESCE(NULLIF(SUBSTRING(FORMAT_TYPE(a.atttypid, a.atttypmod) FROM '\((.*)\)'), ''), '—')
                                                        AS longitud,
    CONCAT_WS(', ',
        CASE WHEN EXISTS (SELECT 1 FROM pg_constraint k
                          WHERE k.conrelid = c.oid AND k.contype = 'p'
                            AND a.attnum = ANY(k.conkey)) THEN 'PK' END,
        CASE WHEN EXISTS (SELECT 1 FROM pg_constraint k
                          WHERE k.conrelid = c.oid AND k.contype = 'f'
                            AND a.attnum = ANY(k.conkey)) THEN 'FK' END,
        CASE WHEN EXISTS (SELECT 1 FROM pg_constraint k
                          WHERE k.conrelid = c.oid AND k.contype = 'u'
                            AND a.attnum = ANY(k.conkey)) THEN 'UNIQUE' END,
        CASE WHEN a.attnotnull THEN 'NOT NULL' END
    )                                                   AS restriccion,
    COALESCE(col_description(c.oid, a.attnum), '⚠ SIN DOCUMENTAR') AS descripcion
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
JOIN pg_attribute a ON a.attrelid = c.oid
WHERE n.nspname = 'cds'
  AND c.relkind = 'r'
  AND a.attnum > 0
  AND NOT a.attisdropped
ORDER BY c.relname, a.attnum;

\echo ''
\echo '── Restricciones CHECK declaradas ─────────────────────────────────────'
SELECT  rel.relname                      AS tabla,
        con.conname                      AS restriccion,
        PG_GET_CONSTRAINTDEF(con.oid)    AS definicion
FROM pg_constraint con
JOIN pg_class     rel ON rel.oid = con.conrelid
JOIN pg_namespace nsp ON nsp.oid = rel.relnamespace
WHERE nsp.nspname = 'cds' AND con.contype = 'c'
ORDER BY rel.relname, con.conname;

\echo ''
\echo '── Índices ────────────────────────────────────────────────────────────'
SELECT  tablename AS tabla, indexname AS indice, indexdef AS definicion
FROM pg_indexes WHERE schemaname = 'cds'
ORDER BY tablename, indexname;

\echo ''
\echo '── Resumen ────────────────────────────────────────────────────────────'
SELECT
    (SELECT COUNT(*) FROM information_schema.tables
      WHERE table_schema='cds' AND table_type='BASE TABLE')          AS tablas,
    (SELECT COUNT(*) FROM information_schema.columns
      WHERE table_schema='cds')                                      AS campos,
    (SELECT COUNT(*) FROM pg_constraint con
     JOIN pg_class r ON r.oid=con.conrelid
     JOIN pg_namespace n ON n.oid=r.relnamespace
      WHERE n.nspname='cds' AND con.contype='f')                     AS claves_foraneas,
    (SELECT COUNT(*) FROM pg_constraint con
     JOIN pg_class r ON r.oid=con.conrelid
     JOIN pg_namespace n ON n.oid=r.relnamespace
      WHERE n.nspname='cds' AND con.contype='c')                     AS restricciones_check,
    (SELECT COUNT(*) FROM pg_indexes WHERE schemaname='cds')         AS indices,
    (SELECT COUNT(*) FROM information_schema.views
      WHERE table_schema='cds')                                      AS vistas,
    (SELECT COUNT(*) FROM information_schema.triggers
      WHERE trigger_schema='cds')                                    AS disparadores;

\echo ''
\echo '── Campos sin documentar (deben ser 0 para cumplir RNF-13) ────────────'
SELECT c.relname AS tabla, a.attname AS campo
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
JOIN pg_attribute a ON a.attrelid = c.oid
WHERE n.nspname='cds' AND c.relkind='r' AND a.attnum>0 AND NOT a.attisdropped
  AND col_description(c.oid, a.attnum) IS NULL
ORDER BY 1, 2;
