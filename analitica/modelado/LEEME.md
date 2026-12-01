# Modelado, predicción, alertas y monitoreo (RF-06 a RF-11, 13-19, 23-24, 27, 29-30)

Se ejecuta **después** de cargar los datos (`ingesta/cargar_datos.py`) y de aplicar `15_parche_modelado.sql`.

## Pasos (PowerShell)
```
cd D:\Proyecto\analitica\modelado
pip install -r requirements.txt
. ..\..\credenciales.local.ps1
$env:DB_HOST="127.0.0.1"; $env:DB_PORT="5432"; $env:DB_NAME="cruzdelsur"; $env:DB_PASSWORD=$CDS_CLAVE_PIPELINE
python entrenar_y_predecir.py --fecha-base 2026-10-01 --retrospectivo   # prueba hacia atras: predice 02-08 oct y se compara con lo real
python ciclo_diario.py                                                   # lo de todos los dias: programacion + carga + monitoreo + prediccion de hoy+1 a hoy+7
python entrenar_y_predecir.py --fecha-base AAAA-MM-DD                    # solo el modelo: predice los 7 dias siguientes a esa fecha
python monitorear.py                                                     # error observado vs error de validacion (RF-29/30)
python exportar_resultados.py --salida resultados.xlsx                   # RF-27
```
`--ensayo` entrena y muestra resultados sin registrar nada. `ciclo_diario.py` primero completa la programación de hoy a hoy + 7 con la plantilla semanal y **sin venta** (`generador/completar_programacion_futura.py`): sin salidas cargadas no hay nada que predecir. Para programarlo en Windows (RF-18): `..\agendar_ciclo_diario.ps1 -Hora 05:00`.

Pruebas unitarias: `py -m pip install -r requirements-test.txt` y `py -m pytest -q` (13 pruebas: ventas anticipadas, alertas, métricas y completado de la programación).

## Qué hace
- **Partición temporal** (sin mezclar el futuro): entrenamiento / 90 días de validación / 90 días de prueba. Se excluyen las salidas con demanda censurada (RN-08).
- **Baseline** (promedio histórico por franja, tramo y día de la semana) y 3 candidatos: Ridge con calendario, Bosque aleatorio, Árbol potenciado (Poisson). Se elige el mejor en validación y se mide en prueba.
- **RN-11:** el candidato pasa a producción solo si la reducción del error absoluto frente al baseline es positiva con IC bootstrap del 95 % (por bloques de días). Si no, se queda el baseline.
- **Intervalo del 90 %** (conformal dividido, ancho proporcional a la demanda) y **factores** (ablación por grupo: calendario, feriados, vacaciones, tendencia…).
- **Alertas** (RN-06/07) con los umbrales de `parametro_regla` (45 % baja, 125 % alta). Con los datos generados no aparecen alertas con esos umbrales; para ver el flujo hay que cambiar los umbrales con una nueva versión del parámetro (RF-22, solo por SQL).
- Reentrenar no duplica filas: `v_prediccion_vigente` toma la predicción más reciente por celda; las alertas de predicciones reemplazadas pasan a `vencida`.

## SUPUESTOS Y LÍMITES (míos, no del SRS)
- Nivel del IC (90 %), partición 90/90 días y el criterio bootstrap de RN-11 son decisiones mías; el SRS no los fija. Verificar con el equipo.
- Los datos de ventas son ficticios: la mejora (~12 % de WAPE) refleja el generador, no la realidad.
- Las salidas futuras solo traen ventas anticipadas; la predicción es de la demanda final y solo se compara contra lo real cuando la fecha pasó.
- Festividades locales de Trujillo (RF-11): sin datos, no incluidas.
- Existe una sola fila de baseline en la base (índice único); su etiqueta de versión no cambia al reentrenar.
- La venta anticipada (capturas de la web) solo SUBE la predicción y solo en buses que inician en Trujillo; la curva de anticipación está medida hasta 6 días y con pocas salidas observadas dos veces.
- Con la fecha de corte fija en 08/10, la ventana de prueba (90 días antes de la fecha base) tiene cada vez menos días con datos; desde el 09/11 Ridge no demuestra mejora significativa y opera el baseline (RN-11).
