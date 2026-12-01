# ============================================================================
#  agendar_ciclo_diario.ps1 — Programa la carga y prediccion diaria (RF-12, RF-18)
#
#  Registra en el Programador de tareas de Windows la tarea
#  "CruzDelSur - Ciclo diario", que ejecuta ejecutar_ciclo_diario.ps1 todos los
#  dias a la hora indicada, con la cuenta del usuario actual (sin privilegios de
#  administrador).
#
#  Uso (PowerShell, desde esta carpeta):
#      .\agendar_ciclo_diario.ps1 -Hora 05:00
#  Pide la contrasena de cds_pipeline y la guarda como variable de entorno del
#  usuario (CDS_PIPELINE_PASSWORD); no queda escrita en ningun archivo.
#
#  Para quitarla:
#      Unregister-ScheduledTask -TaskName 'CruzDelSur - Ciclo diario' -Confirm:$false
#
#  Nota: el equipo debe estar encendido a esa hora. El Plan de Desarrollo preve
#  esta tarea en la instancia del piloto (T-15); en un PC de desarrollo sirve
#  para probar el ciclo.
# ============================================================================
param(
    [string]$Hora = '05:00'
)
$ErrorActionPreference = 'Stop'
$nombre = 'CruzDelSur - Ciclo diario'
$script = Join-Path $PSScriptRoot 'ejecutar_ciclo_diario.ps1'

if (-not [Environment]::GetEnvironmentVariable('CDS_PIPELINE_PASSWORD', 'User')) {
    $segura = Read-Host 'Contrasena de cds_pipeline' -AsSecureString
    $plano = [Runtime.InteropServices.Marshal]::PtrToStringAuto(
        [Runtime.InteropServices.Marshal]::SecureStringToBSTR($segura))
    [Environment]::SetEnvironmentVariable('CDS_PIPELINE_PASSWORD', $plano, 'User')
}

$accion = New-ScheduledTaskAction -Execute 'powershell.exe' `
    -Argument "-NoProfile -ExecutionPolicy Bypass -File `"$script`""
$disparador = New-ScheduledTaskTrigger -Daily -At $Hora
$opciones = New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Hours 2)

Register-ScheduledTask -TaskName $nombre -Action $accion -Trigger $disparador -Settings $opciones `
    -Description 'Sistema de Prediccion de Demanda (Cruz del Sur): carga, monitoreo y prediccion a 7 dias (RF-12, RF-18).' `
    -Force | Out-Null

Write-Host "Tarea '$nombre' programada todos los dias a las $Hora."
Write-Host "Registro de cada ejecucion: $(Join-Path $PSScriptRoot 'logs')"
Write-Host "Para ejecutarla ahora: Start-ScheduledTask -TaskName '$nombre'"
Write-Host "Para verificarla: Get-ScheduledTaskInfo -TaskName '$nombre'"
