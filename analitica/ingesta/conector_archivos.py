"""
C13 · Conector de Solo Lectura (RF-12).
Adaptador entre la fuente (hoy: archivos CSV exportados del sistema de venta de boletos) y la
ingesta C1. Solo ABRE archivos en modo lectura: no escribe ni modifica el origen. La modalidad
definitiva de la fuente esta sin decidir en el SRS; cambiarla implica reemplazar SOLO esta clase,
manteniendo la misma interfaz (leer_*), porque el pipeline no conoce el origen.
"""
import csv, pathlib

class ConectorArchivos:
    nombre = "archivos CSV"

    def __init__(self, carpeta, calendario=None):
        self.carpeta = pathlib.Path(carpeta)
        self.calendario = pathlib.Path(calendario) if calendario else None
        if not self.carpeta.is_dir():
            raise SystemExit(f"No existe la carpeta de origen: {self.carpeta}")

    def _filas(self, ruta):
        with open(ruta, "r", newline="", encoding="utf-8-sig") as fh:      # modo lectura
            for n, fila in enumerate(csv.DictReader(fh), start=2):          # fila 1 = encabezado
                yield n, fila

    def leer_catalogo(self, nombre):
        return self._filas(self.carpeta / "catalogos" / f"{nombre}.csv")

    def leer_calendario(self):
        if not self.calendario or not self.calendario.is_file():
            return iter(())
        return self._filas(self.calendario)

    def leer_programacion(self):
        return self._filas(self.carpeta / "programacion_salidas.csv")

    def leer_programacion_futura(self):
        """Salidas de fechas futuras con las ventas anticipadas a la fecha de la consulta (opcional)."""
        ruta = self.carpeta / "programacion_futura.csv"
        return self._filas(ruta) if ruta.is_file() else iter(())

    def archivos_ventas(self):
        return sorted((self.carpeta / "ventas").glob("ventas_*.csv"))

    def leer_ventas(self, archivo):
        return self._filas(archivo)
