# ============================================================================
#  instalar.ps1 — Deja el proyecto funcionando en un PC con Windows
#
#  Sistema de Prediccion de Demanda Horaria · Cruz del Sur · piloto Trujillo
#
#  Que hace, en orden:
#    1. Comprueba Java 21, Maven, Node, Python y que PostgreSQL responda.
#    2. Crea la base (scripts 01 a 16 en el orden correcto) y los roles
#       cds_app / cds_pipeline. Corre las 25 pruebas de reglas de negocio.
#    3. Instala las librerias de Python, genera los datos (semilla fija: los
#       mismos para todo el equipo), los carga y entrena el modelo.
#    4. Descarga las dependencias del backend (Maven) y del tablero (npm).
#
#  No usa psql: ejecuta los SQL con Java y el driver JDBC, porque en algunos
#  equipos Windows (Smart App Control) bloquea psql.exe.
#
#  Uso (PowerShell, desde esta carpeta):
#      .\instalar.ps1
#      .\instalar.ps1 -Recrear              # borra y vuelve a crear la base
#      .\instalar.ps1 -Base cruzdelsur_2    # otro nombre de base
#
#  Si PowerShell no deja ejecutar scripts:
#      Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
# ============================================================================
param(
    [string]$Base = 'cruzdelsur',
    [string]$PgHost = 'localhost',
    [int]$PgPort = 5432,
    [string]$PgUsuario = 'postgres',
    [string]$ClaveApp,
    [string]$ClavePipeline,
    [switch]$Recrear,
    [switch]$ForzarClaves,
    [switch]$SinDependencias
)
# 'Continue': java, mvn y npm escriben avisos en la salida de errores aunque
# terminen bien. Cada paso se valida por su codigo de salida ($LASTEXITCODE).
$ErrorActionPreference = 'Continue'
$raiz = $PSScriptRoot
$bd = Join-Path $raiz 'bd\bd_cruz_del_sur'
$herr = Join-Path $raiz 'bd\herramientas'
$ana = Join-Path $raiz 'analitica'
$prog = Join-Path $raiz 'programa\programa_cruz_del_sur'
$jarVersion = '42.7.4'
$jar = Join-Path $env:USERPROFILE ".m2\repository\org\postgresql\postgresql\$jarVersion\postgresql-$jarVersion.jar"

function Titulo($t) { Write-Host ''; Write-Host "== $t" -ForegroundColor Cyan }
function Ok($t)     { Write-Host "   OK  $t" -ForegroundColor Green }
function Falla($t)  { Write-Host "   FALLA  $t" -ForegroundColor Red; exit 1 }

# Contrasenas de cds_app / cds_pipeline: de credenciales.local.ps1 (ver credenciales.ejemplo.ps1).
$local = Join-Path $raiz 'credenciales.local.ps1'
if (Test-Path $local) { . $local }
if (-not $ClaveApp) { $ClaveApp = $CDS_CLAVE_APP }
if (-not $ClavePipeline) { $ClavePipeline = $CDS_CLAVE_PIPELINE }
if (-not $ClaveApp -or -not $ClavePipeline) {
    Falla 'Faltan las contrasenas: copie credenciales.ejemplo.ps1 como credenciales.local.ps1 y completelo.'
}

if ($ClaveApp -notmatch '^[A-Za-z0-9]+$' -or $ClavePipeline -notmatch '^[A-Za-z0-9]+$') {
    Falla 'Las contrasenas de cds_app y cds_pipeline deben tener solo letras y numeros.'
}
if ($Base -notmatch '^[a-z_][a-z0-9_]*$') {
    Falla 'El nombre de la base debe tener solo minusculas, numeros y guion bajo.'
}

# ── 1. Requisitos ──────────────────────────────────────────────────────────
Titulo '1/5  Requisitos'
foreach ($c in 'java', 'mvn', 'node', 'npm') {
    if (-not (Get-Command $c -ErrorAction SilentlyContinue)) { Falla "No se encuentra '$c'. Ver LEEME.md (Que instalar)." }
}
$javaV = "$(& java -version 2>&1 | Select-Object -First 1)"
if ($javaV -notmatch '"(2[1-9]|[3-9]\d)') { Falla "Se necesita Java 21 o superior. Encontrado: $javaV" }
Ok $javaV

# Python: el lanzador 'py' o 'python' (el alias de Microsoft Store no sirve).
$py = $null
foreach ($c in 'py', 'python') {
    if (Get-Command $c -ErrorAction SilentlyContinue) {
        try { $v = & $c --version 2>&1; if ($LASTEXITCODE -eq 0 -and "$v" -match 'Python 3\.(1[1-9]|[2-9]\d)') { $py = $c; Ok "$v ($c)"; break } } catch {}
    }
}
if (-not $py) { Falla 'Se necesita Python 3.11 o superior (https://www.python.org/downloads/, marcar "Add python.exe to PATH").' }

if (-not $env:PGPASSWORD) {
    $s = Read-Host "Contrasena del usuario '$PgUsuario' de PostgreSQL" -AsSecureString
    $env:PGPASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))
}
$clavePg = $env:PGPASSWORD

if (-not (Test-Path $jar)) {
    Write-Host '   Descargando el driver JDBC de PostgreSQL con Maven...'
    & mvn -q "dependency:get" "-Dartifact=org.postgresql:postgresql:$jarVersion" | Out-Null
    if (-not (Test-Path $jar)) { Falla "No se pudo descargar el driver JDBC ($jar)." }
}

function Sql([string]$usuario, [string]$clave, [string]$base, [string]$modo, [string]$texto, [switch]$Tolerar) {
    $env:PGPASSWORD = $clave
    $env:CDS_PGHOST = $PgHost; $env:CDS_PGPORT = "$PgPort"
    $salida = & java -cp $jar (Join-Path $herr 'EjecutarSql.java') $usuario $base $modo $texto 2>&1
    $codigo = $LASTEXITCODE
    $env:PGPASSWORD = $clavePg
    if ($codigo -ne 0 -and -not $Tolerar) { $salida | ForEach-Object { Write-Host "      $_" }; Falla "SQL ($modo $(Split-Path $texto -Leaf))" }
    return ,$salida
}

$r = Sql $PgUsuario $clavePg 'postgres' '-c' 'SELECT version()'
Ok ("PostgreSQL responde: " + (($r | Select-Object -Skip 1 -First 1) -split ',')[0])

# ── 2. Base de datos ───────────────────────────────────────────────────────
Titulo "2/5  Base de datos '$Base'"
$existe = (Sql $PgUsuario $clavePg 'postgres' '-c' "SELECT count(*) FROM pg_database WHERE datname = '$Base'") | Select-Object -Skip 1 -First 1
if ("$existe".Trim() -ne '0') {
    if (-not $Recrear) { Falla "La base '$Base' ya existe. Use -Recrear para borrarla y crearla de nuevo, o -Base otro_nombre." }
    Sql $PgUsuario $clavePg 'postgres' '-c' "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = '$Base' AND pid <> pg_backend_pid()" | Out-Null
    Sql $PgUsuario $clavePg 'postgres' '-c' "DROP DATABASE $Base" | Out-Null
    Ok "base anterior eliminada"
}
Sql $PgUsuario $clavePg 'postgres' '-c' "CREATE DATABASE $Base ENCODING 'UTF8' TEMPLATE template0" | Out-Null
Ok "base creada"

function Script($archivo) {
    Sql $PgUsuario $clavePg $Base '-f' (Join-Path $bd $archivo) | Out-Null
    Ok $archivo
}
foreach ($f in '01_esquema.sql', '02_reglas_negocio.sql', '03_parametros.sql', '04_dimensiones.sql',
               '05_vistas_reportes.sql', '09_comentarios_campos.sql', '06_datos_demo.sql') { Script $f }

# Equivale a 10_roles_conexion.sql (que usa comandos propios de psql). Si un rol
# ya existe en el servidor se conserva su contrasena, salvo con -ForzarClaves.
$roles = @"
DO `$`$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'cds_app') THEN
        EXECUTE format('CREATE ROLE cds_app LOGIN PASSWORD %L IN ROLE cds_lectura', '$ClaveApp');
    ELSIF $(if ($ForzarClaves) {'TRUE'} else {'FALSE'}) THEN
        EXECUTE format('ALTER ROLE cds_app PASSWORD %L', '$ClaveApp');
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'cds_pipeline') THEN
        EXECUTE format('CREATE ROLE cds_pipeline LOGIN PASSWORD %L IN ROLE cds_lectura', '$ClavePipeline');
    ELSIF $(if ($ForzarClaves) {'TRUE'} else {'FALSE'}) THEN
        EXECUTE format('ALTER ROLE cds_pipeline PASSWORD %L', '$ClavePipeline');
    END IF;
END
`$`$;
GRANT INSERT ON cds.decision TO cds_app;
GRANT INSERT, UPDATE ON
      cds.hecho_salida_tramo, cds.ejecucion_carga, cds.rechazo_carga,
      cds.prediccion, cds.factor_prediccion, cds.version_modelo, cds.version_dataset,
      cds.metrica_modelo, cds.alerta, cds.recomendacion, cds.monitoreo_desempeno
  TO cds_pipeline;
GRANT EXECUTE ON FUNCTION cds.fn_actualizar_historial_rutas() TO cds_pipeline;
REVOKE CONNECT ON DATABASE $Base FROM PUBLIC;
GRANT  CONNECT ON DATABASE $Base TO cds_lectura;
"@
# Se pasa en un archivo temporal: PowerShell 5.1 altera las comillas al pasar
# textos largos como argumento a un programa externo.
$tmpRoles = Join-Path $env:TEMP "cds_roles_$PID.sql"
[IO.File]::WriteAllText($tmpRoles, $roles, (New-Object Text.UTF8Encoding $false))
try { Sql $PgUsuario $clavePg $Base '-f' $tmpRoles | Out-Null } finally { Remove-Item $tmpRoles -ErrorAction SilentlyContinue }
Ok 'roles cds_app y cds_pipeline (equivalente a 10_roles_conexion.sql)'

foreach ($f in '11_seguridad.sql', '12_parche_funcion_historial.sql') { Script $f }

$verif = Sql $PgUsuario $clavePg $Base '-f' (Join-Path $bd '07_verificacion.sql') -Tolerar
$resumen = $verif | Where-Object { $_ -match '^\d+ \| \d+ \| \d+$' } | Select-Object -Last 1
if ($resumen -match '^(\d+) \| (\d+) \| 0$') { Ok "07_verificacion.sql: $($Matches[2]) de $($Matches[1]) pruebas correctas" }
else { Write-Host "   AVISO 07_verificacion.sql: alguna prueba de reglas de negocio fallo. Detalle: ver LEEME.md (Verificacion)." -ForegroundColor Yellow }

foreach ($f in '14_vaciar_datos_demo.sql', '13_parche_ingesta.sql', '15_parche_modelado.sql', '16_parche_requisitos.sql') { Script $f }

# Comprueba que las contrasenas de los roles son las que usaran el backend y la carga.
$r1 = Sql 'cds_app' $ClaveApp $Base '-c' 'SELECT 1' -Tolerar
$r2 = Sql 'cds_pipeline' $ClavePipeline $Base '-c' 'SELECT 1' -Tolerar
if (($r1 -join ' ') -match 'ERROR' -or ($r2 -join ' ') -match 'ERROR') {
    Falla "Los roles ya existian en este servidor con otra contrasena. Vuelva a ejecutar con -Recrear -ForzarClaves."
}
Ok 'cds_app y cds_pipeline se conectan'

# ── 3. Datos y modelo ──────────────────────────────────────────────────────
Titulo '3/5  Datos y modelo (Python)'
& $py -m pip install --quiet --disable-pip-version-check -r (Join-Path $ana 'ingesta\requirements.txt') -r (Join-Path $ana 'modelado\requirements.txt')
if ($LASTEXITCODE -ne 0) { Falla 'pip install' }
Ok 'librerias de Python'

$env:DB_HOST = $PgHost; $env:DB_PORT = "$PgPort"; $env:DB_NAME = $Base; $env:DB_PASSWORD = $ClavePipeline
$env:PYTHONIOENCODING = 'utf-8'

Push-Location (Join-Path $ana 'generador')
if (-not (Test-Path (Join-Path $ana 'datos_origen\ventas'))) {
    & $py generar_datos.py | Out-Null
    if ($LASTEXITCODE -ne 0) { Pop-Location; Falla 'generar_datos.py' }
}
Ok 'datos de origen (generador, semilla 2026)'
# Horarios de hoy + 7 dias que aun no estan capturados: copia de la plantilla semanal, sin venta.
& $py completar_programacion_futura.py | Out-Null
if ($LASTEXITCODE -ne 0) { Pop-Location; Falla 'completar_programacion_futura.py' }
Ok 'programacion futura completa para hoy + 7 dias'
Pop-Location

Push-Location (Join-Path $ana 'ingesta')
& $py cargar_datos.py | Select-String 'Ejecucion #|Registros leidos' | ForEach-Object { Write-Host "      $_" }
$codigo = $LASTEXITCODE; Pop-Location
if ($codigo -ne 0) { Falla 'cargar_datos.py' }
Ok 'carga de datos'

# Igual que en analitica\modelado\LEEME.md: primero una prueba hacia atras (predice
# 02-08/10 y se compara con lo real: alimenta Seguimiento y el monitoreo), luego la
# prediccion de los proximos 7 dias desde hoy.
Push-Location (Join-Path $ana 'modelado')
& $py entrenar_y_predecir.py --fecha-base 2026-10-01 --retrospectivo | Out-Null
$codigo = $LASTEXITCODE
if ($codigo -eq 0) {
    & $py entrenar_y_predecir.py --fecha-base (Get-Date -Format 'yyyy-MM-dd') | Select-String 'RN-11|Registrado' | ForEach-Object { Write-Host "      $_" }
    $codigo = $LASTEXITCODE
}
if ($codigo -eq 0) { & $py monitorear.py | Select-Object -First 1 | ForEach-Object { Write-Host "      $_" } }
Pop-Location
if ($codigo -ne 0) { Falla 'entrenar_y_predecir.py' }
Ok 'modelo entrenado, prueba retrospectiva y predicciones generadas'
$env:DB_PASSWORD = $null

# ── 4. Dependencias del programa ───────────────────────────────────────────
Titulo '4/5  Dependencias del backend y del tablero'
if ($SinDependencias) { Write-Host '   (omitido por -SinDependencias)' }
else {
    Push-Location (Join-Path $prog 'backend')
    & mvn -q -B -DskipTests compile
    $codigo = $LASTEXITCODE; Pop-Location
    if ($codigo -ne 0) { Falla 'mvn compile' }
    Ok 'backend compilado (Maven)'

    Push-Location (Join-Path $prog 'tablero')
    & npm ci --no-fund --no-audit --loglevel=error
    $codigo = $LASTEXITCODE; Pop-Location
    if ($codigo -ne 0) { Falla 'npm ci' }
    Ok 'tablero (npm)'
}

# ── 5. Listo ───────────────────────────────────────────────────────────────
Titulo '5/5  Listo'
Write-Host "   Para levantar el sistema:  .\iniciar.ps1 -Base $Base"
Write-Host '   Tablero:  http://localhost:5173   (usuarios en LEEME.md)'
Write-Host '   Swagger:  http://localhost:8080/swagger'
$env:PGPASSWORD = $null
