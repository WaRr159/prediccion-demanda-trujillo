# Base de datos analítica — Sistema de Predicción de Demanda Horaria

**Transportes Cruz del Sur S.A.C. · Agencia y terminal de Trujillo**
Entregable **E-02** (Acta de Alcance) · Paquete EDT **3.3** · Curso de Administración de Proyectos de Software

---

## Qué es esto

La implementación en PostgreSQL del modelo definido en el documento *Diseño de Base de Datos y Reportes*: **20 tablas, 24 claves foráneas, 136 campos**, con las reglas de negocio aplicadas por el motor y los 10 reportes como vistas.

La verificación automática comprueba que esos tres números coinciden con el documento. Si alguien agrega una tabla o una columna sin actualizar la documentación, el script falla.

---

## Requisitos

- PostgreSQL 12 o superior (probado en **16.13**)
- Nada más: no usa extensiones ni software adicional

**Por qué PostgreSQL.** Ningún documento del proyecto nombra un motor. El SRS (9.3) y el Diseño Arquitectónico (10) solo fijan condiciones: relacional, gestionado, sin licencias comerciales, escalable sin cambio de motor. PostgreSQL cumple las cuatro. **Si el equipo decide otro motor, hay que revisar** los tipos `GENERATED ALWAYS AS IDENTITY`, los índices parciales (`WHERE` en el índice) y la sintaxis de los disparadores en PL/pgSQL.

---

## Cómo ejecutarlo

```bash
cd bd_cruz_del_sur
bash ejecutar_todo.sh
```

Con otra conexión:

```bash
PGHOST=localhost PGPORT=5432 PGUSER=postgres bash ejecutar_todo.sh
```

El script elimina y recrea la base en cada ejecución, y termina corriendo la verificación de reglas de negocio.

---

## Archivos

| Archivo | Qué hace | ¿En producción? |
|---|---|---|
| `01_esquema.sql` | 20 tablas, PK, FK, CHECK, 7 índices | Sí |
| `02_reglas_negocio.sql` | 8 disparadores que aplican las reglas IN-1 a IN-8 | Sí |
| `03_parametros.sql` | Los 5 umbrales de las reglas RN | Sí |
| `04_dimensiones.sql` | Agencias, calendario, franjas, rutas, tramos, servicios, usuarios | Sí |
| `05_vistas_reportes.sql` | Los 10 reportes R-01 a R-10 como vistas | Sí |
| `09_comentarios_campos.sql` | Documenta los 136 campos (RNF-13) | Sí |
| `10_roles_conexion.sql` | Usuarios `cds_app` y `cds_pipeline` con permisos mínimos | Sí |
| `06_datos_demo.sql` | **Datos sintéticos** para probar sin el histórico real | **No** |
| `07_verificacion.sql` | 25 pruebas de las reglas de negocio | Solo pruebas |
| `08_diccionario.sql` | Exporta el diccionario desde el catálogo | Cuando se necesite |
| `diccionario_datos.txt` | Salida del anterior, ya generada | — |

**Para instalar en el entorno del piloto, omitir `06_datos_demo.sql`.** Todo lo que carga es sintético.

---

## Conexión del backend (usuarios y permisos)

`02_reglas_negocio.sql` crea `cds_lectura` (solo lectura, sin inicio de sesión). `10_roles_conexion.sql` crea dos usuarios con inicio de sesión, uno por componente. Es una **propuesta del equipo de datos** que apoya RNF-03 con mínimo privilegio; no proviene de un requisito explícito del SRS. Ajustar al reparto de componentes del Diseño Arquitectónico.

| Usuario | Componente | Permisos |
|---|---|---|
| `cds_app` | API / backend del tablero | Lee todo; inserta en `decision` |
| `cds_pipeline` | Carga de datos y modelo | Lee todo; inserta y actualiza hechos, cargas, predicciones, versiones, alertas, recomendaciones y monitoreo |
| `cds_lectura` | Reportes | Solo lectura |

Nadie puede borrar. Las contraseñas **no están en los archivos**; se pasan al ejecutar (solo letras y números):

```powershell
psql -U postgres -d cruzdelsur -v ON_ERROR_STOP=1 -v clave_app=MiClaveApp -v clave_pipeline=MiClavePipe -v base=cruzdelsur -f 10_roles_conexion.sql
```

Con `ejecutar_todo.sh`, el paso 10 corre solo si se definen `CDS_CLAVE_APP` y `CDS_CLAVE_PIPELINE`.

Datos de conexión: host `localhost`, puerto `5432`, base `cruzdelsur`, esquema `cds`. JDBC: `jdbc:postgresql://localhost:5432/cruzdelsur?currentSchema=cds` (verificar el parámetro `currentSchema` en la documentación del driver).

**Los roles son del servidor, no de la base.** Un `DROP DATABASE` no los elimina y un `pg_dump` de la base no los incluye (verificar en la documentación de PostgreSQL). Por eso `02` y `10` son idempotentes: si el rol ya existe, se conserva.

---

## Las reglas de negocio están en el motor, no en el código

Una regla que vive solo en la aplicación se incumple en cuanto otro proceso escribe en la tabla. Por eso las 15 reglas del SRS se implementaron donde la base las pueda garantizar:

| Regla | Cómo se aplica |
|---|---|
| **RN-03** Grano por tramo | `dim_tramo` separada de `dim_ruta`; la clave del hecho combina ambas |
| **RN-04** Ventana 06:30–22:30 | Disparador que rechaza predicciones fuera de la ventana |
| **RN-05** Servicios de paso | Disparador que deriva `es_servicio_paso` y bloquea la decisión |
| **RN-06/07** Umbrales | Tabla `parametro_regla` con vigencia temporal |
| **RN-08** Demanda censurada | Disparador que marca el hecho durante la ingesta |
| **RN-09** Unicidad de salida | `UNIQUE (fecha, hora, servicio, tramo)` |
| **RN-10** Horizonte 7 días | `CHECK (dias_horizonte BETWEEN 1 AND 7)` |
| **RN-11** Superar baseline | `CHECK` que impide pasar a producción sin superarlo |
| **RN-12** Rutas elegibles | Disparador que deriva `elegible_modelo` del umbral vigente |
| **RN-13** Sin datos personales | Disparador que detecta DNI y correos |
| **RN-15** Decisión obligatoria | `UNIQUE` sobre la recomendación + validación de perfil |

**RN-01 y RN-14** no se implementan: son restricciones de alcance (la decisión es humana, no hay gestión tarifaria) y se cumplen por ausencia — no existe tabla de tarifas ni mecanismo de ejecución automática.

**RN-02** (solo lectura sobre el sistema de venta) no es implementable aquí: se aplica con credenciales sin permiso de escritura en el motor de **origen**, que es una base externa. Lo que sí se crea es el rol `cds_lectura` para las consultas del tablero.

---

## Verificación

```bash
psql -d cruzdelsur -f 07_verificacion.sql
```

Las 25 pruebas no comprueban que la base "se creó": comprueban que **rechaza lo que debe rechazar**. Cada una intenta una operación prohibida y espera el error.

```
 n  | regla  | prueba                                         | veredicto
----+--------+------------------------------------------------+-----------
  1 | RN-10  | Prediccion con horizonte de 8 dias             | OK
  4 | RN-11  | Modelo a produccion sin superar baseline       | OK
  6 | RN-05  | Decision sobre servicio de paso                | OK
  7 | RN-13  | Registro con documento de identidad            | OK
 ...
 25 | DOC    | Campos segun el diccionario de datos           | OK
         25 pruebas · 25 correctas · 0 fallidas
```

---

## Procedencia de los datos

| Dato | Estado | Fuente |
|---|---|---|
| Ventana 06:30–22:30 | **Verificado** | Horario publicado del terminal de Trujillo |
| Terminal Av. Amazonas 437 | **Verificado** | Sitio oficial, consultado 03/10/2026 |
| Ruta Trujillo–Lima (existe y opera) | **Verificado** | Las 18 capturas del equipo (9 salidas físicas) |
| Ruta Trujillo–Chimbote (existe y opera) | **Verificado** | Capturas de ocupación del equipo |
| Historial de 24 meses en Lima y Chimbote | **Provisional** | Supuesto del SRS; las capturas no lo prueban. Se reemplaza con `fn_actualizar_historial_rutas()` |
| Umbrales 45 / 125 / 95 / 7 / 24 | **Verificado** | Literales de la sección 8 del SRS |
| Feriados de fecha fija | **Verificado** | 10 feriados nacionales de larga vigencia |
| Jueves y Viernes Santo | **Verificado** | Algoritmo de Butcher (determinista) |
| Otras 4 rutas | **Por confirmar** | Sin dato de historial: se cargan con 0 (significa «desconocido») y el disparador las excluye |
| Capacidades de servicio | **Provisional** | Configuraciones habituales; el catálogo real llega en S1 |
| Vacaciones escolares | **Provisional** | Aproximación; las fija el MINEDU cada año |
| Feriados recientes | **Desactivados** | 7 jun, 23 jul, 6 ago, 9 dic — verificar antes de entrenar |
| Umbral de deriva 1.25 | **Sin respaldo** | No figura en ningún documento; calibrar en el piloto |
| Todos los hechos y predicciones | **Sintéticos** | `06_datos_demo.sql` |

Las rutas por confirmar entran con `meses_historial = 0`, que significa «dato desconocido», no «historial corto». El disparador de RN-12 las marca como no elegibles, que es el comportamiento seguro.

**Cómo se alimenta el historial real.** El proceso de carga debe llamar, al cerrar cada ejecución, a:

```sql
SELECT * FROM cds.fn_actualizar_historial_rutas();
```

La función mide los meses entre la primera y la última salida cargada de cada ruta (incluyendo el último día) y el disparador recalcula la elegibilidad. Las rutas sin salidas cargadas conservan su valor. No detecta huecos intermedios en el histórico. La puede ejecutar `cds_pipeline`, que no tiene permiso para modificar `dim_ruta` directamente.

---

## Lo que falta para que sea la base real

1. **Confirmar la modalidad de integración** con el sistema de venta de boletos (interfaz de consulta o exportación de archivos). Es la principal incertidumbre técnica del diseño y se resuelve en la semana 1.
2. **Cargar el catálogo real** de rutas, tramos y servicios, con sus meses de historial.
3. **Cargar el histórico real** de ventas y reemplazar `06_datos_demo.sql`.
4. **Verificar los dos supuestos críticos**: que el histórico conserve la hora de salida programada (sin ella el grano por franja es inviable) y que permita distinguir la agencia de origen (sin ella los servicios de paso no se identifican). Ambos figuran en la sección 10 del Diseño Arquitectónico y su incumplimiento obligaría a replantear el modelo completo.
5. **Confirmar el calendario de feriados y vacaciones escolares** en la fuente oficial.
6. **Calibrar el umbral de deriva** con datos reales.

---

## Consultas útiles

```sql
-- Qué rutas cubre el modelo y por qué
SELECT * FROM cds.r10_cobertura_rutas;

-- Comparar lo predicho con lo real
SELECT * FROM cds.r04_predicho_vs_real ORDER BY fecha DESC LIMIT 20;

-- Indicador de adopción frente a la meta del 70 %
SELECT * FROM cds.r05_adopcion_semanal;

-- Dónde la venta toca el techo de capacidad (demanda censurada)
SELECT * FROM cds.r09_censura_por_ruta ORDER BY censura_pct DESC;

-- Reproducibilidad: de una predicción a su modelo y su conjunto de datos
SELECT p.id_prediccion, vm.etiqueta_version AS modelo, vm.nombre_algoritmo,
       vd.etiqueta_version AS dataset, vd.hash_contenido
FROM cds.prediccion p
JOIN cds.version_modelo  vm ON vm.id_version_modelo  = p.id_version_modelo
JOIN cds.version_dataset vd ON vd.id_version_dataset = vm.id_version_dataset
LIMIT 5;

-- Recalibrar un umbral sin tocar código (RN-06, de 45 % a 40 %)
UPDATE cds.parametro_regla SET vigente_hasta = CURRENT_TIMESTAMP
 WHERE cod_regla = 'RN-06' AND vigente_hasta IS NULL;
INSERT INTO cds.parametro_regla (cod_regla, nombre_parametro, valor_parametro)
VALUES ('RN-06', 'umbral_baja_demanda_pct', 40.0);
```
