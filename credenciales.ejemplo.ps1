# ============================================================================
#  credenciales.ejemplo.ps1 — Plantilla de las contrasenas de la base de datos
#
#  Copie este archivo como credenciales.local.ps1 (en esta misma carpeta) y
#  escriba las contrasenas de los roles cds_app y cds_pipeline de SU equipo.
#  Solo letras y numeros.
#
#  instalar.ps1, iniciar.ps1 y las tareas de VS Code leen credenciales.local.ps1.
#  Ese archivo NO se sube a un repositorio ni se publica: es lo unico que hay
#  que cambiar al pasar del equipo de desarrollo a la instancia del piloto.
#  La contrasena de postgres nunca se guarda en un archivo: instalar.ps1 la pide.
# ============================================================================
$CDS_CLAVE_APP      = 'CambiarEstaClave1'   # rol cds_app (backend)
$CDS_CLAVE_PIPELINE = 'CambiarEstaClave2'   # rol cds_pipeline (carga y modelo)
