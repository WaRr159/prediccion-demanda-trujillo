# Programa — Sistema de Predicción de Demanda Horaria

Software del piloto de Trujillo. Cubre **las seis interfaces de usuario que
declara la sección 9.1 del SRS**, funcionando contra la base de datos:

| Interfaz | Perfil |
|---|---|
| I-1 Pantalla de predicciones | Coordinador de ruta |
| I-2 Panel de explicación | Coordinador de ruta |
| I-3 Bandeja de alertas | Coordinador de ruta |
| I-4 Formulario de decisión | Coordinador de ruta |
| I-5 Panel de seguimiento | Jefatura de agencia y gerencia |
| I-6 Panel de administración | Responsable de datos e IA |

Cada perfil ve solo sus pantallas. El menú las oculta por comodidad; quien
restringe de verdad es el servidor, y detrás de él los disparadores de la base.

---

## Antes de nada: qué está probado y qué no

| Parte | Estado |
|---|---|
| `tablero/` (React) | **Probado.** Compila y se verificó en un navegador real contra la base: las seis pantallas, inicio de sesión correcto e incorrecto, navegación por perfil, filtros, gráfico, registro de decisión y rechazo por regla de negocio. |
| `11_seguridad.sql` | **Probado** contra PostgreSQL 16. Es idempotente y los 25 tests de la base siguen pasando. |
| `backend/` (Spring Boot) | **NO compilado.** El entorno donde se escribió no tenía acceso al repositorio de Maven. El código está completo, pero puede traer errores de compilación. |

Lo primero que conviene hacer es compilar el backend y reportar cualquier error.

---

## Qué necesitas instalar

| | Versión | Para qué |
|---|---|---|
| **JDK 21** | 21 o superior | Compilar y ejecutar el backend |
| **Maven** | 3.9 o superior | Descargar dependencias del backend |
| **Node.js** | 20 o superior | Compilar y servir el tablero |
| **PostgreSQL** | 16 | Ya lo tienes montado |

Verifica en PowerShell que los tres responden:

```powershell
java -version
mvn -v
node -v
```

---

## Paso 1 — Credenciales en la base

Desde la carpeta `bd_cruz_del_sur`:

```powershell
$env:Path += ";C:\Program Files\PostgreSQL\16\bin"
$env:PGPASSWORD = "<contraseña de postgres>"
psql -U postgres -d cruzdelsur -v ON_ERROR_STOP=1 -f 11_seguridad.sql
```

Debe decir `Credenciales cargadas: 5 de 5 usuarios.`

Usuarios de desarrollo que quedan creados:

| Usuario | Contraseña | Perfil |
|---|---|---|
| `coord.tru.01` | `Coord2026` | coordinador de ruta |
| `coord.tru.02` | `Coord2026` | coordinador de ruta |
| `jefe.tru` | `Jefe2026` | jefatura de agencia |
| `datos.ia` | `Datos2026` | responsable de datos e IA |
| `ger.ops` | `Geren2026` | gerencia de operaciones |

**Son de desarrollo.** Antes del piloto hay que cambiarlas; al final de
`11_seguridad.sql` está explicado cómo.

---

## Paso 2 — Backend

```powershell
cd backend
$env:DB_PASSWORD = "<contraseña de cds_app>"
mvn spring-boot:run
```

La primera vez tarda unos minutos descargando dependencias. Cuando esté listo:

```powershell
curl http://localhost:8080/api/salud
```

Debe responder `{"estado":"activo"}`.

Deja esa ventana abierta y abre otra para el paso siguiente.

---

## Paso 3 — Tablero

```powershell
cd tablero
npm install
npm run dev
```

Abre `http://localhost:5173` e inicia sesión con `coord.tru.01` / `Coord2026`.

Verás el gráfico de demanda por franja con su intervalo de confianza, la tabla
de detalle y, al hacer clic en una fila, los factores que explican esa
predicción.

> Los datos que se muestran son los sintéticos de `06_datos_demo.sql`. Las
> predicciones cargadas van del 14 al 27 de septiembre de 2026; el tablero abre
> directamente en la última fecha con datos.

---

## Cómo está organizado

```
backend/                          API (componente C8) y seguridad (C12)
  seguridad/
    Perfil.java                   Los 4 perfiles del SRS → roles de Spring
    UsuarioServicio.java          Lee seg.v_autenticacion
    ConfiguracionSeguridad.java   Qué puede hacer cada perfil (RNF-03)
    AutenticacionControlador.java Inicio y cierre de sesión
    GeneradorDeHash.java          Utilidad para cambiar una contraseña
  prediccion/                     Predicciones y factores (R-01, R-02)
  operacion/                      Alertas, decisiones y seguimiento (R-03 a R-05)
  administracion/                 Cargas, modelos y monitoreo (R-06 a R-08)
  ManejadorDeErrores.java         Traduce los errores del motor a HTTP

tablero/                          Dashboard web (componente C9)
  src/api.js                      Único punto de contacto con la API
  src/Acceso.jsx                  Pantalla de inicio de sesión
  src/Resumen.jsx                 Dashboard de inicio: hoy + 7 días (API /api/resumen, paquete resumen)
  src/Predicciones.jsx            I-1 e I-2 (reportes R-01 y R-02)
  src/VentasAnticipadas.jsx       Ventas futuras capturadas frente a la predicción vigente
  src/PasajerosPorHora.jsx        Volumen horario agregado de todas las rutas y tramos
  src/GraficoDemanda.jsx          El gráfico de demanda con su intervalo
  src/Alertas.jsx                 I-3 e I-4 (reporte R-03 y RF-25)
  src/Seguimiento.jsx             I-5 (reportes R-04 y R-05)
  src/Administracion.jsx          I-6 (reportes R-06, R-07 y R-08)
  src/estilos.css                 Colores y tipografía en un solo lugar
```

---

## Tres decisiones que conviene no deshacer

**1. Las reglas de negocio no se reimplementan en Java.**
Viven en el motor de base de datos como restricciones y disparadores. Cuando
una operación las viola, el motor devuelve un mensaje que ya explica cuál regla
fue, por ejemplo `RN-12: la ruta TRU-CHY no es elegible`. `ManejadorDeErrores`
lo convierte en un 422 y el tablero lo muestra tal cual. Si la regla se copia
en Java, acaban existiendo dos versiones que se desincronizan.

**2. Las consultas van contra vistas, no contra tablas.**
`r01` a `r10` son el contrato de cada reporte que declara el documento de
diseño. Si cambia cómo se calcula algo, cambia la vista y el Java no se toca.

**3. Las credenciales están en el esquema `seg`, no en `cds`.**
`cds` tiene exactamente 20 tablas, 24 claves foráneas y 136 campos, que es lo
que declara el documento y lo que comprueban las pruebas 22, 23 y 25. Añadir
una columna de contraseña a `dim_usuario` rompería las tres.

---

## Qué sigue

| Rebanada | Qué agrega | Componentes |
|---|---|---|
| 3 | Carga de datos desde archivos | C1, C13 |
| 4 | Modelo baseline y predicciones reales (proceso Python aparte, por lotes) | C3, C4 |
| 5 | Generación automática de alertas y recomendaciones | C7 |
| 6 | Módulo de exportación a hoja de cálculo (SRS 9.2) | — |

El modelo va en un proceso Python separado porque el Diseño Arquitectónico
define el subsistema analítico como desacoplado y por lotes, y porque RNF-04
exige reentrenar sin afectar a los demás componentes.

---

## Pendientes conocidos

- **El backend no está compilado.** Es lo primero a verificar.
- **Falta marcar los servicios de paso** en la tabla de R-01, como pide el
  layout del documento (RN-05). La vista `r01` no expone ese dato y no se
  inventó una forma de derivarlo: hay que decidir de dónde sale.
- **No hay pruebas automatizadas** del backend. Al compilarlo conviene agregar
  al menos una por endpoint.
- **El tablero no tiene vista de tabla alternativa ni modo de alto contraste**
  más allá del modo oscuro automático. Si el piloto lo requiere, se agrega.
