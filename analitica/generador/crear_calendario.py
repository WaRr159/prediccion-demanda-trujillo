#!/usr/bin/env python3
"""Crea calendario/calendario_2024_2026.csv a partir de las tablas que el usuario
entrego (feriados nacionales 2024-2026 y vacaciones escolares, colegios publicos, Minedu).
Columna 'origen' distingue lo que viene de las tablas ('tabla') de lo ASUMIDO ('supuesto')."""
import csv, datetime as dt, pathlib

D = dt.date
FERIADOS = {
 2024: [(1,1,"Año Nuevo"),(3,28,"Jueves Santo"),(3,29,"Viernes Santo"),(5,1,"Día del Trabajo"),
        (6,7,"Batalla de Arica y Día de la Bandera"),(6,29,"San Pedro y San Pablo"),(7,23,"Día de la Fuerza Aérea del Perú"),
        (7,28,"Fiestas Patrias"),(7,29,"Fiestas Patrias"),(8,6,"Batalla de Junín"),(8,30,"Santa Rosa de Lima"),
        (10,8,"Combate de Angamos"),(11,1,"Día de Todos los Santos"),(12,8,"Inmaculada Concepción"),
        (12,9,"Batalla de Ayacucho"),(12,25,"Navidad")],
 2025: [(1,1,"Año Nuevo"),(4,17,"Jueves Santo"),(4,18,"Viernes Santo"),(5,1,"Día del Trabajo"),
        (6,7,"Batalla de Arica y Día de la Bandera"),(6,29,"San Pedro y San Pablo"),(7,23,"Día de la Fuerza Aérea del Perú"),
        (7,28,"Fiestas Patrias"),(7,29,"Fiestas Patrias"),(8,6,"Batalla de Junín"),(8,30,"Santa Rosa de Lima"),
        (10,8,"Combate de Angamos"),(11,1,"Día de Todos los Santos"),(12,8,"Inmaculada Concepción"),
        (12,9,"Batalla de Ayacucho"),(12,25,"Navidad")],
 2026: [(1,1,"Año Nuevo"),(4,2,"Jueves Santo"),(4,3,"Viernes Santo"),(5,1,"Día del Trabajo"),
        (6,7,"Batalla de Arica y Día de la Bandera"),(6,29,"San Pedro y San Pablo"),(7,23,"Día de la Fuerza Aérea del Perú"),
        (7,28,"Fiestas Patrias"),(7,29,"Fiestas Patrias"),(8,6,"Batalla de Junín"),(8,30,"Santa Rosa de Lima"),
        (10,8,"Combate de Angamos"),(11,1,"Día de Todos los Santos"),(12,8,"Inmaculada Concepción"),
        (12,9,"Batalla de Ayacucho"),(12,25,"Navidad")],
}
# (inicio, fin, nombre, origen)
VACACIONES = [
 (D(2024,1,1),  D(2024,3,10), "Vacaciones de verano", "supuesto"),   # inicio de clases 2024 NO viene de las tablas (supuesto 11-mar)
 (D(2024,7,22), D(2024,8,2),  "Medio año",            "tabla"),
 (D(2024,12,21),D(2025,3,16), "Fin de año",           "tabla"),      # clases hasta el 20-dic-2024; 2025 empezo 17-mar
 (D(2025,5,19), D(2025,5,23), "Descanso de mayo",     "tabla"),
 (D(2025,7,28), D(2025,8,8),  "Medio año",            "tabla"),
 (D(2025,10,13),D(2025,10,17),"Descanso de octubre",  "tabla"),
 (D(2025,12,20),D(2026,3,15), "Fin de año",           "tabla"),      # clases hasta el 19-dic-2025; fin de la vacacion = supuesto (inicio 16-mar-2026)
 (D(2026,5,18), D(2026,5,22), "Descanso de mayo",     "tabla"),
 (D(2026,7,27), D(2026,8,7),  "Medio año",            "tabla"),
 (D(2026,10,12),D(2026,10,16),"Descanso de octubre",  "tabla"),
 (D(2026,12,19),D(2026,12,31),"Fin de año",           "tabla"),
]
SUPUESTO_FIN_VAC = {D(2026,3,15)}   # ultimo dia de vacacion deducido (inicio de clases 2026 asumido)

def main(salida):
    fer = {D(a,m,d): n for a, l in FERIADOS.items() for m,d,n in l}
    filas = []
    f = D(2024,1,1)
    while f <= D(2026,12,31):
        vac = next((v for v in VACACIONES if v[0] <= f <= v[1]), None)
        orig = []
        if vac:
            orig.append(vac[3] if f not in SUPUESTO_FIN_VAC else "supuesto")
        if f in fer: orig.append("tabla")
        filas.append([f.isoformat(), int(f in fer), fer.get(f,""), int(vac is not None),
                      vac[2] if vac else "", "+".join(sorted(set(orig)))])
        f += dt.timedelta(days=1)
    p = pathlib.Path(salida); p.parent.mkdir(parents=True, exist_ok=True)
    with open(p,"w",newline="",encoding="utf-8") as fh:
        w = csv.writer(fh)
        w.writerow(["fecha","es_feriado","nombre_feriado","es_vacacion_escolar","periodo_vacacion","origen"])
        w.writerows(filas)
    print(p, len(filas), "dias;", sum(r[1] for r in filas), "feriados;", sum(r[3] for r in filas), "dias de vacacion")

if __name__ == "__main__":
    import sys
    main(sys.argv[1] if len(sys.argv)>1 else "../calendario/calendario_2024_2026.csv")
