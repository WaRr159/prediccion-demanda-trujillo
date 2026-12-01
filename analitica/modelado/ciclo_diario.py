"""Ciclo diario (RF-12/RF-18): programacion futura -> carga de datos -> monitoreo -> reentrenamiento y prediccion a 7 dias.
Uso: python ciclo_diario.py [--fecha-base AAAA-MM-DD] [--origen ..\\datos_origen]
Programable con el Programador de tareas de Windows. Se detiene si un paso falla.
El primer paso completa los horarios de los dias que aun no se capturaron (sin venta inventada), para que
el tablero tenga siempre la prediccion de hoy y de los 7 dias siguientes.

La prediccion de la fecha base B cubre B+1..B+7 (RN-10). La de HOY se hace con base AYER y horizonte 1: si el
sistema estuvo apagado varios dias, sin ese paso el dia de hoy quedaria sin prediccion."""
import argparse, datetime as dt, subprocess, sys, pathlib
aq = pathlib.Path(__file__).resolve().parent
ra = aq.parent
ap = argparse.ArgumentParser()
ap.add_argument("--fecha-base", default=dt.date.today().isoformat())
ap.add_argument("--origen", default=str(ra / "datos_origen"))
a = ap.parse_args()
ayer = (dt.date.fromisoformat(a.fecha_base) - dt.timedelta(days=1)).isoformat()
pasos = [
    [sys.executable, str(ra / "generador" / "completar_programacion_futura.py"), "--desde", a.fecha_base],
    [sys.executable, str(ra / "ingesta" / "cargar_datos.py"), "--origen", a.origen,
     "--calendario", str(ra / "calendario" / "calendario_2024_2026.csv")],
    [sys.executable, str(aq / "monitorear.py")],
    [sys.executable, str(aq / "entrenar_y_predecir.py"), "--fecha-base", ayer, "--horizonte", "1"],
    [sys.executable, str(aq / "entrenar_y_predecir.py"), "--fecha-base", a.fecha_base],
]
for p in pasos:
    print(">>", pathlib.Path(p[1]).name, *p[2:], flush=True)
    if subprocess.run(p, cwd=aq).returncode != 0:
        sys.exit(f"Fallo en {pathlib.Path(p[1]).name}; ciclo detenido.")
print("Ciclo completo.")
