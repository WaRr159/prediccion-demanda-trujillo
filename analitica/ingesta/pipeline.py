"""
C1 · Ingesta / ETL (batch). RF-01 cargar, RF-02 validar, RF-03 limpiar, RF-04 consolidar, RF-05 registrar.
Orquesta el patron Pipeline. Pertenece al subsistema analitico (offline, periodico): no se ejecuta
dentro de la aplicacion web.
"""
import collections, datetime as dt, time
import psycopg
from etapas import (Rechazo, validar_programacion, validar_boleto, limpiar_boleto, seudonimo, _f)

MAX_RECHAZOS_POR_MOTIVO = 200    # tope de filas de detalle por (etapa, campo, motivo); el conteo total siempre es exacto

class Pipeline:
    def __init__(self, conector, conn_params, sal, solo_validar=False, log=print):
        self.c, self.params, self.sal, self.solo_validar, self.log = conector, conn_params, sal, solo_validar, log
        self.rechazos = []                         # (etapa, motivo_texto)
        self.conteo_rechazo = collections.Counter()
        self.leidos = self.cargados = self.rechazados = 0

    # ---------------------------------------------------------------- rechazos
    def _rechazar(self, rz, archivo, fila, cuantos=1):
        clave = (rz.etapa, rz.campo, rz.motivo)
        self.conteo_rechazo[clave] += cuantos
        self.rechazados += cuantos
        if self.conteo_rechazo[clave] <= MAX_RECHAZOS_POR_MOTIVO:
            texto = (f"{archivo} fila {fila} " if fila else f"{archivo} ") + f"campo={rz.campo} motivo={rz.motivo}"      # SIN valores (RN-13)
            self.rechazos.append((rz.etapa, f"{rz.campo}: {rz.motivo}"[:200], texto[:500]))

    # ---------------------------------------------------------------- ejecucion
    def ejecutar(self):
        t0 = time.time()
        if self.solo_validar:      # ensayo: todo dentro de una transaccion que se revierte; no deja rastro
            resumen = self._cargar(None)
            resumen.update(id_ejecucion=0, estado="ensayo (revertido)", segundos=round(time.time() - t0, 1))
            return resumen
        # La ejecucion se registra y confirma ANTES de cargar: si todo falla, queda constancia (RF-05).
        with psycopg.connect(**self.params, autocommit=True) as reg:
            id_ej = reg.execute(
                "INSERT INTO cds.ejecucion_carga (estado, origen_datos) VALUES ('en ejecucion', %s) "
                "RETURNING id_ejecucion_carga", (f"{self.c.nombre}: {self.c.carpeta.name}",)).fetchone()[0]
            self.log(f"Ejecucion de carga #{id_ej} iniciada.")
            try:
                resumen = self._cargar(id_ej)
                estado = "exitosa" if self.rechazados == 0 else "parcial"
                if self.cargados == 0: estado = "fallida"
            except Exception as e:
                estado, resumen = "fallida", {}
                self.log(f"ERROR: {type(e).__name__}: {str(e)[:300]}")
                self.cargados = 0
            reg.execute(
                "UPDATE cds.ejecucion_carga SET fecha_hora_fin = CURRENT_TIMESTAMP, estado = %s, "
                "registros_leidos = %s, registros_cargados = %s, registros_rechazados = %s "
                "WHERE id_ejecucion_carga = %s",
                (estado, self.leidos, self.cargados, self.rechazados, id_ej))
            # Si la carga se revirtio, el detalle de rechazos se guarda aparte del resto de los datos.
            if estado == "fallida":
                self._guardar_rechazos(reg, id_ej)
        resumen.update(id_ejecucion=id_ej, estado=estado, segundos=round(time.time() - t0, 1))
        return resumen

    def _fecha_corte(self, cn, conteo):
        """Actualiza la fecha de corte de datos definitivos (parche 16): la ultima fecha que trae boletos
        en los archivos de ventas. Las fechas posteriores solo tienen ventas anticipadas de la programacion
        futura y no deben compararse contra lo predicho. Se guarda como AAMMDD en parametro_regla."""
        if not conteo:
            self.log("Sin ventas definitivas en esta carga: la fecha de corte no cambia."); return
        corte = max(k[0] for k in conteo)
        valor = int(corte.strftime("%y%m%d"))
        actual = cn.execute("SELECT valor_parametro FROM cds.parametro_regla WHERE cod_regla='DAT' "
                            "AND nombre_parametro='fecha_corte_definitiva_aammdd' AND vigente_hasta IS NULL").fetchone()
        if actual and int(actual[0]) == valor:
            self.log(f"Fecha de corte de datos definitivos: {corte} (sin cambios)."); return
        cn.execute("UPDATE cds.parametro_regla SET vigente_hasta = CURRENT_TIMESTAMP WHERE cod_regla='DAT' "
                   "AND nombre_parametro='fecha_corte_definitiva_aammdd' AND vigente_hasta IS NULL")
        cn.execute("INSERT INTO cds.parametro_regla (cod_regla, nombre_parametro, valor_parametro) "
                   "VALUES ('DAT', 'fecha_corte_definitiva_aammdd', %s)", (valor,))
        self.log(f"Fecha de corte de datos definitivos: {corte}.")

    def _guardar_rechazos(self, conn, id_ej):
        if self.rechazos:
            with conn.cursor() as cur:
                cur.executemany(
                    "INSERT INTO cds.rechazo_carga (id_ejecucion_carga, etapa_pipeline, motivo_rechazo, registro_origen) "
                    "VALUES (%s,%s,%s,%s)", [(id_ej, e, m, t) for e, m, t in self.rechazos])

    # ---------------------------------------------------------------- nucleo
    def _cargar(self, id_ej):
        with psycopg.connect(**self.params) as cn:                 # transaccion unica: todo o nada
            if id_ej is None:
                id_ej = cn.execute("INSERT INTO cds.ejecucion_carga (estado, origen_datos) VALUES ('en ejecucion', %s) "
                                   "RETURNING id_ejecucion_carga", (f"ensayo {self.c.nombre}",)).fetchone()[0]
            self._catalogos(cn)
            self._calendario(cn)
            cat = self._cargar_referencias(cn)
            prog = self._programacion(cat)
            conteo = self._ventas(cat)
            filas = self._consolidar(cat, prog, conteo)
            self._insertar_hechos(cn, id_ej, cat, filas)
            self._guardar_rechazos(cn, id_ej)
            self._fecha_corte(cn, conteo)
            hist = cn.execute("SELECT * FROM cds.fn_actualizar_historial_rutas()").fetchall()
            self.log("Historial por ruta (RN-12): " + "; ".join(
                f"{r[0]}={r[2]} meses ({'elegible' if r[3] else 'NO elegible'})" for r in hist))
            if self.solo_validar:
                cn.rollback(); self.log("Modo --solo-validar: no se confirmo ningun cambio en los datos.")
            else:
                cn.commit()
        return {"hechos": len(filas), "historial": [(r[0], r[2], r[3]) for r in hist]}

    # ---- catalogos y calendario
    def _catalogos(self, cn):
        cur = cn.cursor()
        for _, r in self.c.leer_catalogo("agencias"):
            cur.execute("INSERT INTO cds.dim_agencia (cod_agencia,nombre_agencia,ciudad,es_piloto) VALUES (%s,%s,%s,%s) "
                        "ON CONFLICT (cod_agencia) DO UPDATE SET nombre_agencia=EXCLUDED.nombre_agencia, "
                        "ciudad=EXCLUDED.ciudad, es_piloto=EXCLUDED.es_piloto",
                        (r["cod_agencia"], r["nombre_agencia"], r["ciudad"], r["es_piloto"] == "1"))
        for _, r in self.c.leer_catalogo("servicios"):
            cur.execute("INSERT INTO cds.dim_servicio (cod_servicio,categoria_servicio,capacidad_asientos) VALUES (%s,%s,%s) "
                        "ON CONFLICT (cod_servicio) DO UPDATE SET categoria_servicio=EXCLUDED.categoria_servicio, "
                        "capacidad_asientos=EXCLUDED.capacidad_asientos",
                        (r["cod_servicio"], r["categoria_servicio"], int(r["capacidad_asientos"])))
        for _, r in self.c.leer_catalogo("rutas"):
            cur.execute("INSERT INTO cds.dim_ruta (cod_ruta,ciudad_origen,ciudad_destino) VALUES (%s,%s,%s) "
                        "ON CONFLICT (cod_ruta) DO UPDATE SET ciudad_origen=EXCLUDED.ciudad_origen, "
                        "ciudad_destino=EXCLUDED.ciudad_destino", (r["cod_ruta"], r["ciudad_origen"], r["ciudad_destino"]))
        for _, r in self.c.leer_catalogo("tramos"):
            cur.execute("INSERT INTO cds.dim_tramo (id_ruta,orden_tramo,terminal_origen,terminal_destino) "
                        "SELECT id_ruta,%s,%s,%s FROM cds.dim_ruta WHERE cod_ruta=%s "
                        "ON CONFLICT (id_ruta,orden_tramo) DO UPDATE SET terminal_origen=EXCLUDED.terminal_origen, "
                        "terminal_destino=EXCLUDED.terminal_destino",
                        (int(r["orden_tramo"]), r["terminal_origen"], r["terminal_destino"], r["cod_ruta"]))
        self.log("Catalogos cargados.")

    def _calendario(self, cn):
        filas = [(r["fecha"], r["es_feriado"] == "1", r["es_vacacion_escolar"] == "1") for _, r in self.c.leer_calendario()]
        if not filas: self.log("Sin archivo de calendario: se conserva el de dim_tiempo."); return
        with cn.cursor() as cur:
            cur.executemany("UPDATE cds.dim_tiempo SET es_feriado=%s, es_vacacion_escolar=%s WHERE fecha=%s",
                            [(f, v, d) for d, f, v in filas])
        self.log(f"Calendario aplicado: {len(filas)} dias.")

    def _cargar_referencias(self, cn):
        q = lambda s: cn.execute(s).fetchall()
        fechas = q("SELECT MIN(fecha), MAX(fecha) FROM cds.dim_tiempo")[0]
        return {
            "fecha_min": fechas[0], "fecha_max": fechas[1],
            "capacidad": {c: k for c, k in q("SELECT cod_servicio, capacidad_asientos FROM cds.dim_servicio")},
            "id_servicio": {c: i for i, c in q("SELECT id_servicio, cod_servicio FROM cds.dim_servicio")},
            "rutas": {c: i for i, c in q("SELECT id_ruta, cod_ruta FROM cds.dim_ruta")},
            "agencias": {c: i for i, c in q("SELECT id_agencia, cod_agencia FROM cds.dim_agencia")},
            "piloto": q("SELECT id_agencia FROM cds.dim_agencia WHERE es_piloto")[0][0],
            "tramos": {(c, o): i for i, c, o in q(
                "SELECT t.id_tramo, r.cod_ruta, t.orden_tramo FROM cds.dim_tramo t JOIN cds.dim_ruta r USING (id_ruta)")},
            "franjas": q("SELECT id_franja, hora_inicio, hora_fin FROM cds.dim_franja_horaria ORDER BY hora_inicio"),
        }

    # ---- programacion (RF-01/02/04)
    def _programacion(self, cat):
        prog, vistos = {}, set()
        for nombre, filas in (("programacion_salidas.csv", self.c.leer_programacion()),
                              ("programacion_futura.csv", self.c.leer_programacion_futura())):
            for n, r in filas:
                self.leidos += 1
                try:
                    fecha, hora, asientos, ant = validar_programacion(r, cat)
                    clave = (fecha, hora, _f(r, "cod_servicio"), _f(r, "cod_ruta"), int(_f(r, "orden_tramo")))
                    if clave in vistos: raise Rechazo("deduplicacion", "salida", "fila_repetida")
                    vistos.add(clave)
                    prog[clave] = (asientos, _f(r, "cod_agencia_origen"), ant)
                except Rechazo as rz:
                    self._rechazar(rz, nombre, n)
        self.log(f"Programacion: {len(prog)} salidas-tramo validas.")
        return prog

    # ---- ventas (RF-01/02/03, RN-13)
    def _ventas(self, cat):
        conteo = collections.Counter()
        for archivo in self.c.archivos_ventas():
            vistos_boleto, vistos_pasajero = set(), set()
            n_ok = 0
            for n, r in self.c.leer_ventas(archivo):
                self.leidos += 1
                try:
                    fecha, hora = validar_boleto(r, cat)                         # RF-02
                    limpio = limpiar_boleto(r)                                   # RF-03
                    ruta, tr, serv = _f(r, "cod_ruta"), int(_f(r, "orden_tramo")), _f(r, "cod_servicio")
                    clave_salida = (fecha, hora, serv, ruta, tr)
                    k1 = (_f(r, "id_boleto"), tr)
                    if k1 in vistos_boleto: raise Rechazo("deduplicacion", "id_boleto", "boleto_repetido")
                    k2 = (seudonimo(limpio, self.sal), clave_salida)             # RN-13: despues de esto
                    del limpio                                                   # los datos personales se descartan
                    if k2 in vistos_pasajero: raise Rechazo("deduplicacion", "pasajero", "mismo_pasajero_misma_salida")
                    vistos_boleto.add(k1); vistos_pasajero.add(k2)
                    conteo[clave_salida] += 1; n_ok += 1
                except Rechazo as rz:
                    self._rechazar(rz, archivo.name, n)
            self.log(f"  {archivo.name}: {n_ok} boletos validos")
        return conteo

    # ---- consolidacion (RF-04)
    def _consolidar(self, cat, prog, conteo):
        filas, cargadas = [], set()
        for clave, (asientos, origen, anticipados) in prog.items():
            bol = conteo.get(clave, 0)
            if clave not in conteo and anticipados is not None:
                bol = anticipados        # salida futura: ventas anticipadas a la fecha de la consulta
            desc = f"{clave[0]} {clave[1]} {clave[2]} {clave[3]} tramo{clave[4]}"
            if bol > cat["capacidad"][clave[2]]:
                self._rechazar(Rechazo("carga", "salida", "boletos_superan_capacidad"), desc, 0, cuantos=1 + bol)
                continue
            fila_hora = dt.time.fromisoformat(clave[1])
            id_fr = next((i for i, a, b in cat["franjas"] if a <= fila_hora < b), None)
            if id_fr is None:
                self._rechazar(Rechazo("carga", "hora_salida", "sin_franja_horaria"), desc, 0, cuantos=1 + bol); continue
            cargadas.add(clave)
            filas.append((cat["piloto"], int(clave[0].strftime("%Y%m%d")), id_fr, cat["rutas"][clave[3]],
                          cat["tramos"][(clave[3], clave[4])], cat["id_servicio"][clave[2]], fila_hora, origen,
                          asientos, bol))
        huerfanos = [k for k in conteo if k not in prog]
        for k in huerfanos:   # boletos de salidas que no estan en la programacion: no se pueden ubicar en el hecho
            self._rechazar(Rechazo("carga", "salida", "boleto_sin_salida_programada"),
                           f"{k[0]} {k[1]} {k[2]} {k[3]} tramo{k[4]}", 0, cuantos=conteo[k])
        if huerfanos: self.log(f"Salidas con boletos pero sin programacion: {len(huerfanos)} (rechazadas).")
        # registros_cargados: filas de programacion cargadas + boletos incorporados
        # (las ventas anticipadas vienen ya agregadas en la programacion: no cuentan como boletos leidos)
        self.cargados = len(filas) + sum(conteo.get(k, 0) for k in prog if k in cargadas)
        return filas

    def _insertar_hechos(self, cn, id_ej, cat, filas):
        sql = ("INSERT INTO cds.hecho_salida_tramo (id_agencia,id_fecha,id_franja,id_ruta,id_tramo,id_servicio,"
               "hora_salida_programada,cod_agencia_origen,es_servicio_paso,asientos_disponibles,boletos_vendidos,"
               "ocupacion_pct,flag_demanda_censurada,id_ejecucion_carga) "
               "VALUES (%s,%s,%s,%s,%s,%s,%s,%s,FALSE,%s,%s,0,FALSE,%s) "
               "ON CONFLICT (id_fecha,hora_salida_programada,id_servicio,id_tramo) DO UPDATE SET "
               "asientos_disponibles=EXCLUDED.asientos_disponibles, boletos_vendidos=EXCLUDED.boletos_vendidos, "
               "id_ejecucion_carga=EXCLUDED.id_ejecucion_carga, id_franja=EXCLUDED.id_franja, "
               "cod_agencia_origen=EXCLUDED.cod_agencia_origen")
        with cn.cursor() as cur:
            cur.executemany(sql, [f[:8] + (f[8], f[9], id_ej) for f in filas])
        self.log(f"Hechos cargados: {len(filas)} salidas-tramo.")
