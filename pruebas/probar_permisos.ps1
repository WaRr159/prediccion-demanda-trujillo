$base = 'http://localhost:8080'
$rutas = [ordered]@{ Resumen='/api/resumen'; Alertas='/api/alertas'; Seguimiento='/api/seguimiento/adopcion'; Cobertura='/api/cobertura/rutas'; Administracion='/api/admin/reentrenamiento'; Usuarios='/api/usuarios' }
$usuarios = [ordered]@{ 'coord.tru.01'='Coord2026'; 'jefe.tru'='Jefe2026'; 'ger.ops'='Geren2026'; 'datos.ia'='Datos2026' }
function Get-Codigo($url, $sesion) {
  try { $r = Invoke-WebRequest $url -WebSession $sesion -UseBasicParsing; [int]$r.StatusCode }
  catch { [int]$_.Exception.Response.StatusCode }
}
Write-Host "Prueba de permisos por perfil contra $base  ($(Get-Date -Format 'dd/MM/yyyy HH:mm'))" -ForegroundColor Cyan
Write-Host "200 = permitido   403 = prohibido   401 = sin sesion`n"
$filas = foreach ($u in $usuarios.Keys) {
  $s = New-Object Microsoft.PowerShell.Commands.WebRequestSession
  $cuerpo = @{ usuario = $u; contrasena = $usuarios[$u] } | ConvertTo-Json
  $login = Invoke-RestMethod "$base/api/auth/login" -Method Post -Body $cuerpo -ContentType 'application/json' -WebSession $s
  $o = [ordered]@{ Usuario = $u; Perfil = $login.perfil }
  foreach ($k in $rutas.Keys) { $o[$k] = Get-Codigo "$base$($rutas[$k])" $s }
  [pscustomobject]$o
}
$filas | Format-Table -AutoSize | Out-String -Width 160 | Write-Host
$sin = New-Object Microsoft.PowerShell.Commands.WebRequestSession
Write-Host "Sin sesion -> /api/resumen : $(Get-Codigo "$base/api/resumen" $sin)"
try { Invoke-RestMethod "$base/api/auth/login" -Method Post -Body '{"usuario":"datos.ia","contrasena":"incorrecta"}' -ContentType 'application/json' | Out-Null }
catch { Write-Host "Login con contrasena incorrecta -> $([int]$_.Exception.Response.StatusCode)" }
