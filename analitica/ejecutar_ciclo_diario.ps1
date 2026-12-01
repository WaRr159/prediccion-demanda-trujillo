# ============================================================================
#  ejecutar_ciclo_diario.ps1 — Lo que ejecuta el Programador de tareas (RF-12, RF-18)
#
#  Carga de datos -> monitoreo -> reentrenamiento y prediccion a 7 dias
#  (modelado\ciclo_diario.py). Deja un registro por dia en analitica\logs.
#
#  La contrasena de cds_pipeline NO se escribe aqui: se lee de la variable de
#  entorno de usuario CDS_PIPELINE_PASSWORD (la crea agendar_ciclo_diario.ps1).
# ============================================================================
$ErrorActionPreference = 'Stop'
$raiz = $PSScriptRoot
$logs = Join-Path $raiz 'logs'
New-Item -ItemType Directory -Force $logs | Out-Null
$log = Join-Path $logs ("ciclo_{0:yyyyMMdd_HHmm}.log" -f (Get-Date))

$clave = [Environment]::GetEnvironmentVariable('CDS_PIPELINE_PASSWORD', 'User')
if (-not $clave) {
    "Falta la variable de usuario CDS_PIPELINE_PASSWORD. Ejecute agendar_ciclo_diario.ps1." | Out-File $log -Encoding utf8
    exit 1
}
$env:DB_HOST = '127.0.0.1'
$env:DB_PORT = '5432'
$env:DB_NAME = 'cruzdelsur'
$env:DB_PASSWORD = $clave
$env:PYTHONIOENCODING = 'utf-8'

Set-Location (Join-Path $raiz 'modelado')
# La redireccion la hace cmd y no PowerShell: en PowerShell 5.1 cada linea que
# un programa escribe en stderr se vuelve un error y, con 'Stop', cortaba el
# ciclo despues del primer paso (el registro quedaba solo con ">> cargar_datos.py").
cmd /c "py ciclo_diario.py > `"$log`" 2>&1"
exit $LASTEXITCODE
