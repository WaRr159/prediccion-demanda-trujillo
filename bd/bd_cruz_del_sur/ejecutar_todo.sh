#!/usr/bin/env bash
# ============================================================================
#  ejecutar_todo.sh — Construye la base de datos analítica desde cero
#
#  Uso:
#      ./ejecutar_todo.sh                      # usa los valores por defecto
#      PGHOST=localhost PGPORT=5432 PGUSER=postgres ./ejecutar_todo.sh
#
#  Requisitos: PostgreSQL 12 o superior (probado en 16.13).
#  El script es idempotente: elimina y recrea la base en cada ejecución.
# ============================================================================
set -euo pipefail

PGHOST="${PGHOST:-localhost}"
PGPORT="${PGPORT:-5432}"
PGUSER="${PGUSER:-postgres}"
PGDATABASE="${PGDATABASE:-cruzdelsur}"
export PGHOST PGPORT PGUSER

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "══════════════════════════════════════════════════════════════════════"
echo "  Sistema de Predicción de Demanda Horaria — Cruz del Sur S.A.C."
echo "  Construyendo la base de datos analítica en ${PGHOST}:${PGPORT}/${PGDATABASE}"
echo "══════════════════════════════════════════════════════════════════════"

psql -d postgres -q -c "DROP DATABASE IF EXISTS ${PGDATABASE};"
psql -d postgres -q -c "CREATE DATABASE ${PGDATABASE} ENCODING 'UTF8' TEMPLATE template0;"

run() {
    printf '  → %-34s' "$1"
    if psql -d "${PGDATABASE}" -v ON_ERROR_STOP=1 -q -f "${DIR}/$1" > /tmp/cds_step.log 2>&1; then
        grep -c NOTICE /tmp/cds_step.log > /dev/null 2>&1 && grep NOTICE /tmp/cds_step.log | sed 's/^psql.*NOTICE:  /\n      /' || true
        echo " OK"
    else
        echo " FALLO"
        cat /tmp/cds_step.log
        exit 1
    fi
}

run 01_esquema.sql
run 02_reglas_negocio.sql
run 03_parametros.sql
run 04_dimensiones.sql
run 05_vistas_reportes.sql
run 09_comentarios_campos.sql
run 06_datos_demo.sql

# Paso opcional: usuarios de conexion (cds_app, cds_pipeline). Solo se ejecuta
# si se definen las dos contrasenas; nunca van escritas en los archivos.
if [ -n "${CDS_CLAVE_APP:-}" ] && [ -n "${CDS_CLAVE_PIPELINE:-}" ]; then
    printf '  → %-34s' "10_roles_conexion.sql"
    psql -d "${PGDATABASE}" -v ON_ERROR_STOP=1 -q \
         -v clave_app="${CDS_CLAVE_APP}" -v clave_pipeline="${CDS_CLAVE_PIPELINE}" \
         -v base="${PGDATABASE}" -f "${DIR}/10_roles_conexion.sql" && echo " OK"
fi

# Credenciales de acceso de la aplicacion. Se ejecuta siempre: el esquema seg
# es independiente de cds y no altera el modelo documentado.
run 11_seguridad.sql
run 12_parche_funcion_historial.sql

echo
echo "══════════════════════════════════════════════════════════════════════"
echo "  Base construida. Ejecutando la verificación de reglas de negocio…"
echo "══════════════════════════════════════════════════════════════════════"
psql -d "${PGDATABASE}" -f "${DIR}/07_verificacion.sql"

# Preparacion para la ingesta (RF-01..RF-05). Con CDS_SIN_DEMO=1 se eliminan los datos de
# demostracion para cargar el historico con analitica/ingesta/cargar_datos.py.
if [ "${CDS_SIN_DEMO:-0}" = "1" ]; then
    run 14_vaciar_datos_demo.sql
fi
run 13_parche_ingesta.sql
run 15_parche_modelado.sql
