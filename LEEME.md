# Sistema de Predicción de Demanda Horaria — Cruz del Sur (piloto Trujillo)

Curso Administración de Proyectos de Software · UPN · 2026

Tres piezas:

| Carpeta | Qué es |
|---|---|
| `bd/` | Base de datos PostgreSQL (scripts 01 a 16) y `herramientas/EjecutarSql.java` |
| `analitica/` | Carga de datos y modelo predictivo (Python) |
| `programa/` | API (Spring Boot, Java 21) y tablero web (React) |

Documentación: **`Guia_API_Tablero_y_Pruebas.docx`** (endpoints, vistas y 25 casos de prueba) y
**`Requisitos_y_estado_Cruz_del_Sur_actualizado.xlsx`** (estado de cada requisito).

---

## 1. Qué instalar (una sola vez)

| Programa | Versión | Comprobar en PowerShell |
|---|---|---|
| Java (Temurin JDK) | 21 | `java -version` |
| Maven | 3.9 o superior | `mvn -v` |
| Node.js | 20 o superior | `node -v` |
| Python | 3.11 o superior (marcar *Add python.exe to PATH*) | `py --version` |
| PostgreSQL | 16 (recordar la contraseña de `postgres`) | servicio `postgresql-x64-16` en ejecución |

Si PowerShell no deja ejecutar scripts, una sola vez:

```powershell
Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
```

## 2. Instalar el proyecto (una sola vez, unos 5 minutos)

Descomprimir el zip y abrir PowerShell **en la carpeta descomprimida**. Si no existe
`credenciales.local.ps1`, copiar `credenciales.ejemplo.ps1` con ese nombre y escribir las contraseñas
que tendrán los usuarios de base de datos `cds_app` y `cds_pipeline` (solo letras y números). Luego:

```powershell
.\instalar.ps1
```

Pide la contraseña de `postgres` de tu PC. Crea la base `cruzdelsur`, los usuarios de conexión,
genera los datos (los mismos para todos: semilla fija), los carga, entrena el modelo y descarga
las dependencias. Al final debe decir **25 de 25 pruebas correctas**.

- Si ya tienes una base `cruzdelsur` y quieres reemplazarla: `.\instalar.ps1 -Recrear`
- Si ya existían los usuarios `cds_app` / `cds_pipeline` con otra contraseña: `.\instalar.ps1 -Recrear -ForzarClaves`

## 3. Levantar el sistema (cada vez)

```powershell
.\iniciar.ps1
```

Abre dos ventanas (backend y tablero). Esperar unos 30 segundos y entrar a:

- **Tablero:** http://localhost:5173
- **Swagger (API):** http://localhost:8080/swagger

Para detenerlo, cerrar las dos ventanas. Desde VS Code: `Ctrl+Shift+B` (tarea *Iniciar sistema*).

### Mantener las predicciones al día (hoy + 7 días)

El tablero muestra lo que haya predicho la última corrida del modelo. **El backend se pone al día
solo:** al arrancar y luego cada hora revisa si hay predicción hasta hoy + 7 y, si falta, lanza el
ciclo diario (tarda unos minutos; se ve en *Administración*). Además se puede programar en Windows,
para que corra aunque el sistema no esté abierto:

```powershell
Set-Location .\analitica
.\agendar_ciclo_diario.ps1 -Hora 05:00     # lo programa en Windows (una sola vez)
Start-ScheduledTask -TaskName 'CruzDelSur - Ciclo diario'   # o ejecutarlo ahora
```

El ciclo (`analitica\modelado\ciclo_diario.py`) hace, en orden:
1. **Completa la programación** de hoy a hoy + 7 con la plantilla semanal: copia los horarios del
   último día de la misma semana capturado de la web, **con venta 0** (no inventa ventas).
2. Carga los datos, 3. monitorea el error y 4. reentrena y predice los 7 días siguientes.

El registro de cada corrida queda en `analitica\logs`. El equipo debe estar encendido a esa hora.
Sin la tarea, se puede pulsar **Reentrenar ahora** en *Administración* (predice desde la fecha de hoy).

## 4. Usuarios de prueba

| Usuario | Contraseña | Perfil | Vistas |
|---|---|---|---|
| `coord.tru.01` | `Coord2026` | Coordinador de ruta | Resumen, Predicciones, Ventas anticipadas, Pasajeros por hora, Alertas |
| `jefe.tru` | `Jefe2026` | Jefatura de agencia | Resumen, Predicciones, Ventas anticipadas, Pasajeros por hora, Seguimiento, Capacidad y cobertura |
| `ger.ops` | `Geren2026` | Gerencia de operaciones | Las de jefatura + Umbrales, Usuarios |
| `datos.ia` | `Datos2026` | Responsable de datos e IA | Resumen, Predicciones, Ventas anticipadas, Pasajeros por hora, Capacidad y cobertura, Administración, Umbrales, Usuarios |

- **Resumen** (primera pantalla): pasajeros previstos hoy y en los próximos 7 días, demanda por día y
  por ruta, mapa de calor día × hora, alertas activas y estado del modelo.
- **Ventas anticipadas**: salidas capturadas de la web pública después del último corte, frente a la
  predicción vigente. Los boletos son los vendidos al momento de la captura, no ventas finales.
- **Pasajeros por hora**: boletos registrados y demanda predicha por franja, sumando rutas y tramos
  (volumen por tramo, no personas únicas: quien viaja Trujillo – Lima cuenta en los dos tramos).

Las contraseñas de los usuarios de **base de datos** (`cds_app`, `cds_pipeline`) están en
`credenciales.local.ps1`, no en los scripts. **Las de desarrollo deben cambiarse antes del piloto.**

## 5. Qué esperar con los datos

- Los datos de ventas son **sintéticos** (generador calibrado con las salidas reales del 9 al 15/10/2026).
- Ventas definitivas hasta el **08/10/2026**. Después de esa fecha solo hay **ventas anticipadas**
  capturadas de la web pública de Cruz del Sur (consultas del 09/10, 20/10, 26/10 y 10/11), en
  `analitica\capturas\`. Se usan para subir la predicción cuando lo ya vendido lo indica, nunca para bajarla.
- La predicción del tramo Chimbote – Lima se aprende de un historial sintético en el que ese tramo
  lleva ~88 % de lo del tramo Trujillo – Chimbote (`F_TRAMO2` en `generador\generar_datos.py`).
  **Es un supuesto, no un dato medido**: las capturas de la web solo ven el bus al salir de Trujillo.
- Con los umbrales del SRS (45 % / 125 %) puede que haya pocas alertas. Para probar alertas y decisiones,
  seguir la sección 6.6 de la guía (bajar umbrales en *Umbrales* → *Reentrenar ahora* → decidir en *Alertas*).

## 6. Si algo falla

| Síntoma | Qué hacer |
|---|---|
| `No se encuentra 'mvn'` u otro programa | Instalarlo (sección 1) y abrir una PowerShell nueva |
| `La base 'cruzdelsur' ya existe` | `.\instalar.ps1 -Recrear` (borra la base anterior) |
| Login siempre "incorrecto" | Ver en la ventana del backend si conecta a la base; reinstalar con `-Recrear -ForzarClaves` |
| `Port 8080 was already in use` | Ya hay un backend abierto: cerrar esa ventana |
| `psql.exe` bloqueado por Windows | No hace falta: el instalador usa Java. Para correr un SQL suelto: `bd\herramientas\EjecutarSql.java` (instrucciones en el archivo) |

## Verificación de reglas de negocio

```powershell
cd bd\herramientas
$env:PGPASSWORD = '<clave de postgres>'
java -cp "$env:USERPROFILE\.m2\repository\org\postgresql\postgresql\42.7.4\postgresql-42.7.4.jar" EjecutarSql.java postgres cruzdelsur -f ..\bd_cruz_del_sur\07_verificacion.sql
```

Debe terminar en `25 | 25 | 0`. Si la base no tiene recomendaciones, las pruebas 6, 9, 10 y 14 fallan
porque no tienen sobre qué probar (no es un error de las reglas).

## Pruebas automatizadas

```powershell
Set-Location .\programa\programa_cruz_del_sur\backend
mvn test                                   # JUnit: login, sesión y permisos por perfil (7 pruebas)

Set-Location ..\..\..\analitica\modelado
py -m pip install -r requirements-test.txt
py -m pytest -q                            # ajuste por ventas anticipadas, alertas, métricas y
                                           # completado de la programación (13 pruebas)
```

## Agregar una captura nueva de la web

Las capturas se guardan como `analitica\capturas\captura_AAAA-MM-DD.json`. Después:

```powershell
Set-Location .\analitica\capturas
py convertir_captura.py captura_AAAA-MM-DD.json salidas_AAAA-MM-DD.csv
py a_programacion_futura.py salidas_AAAA-MM-DD.csv ..\datos_origen\programacion_futura.csv
py consolidar_capturas.py --excel <ruta del Excel del 9-15/10>   # actualiza la curva de anticipación
```

y correr el ciclo diario. Lo que más mejora la curva es **volver a capturar las mismas salidas**
unos días después: así se ve cómo avanza su venta.
