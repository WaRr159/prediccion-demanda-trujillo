# Carga de datos — Sistema de Predicción de Demanda Horaria (Cruz del Sur, piloto Trujillo)

> **Modelado, predicción, alertas y monitoreo:** ver `modelado/LEEME.md` (se ejecuta después de esta carga).

Cubre RF-01 (cargar históricos), RF-02 (validar), RF-03 (limpiar), RF-04 (consolidar),
RF-05 (registrar la carga) y RF-12 (conector de solo lectura). Componentes: **C13** `conector_archivos.py`
y **C1** `pipeline.py` + `etapas.py`.

## Qué hay
| Carpeta | Contenido |
|---|---|
| `calibracion/` | `calibracion_excel.json`: plantillas de salidas por día de la semana sacadas de `CruzDelSur_Trujillo_9-15oct2026.xlsx` |
| `calendario/` | `calendario_2024_2026.csv`: feriados y vacaciones escolares (tus tablas); columna `origen` = `tabla` o `supuesto` |
| `generador/` | `generar_datos.py` (crea los CSV ficticios), `calibrar_desde_excel.py`, `crear_calendario.py` |
| `ingesta/` | `cargar_datos.py` (ejecutable), `conector_archivos.py`, `pipeline.py`, `etapas.py`, `config.py` |
| `modelado/` | Modelos, predicción a 7 días, alertas, monitoreo y exportación (ver su LEEME) |
| `datos_origen/` | (se crea al generar) `catalogos/`, `programacion_salidas.csv`, `ventas/ventas_AAAA-MM.csv` |

## Pasos en Windows (PowerShell)
1. **Python 3.11 o superior** (si `python --version` no funciona): https://www.python.org/downloads/ → instalar marcando *Add python.exe to PATH*.
2. **Preparar la base** (como `postgres`; ajusta la ruta a donde descomprimiste `bd_cruz_del_sur`):
   ```
   cd D:\Proyecto\bd\bd_cruz_del_sur
   psql -h 127.0.0.1 -U postgres -d cruzdelsur -f 14_vaciar_datos_demo.sql
   psql -h 127.0.0.1 -U postgres -d cruzdelsur -f 13_parche_ingesta.sql
   psql -h 127.0.0.1 -U postgres -d cruzdelsur -f 15_parche_modelado.sql
   psql -h 127.0.0.1 -U postgres -d cruzdelsur -c "ALTER ROLE cds_pipeline PASSWORD '<clave de credenciales.local.ps1>'"
   ```
   `14` borra los datos de demostración (la base queda sin predicciones hasta construir el modelo).
3. **Instalar la librería y generar los datos** (≈10 s, ≈120 MB):
   ```
   cd D:\Proyecto\analitica\ingesta
   pip install -r requirements.txt
   cd ..\generador
   python generar_datos.py
   ```
4. **Cargar** (≈20 s). `--solo-validar` hace un ensayo que se revierte:
   ```
   cd ..\ingesta
   . ..\..\credenciales.local.ps1
   $env:DB_HOST="127.0.0.1"; $env:DB_PORT="5432"; $env:DB_NAME="cruzdelsur"; $env:DB_PASSWORD=$CDS_CLAVE_PIPELINE
   python cargar_datos.py --solo-validar
   python cargar_datos.py
   ```
   Resultado esperado con la semilla por defecto (2026): 29 313 salidas-tramo, 941 874 boletos, 3 802 registros rechazados
   (`parcial`), 7 rutas con 24 meses (elegibles) y Huaraz con 0.

## Qué hace el proceso
1. Registra la ejecución (`ejecucion_carga`) y la confirma antes de cargar: si falla, queda constancia como `fallida`.
2. Catálogos y calendario → `dim_*` y `dim_tiempo` (feriados / vacaciones).
3. Programación y boletos: **validación** (campos obligatorios, formatos, catálogos) → **limpieza** (espacios, mayúsculas,
   formato de teléfono) → **seudonimización** → **deduplicación** → **consolidación** (boletos por salida y tramo).
4. Todo en una sola transacción; `INSERT … ON CONFLICT` hace la carga repetible (cargar dos veces no duplica).
5. Llama a `fn_actualizar_historial_rutas()` (RN-12) y cierra la ejecución con leídos / cargados / rechazados.

**RN-13:** nombres, apellidos, DNI, correo y teléfono se usan solo en memoria (validación y un seudónimo HMAC-SHA256 para detectar el
mismo pasajero dos veces en la misma salida) y se descartan. No existe ninguna columna para guardarlos. Los rechazos guardan solo
archivo, fila, campo y motivo, nunca el valor; el trigger `fn_sin_datos_personales` (parche 13) bloquea DNI, correo y teléfono como respaldo.

## Reglas de validación de los datos del pasajero (según lo que indicaste)
Nombres y apellido paterno: obligatorios · apellido materno: opcional · correo: obligatorio · teléfono: obligatorio, `+código de país`
+ 9 dígitos · DNI: **opcional**, 8 dígitos si viene. Códigos de país aceptados: 1, 34, 39, 44, 49, 51, 52, 54, 55, 56, 57, 58, 591, 593, 595, 598
(variable `CDS_CODIGOS_PAIS` para cambiarlos).

## SUPUESTOS Y LÍMITES (no son datos reales)
- **Ventas finales inventadas.** El Excel solo muestra ventas anticipadas de salidas futuras; la ocupación media (~60 %), los factores por día,
  hora, temporada y ruta, la tendencia (+10 % en 24 meses) y el ruido son supuestos del generador.
- **Capacidades estimadas** de la oferta observada: Evolution 62, Suite 51, Confort Suite 43, Confort 17 (el 17 parece bajo; verificar).
- **Viernes = lunes** (el Excel no trae viernes). Huaraz no tiene salidas en el Excel: queda con 0 meses (no elegible).
- **Fechas escolares asumidas:** inicio de clases 2024 el 11-mar, inicio 2026 el 16-mar (las tablas dan el 17-mar-2025 y el fin de clases de cada año).
  Calendario 2027 no incluido: `dim_tiempo` conserva allí la regla aproximada de `04_dimensiones.sql`.
- **Servicios de paso:** el Excel muestra más salidas de paso que locales (documentos: 17 locales / 6 de paso). Esa diferencia sigue sin resolverse.
- Cada salida se registra en el primer tramo de cada ruta que atiende; Trujillo–Lima también en el tramo 2 (Chimbote–Lima).
- DNI, teléfonos y nombres son aleatorios (pueden coincidir con personas reales por azar); los correos usan dominios `.example`.
- ~0,4 % de los boletos lleva defectos inyectados a propósito para probar el rechazo; ~3 % de suciedad corregible para probar la limpieza.
- La dedupe de boletos es por archivo mensual. La fuente real (RF-12) aún no está decidida en el SRS: hoy es CSV.
