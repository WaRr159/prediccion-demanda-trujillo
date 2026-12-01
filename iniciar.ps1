# ============================================================================
#  iniciar.ps1 — Levanta el backend y el tablero en dos ventanas nuevas
#
#  Uso (PowerShell, desde esta carpeta):
#      .\iniciar.ps1
#      .\iniciar.ps1 -Base cruzdelsur_2
#
#  Cerrar cada ventana (o Ctrl+C dentro de ella) detiene ese servicio.
# ============================================================================
param(
    [string]$Base = 'cruzdelsur',
    [string]$ClaveApp,
    [string]$ClavePipeline
)
$raiz = $PSScriptRoot

# Las contrasenas salen de credenciales.local.ps1 (ver credenciales.ejemplo.ps1).
$local = Join-Path $raiz 'credenciales.local.ps1'
if (Test-Path $local) { . $local }
if (-not $ClaveApp) { $ClaveApp = $CDS_CLAVE_APP }
if (-not $ClavePipeline) { $ClavePipeline = $CDS_CLAVE_PIPELINE }
if (-not $ClaveApp -or -not $ClavePipeline) {
    Write-Host 'Faltan las contrasenas: copie credenciales.ejemplo.ps1 como credenciales.local.ps1 y completelo.' -ForegroundColor Yellow
    exit 1
}
$backend = Join-Path $raiz 'programa\programa_cruz_del_sur\backend'
$tablero = Join-Path $raiz 'programa\programa_cruz_del_sur\tablero'
$modelado = Join-Path $raiz 'analitica\modelado'

foreach ($p in 8080, 5173) {
    if (Get-NetTCPConnection -LocalPort $p -State Listen -ErrorAction SilentlyContinue) {
        Write-Host "El puerto $p ya esta en uso: probablemente el sistema ya esta corriendo. Cierre esa ventana primero." -ForegroundColor Yellow
        exit 1
    }
}

$cmdBackend = "`$host.UI.RawUI.WindowTitle = 'Backend - Cruz del Sur'; " +
              "`$env:DB_NAME = '$Base'; `$env:DB_PASSWORD = '$ClaveApp'; " +
              "`$env:CDS_ANALITICA_MODELADO = '$modelado'; `$env:CDS_PIPELINE_PASSWORD = '$ClavePipeline'; " +
              "Set-Location '$backend'; mvn spring-boot:run"
$cmdTablero = "`$host.UI.RawUI.WindowTitle = 'Tablero - Cruz del Sur'; Set-Location '$tablero'; npm run dev"

Start-Process powershell -ArgumentList '-NoExit', '-Command', $cmdBackend
Start-Process powershell -ArgumentList '-NoExit', '-Command', $cmdTablero

Write-Host 'Iniciando... el backend tarda unos 30 segundos.'
Write-Host '  Tablero: http://localhost:5173'
Write-Host '  Swagger: http://localhost:8080/swagger'
