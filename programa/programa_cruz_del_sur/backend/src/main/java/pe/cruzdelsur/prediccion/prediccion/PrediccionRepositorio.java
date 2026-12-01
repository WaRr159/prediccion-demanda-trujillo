package pe.cruzdelsur.prediccion.prediccion;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.math.BigDecimal;
import java.sql.Timestamp;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.LocalTime;
import java.util.ArrayList;
import java.util.List;

/**
 * Lectura de los reportes R-01 y R-02.
 *
 * Las predicciones y sus factores se leen de las vistas de reporte. El informe
 * de ventas anticipadas agrega los hechos futuros antes de unirlos con la vista
 * de prediccion vigente, para preservar el grano de comparacion.
 */
@Repository
public class PrediccionRepositorio {

    private final JdbcTemplate jdbc;

    public PrediccionRepositorio(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    /** R-01: prediccion de demanda por franja. Los filtros son opcionales. */
    public List<Prediccion> buscar(LocalDate fecha, String ruta) {
        StringBuilder sql = new StringBuilder("""
            SELECT id_prediccion, fecha, franja, ruta, tramo, servicio,
                   demanda_predicha, ic_inferior, ic_superior,
                   ocupacion_estimada_pct, dias_horizonte,
                   timestamp_generacion, version_modelo, es_servicio_paso
              FROM cds.r01_prediccion_demanda
             WHERE 1 = 1
            """);
        List<Object> parametros = new ArrayList<>();

        if (fecha != null) {
            sql.append(" AND fecha = ?");
            parametros.add(java.sql.Date.valueOf(fecha));
        }
        if (ruta != null && !ruta.isBlank()) {
            sql.append(" AND ruta = ?");
            parametros.add(ruta);
        }
        sql.append(" ORDER BY fecha, franja, ruta, tramo");

        return jdbc.query(sql.toString(), (rs, fila) -> new Prediccion(
                rs.getLong("id_prediccion"),
                rs.getDate("fecha").toLocalDate(),
                rs.getString("franja"),
                rs.getString("ruta"),
                rs.getString("tramo"),
                rs.getString("servicio"),
                rs.getBigDecimal("demanda_predicha"),
                rs.getBigDecimal("ic_inferior"),
                rs.getBigDecimal("ic_superior"),
                rs.getBigDecimal("ocupacion_estimada_pct"),
                rs.getInt("dias_horizonte"),
                aFechaHora(rs.getTimestamp("timestamp_generacion")),
                rs.getString("version_modelo"),
                rs.getBoolean("es_servicio_paso")),
            parametros.toArray());
    }

    /**
     * Ventas posteriores al corte definitivo contra la prediccion vigente.
     * Las ventas se agregan antes de unirlas con el modelo para no repetir la
     * prediccion cuando hay varias salidas en la misma franja.
     */
    public List<VentaAnticipada> ventasAnticipadas() {
        return jdbc.query("""
            WITH ventas AS (
                SELECT h.id_fecha, h.id_franja, h.id_tramo, h.id_servicio,
                       COUNT(*) AS salidas_capturadas,
                       SUM(h.boletos_vendidos)::BIGINT AS boletos_anticipados,
                       SUM(h.asientos_disponibles)::BIGINT AS asientos_comercializables
                  FROM cds.hecho_salida_tramo h
                  JOIN cds.dim_tiempo t ON t.id_fecha = h.id_fecha
                 WHERE t.fecha > cds.fn_fecha_corte_definitiva()
                   -- Solo fechas capturadas de la web: las que se completaron con la
                   -- plantilla semanal (completar_programacion_futura.py) no tienen venta.
                   AND EXISTS (SELECT 1 FROM cds.hecho_salida_tramo c
                                WHERE c.id_fecha = h.id_fecha AND c.boletos_vendidos > 0)
                 GROUP BY h.id_fecha, h.id_franja, h.id_tramo, h.id_servicio
            )
            SELECT t.fecha, f.etiqueta_franja AS franja, r.cod_ruta AS ruta,
                   tr.terminal_origen || ' - ' || tr.terminal_destino AS tramo,
                   s.cod_servicio AS servicio, v.salidas_capturadas,
                   v.boletos_anticipados, v.asientos_comercializables,
                   p.demanda_predicha, p.ic_inferior, p.ic_superior,
                   p.dias_horizonte, p.timestamp_generacion
              FROM ventas v
              JOIN cds.dim_tiempo t ON t.id_fecha = v.id_fecha
              JOIN cds.dim_franja_horaria f ON f.id_franja = v.id_franja
              JOIN cds.dim_tramo tr ON tr.id_tramo = v.id_tramo
              JOIN cds.dim_ruta r ON r.id_ruta = tr.id_ruta
              JOIN cds.dim_servicio s ON s.id_servicio = v.id_servicio
              LEFT JOIN cds.v_prediccion_vigente p
                ON p.id_fecha = v.id_fecha
               AND p.id_franja = v.id_franja
               AND p.id_tramo = v.id_tramo
               AND p.id_servicio = v.id_servicio
             ORDER BY t.fecha, f.hora_inicio, r.cod_ruta, tr.orden_tramo, s.cod_servicio
            """,
            (rs, fila) -> new VentaAnticipada(
                rs.getDate("fecha").toLocalDate(),
                rs.getString("franja"),
                rs.getString("ruta"),
                rs.getString("tramo"),
                rs.getString("servicio"),
                rs.getLong("salidas_capturadas"),
                rs.getLong("boletos_anticipados"),
                rs.getLong("asientos_comercializables"),
                rs.getBigDecimal("demanda_predicha"),
                rs.getBigDecimal("ic_inferior"),
                rs.getBigDecimal("ic_superior"),
                rs.getObject("dias_horizonte") == null ? null : rs.getInt("dias_horizonte"),
                aFechaHora(rs.getTimestamp("timestamp_generacion"))));
    }

    /** Total horario de boletos y prediccion, agregado entre todas las rutas. */
    public List<PasajerosPorHora> pasajerosPorHora(LocalDate fecha) {
        return jdbc.query("""
            WITH boletos AS (
                SELECT h.id_fecha, h.id_franja,
                       SUM(h.boletos_vendidos)::BIGINT AS boletos_registrados
                  FROM cds.hecho_salida_tramo h
                  JOIN cds.dim_tiempo t ON t.id_fecha = h.id_fecha
                 WHERE t.fecha = ?
                 GROUP BY h.id_fecha, h.id_franja
            ),
            predicciones AS (
                SELECT p.id_fecha, p.id_franja,
                       SUM(p.demanda_predicha) AS pasajeros_predichos
                  FROM cds.v_prediccion_vigente p
                  JOIN cds.dim_tiempo t ON t.id_fecha = p.id_fecha
                 WHERE t.fecha = ?
                 GROUP BY p.id_fecha, p.id_franja
            ),
            franjas AS (
                SELECT id_fecha, id_franja FROM boletos
                UNION
                SELECT id_fecha, id_franja FROM predicciones
            )
            SELECT t.fecha, f.etiqueta_franja AS franja, f.hora_inicio,
                   p.pasajeros_predichos, b.boletos_registrados,
                   (t.fecha > cds.fn_fecha_corte_definitiva()) AS es_anticipada
              FROM franjas x
              JOIN cds.dim_tiempo t ON t.id_fecha = x.id_fecha
              JOIN cds.dim_franja_horaria f ON f.id_franja = x.id_franja
              LEFT JOIN boletos b ON b.id_fecha = x.id_fecha AND b.id_franja = x.id_franja
              LEFT JOIN predicciones p ON p.id_fecha = x.id_fecha AND p.id_franja = x.id_franja
             ORDER BY f.hora_inicio
            """,
            (rs, fila) -> new PasajerosPorHora(
                rs.getDate("fecha").toLocalDate(),
                rs.getString("franja"),
                rs.getTime("hora_inicio").toLocalTime(),
                rs.getBigDecimal("pasajeros_predichos"),
                rs.getObject("boletos_registrados") == null ? null : rs.getLong("boletos_registrados"),
                rs.getBoolean("es_anticipada")),
            java.sql.Date.valueOf(fecha), java.sql.Date.valueOf(fecha));
    }

    /** Fechas disponibles en datos observados o predicciones. */
    public List<LocalDate> fechasPasajerosPorHora() {
        return jdbc.query("""
            SELECT fecha
              FROM (
                    SELECT DISTINCT t.fecha
                      FROM cds.hecho_salida_tramo h
                      JOIN cds.dim_tiempo t ON t.id_fecha = h.id_fecha
                    UNION
                    SELECT DISTINCT t.fecha
                      FROM cds.v_prediccion_vigente p
                      JOIN cds.dim_tiempo t ON t.id_fecha = p.id_fecha
                   ) disponibles
             ORDER BY fecha
            """,
            (rs, fila) -> rs.getDate("fecha").toLocalDate());
    }

    /**
     * R-02: factores que explican UNA prediccion, ordenados por contribucion
     * (RF-13, RF-15).
     *
     * El filtro es el identificador de la prediccion, como establece el
     * documento de diseno ("Filtro: prediccion seleccionada"). Filtrar por
     * fecha, franja y ruta no sirve: una misma franja de una misma ruta tiene
     * una prediccion por tramo, y los factores saldrian mezclados.
     */
    public List<Factor> factoresDe(long idPrediccion) {
        return jdbc.query("""
            SELECT orden_contribucion, nombre_factor,
                   contribucion, contribucion_relativa_pct
              FROM cds.r02_factores_prediccion
             WHERE id_prediccion = ?
             ORDER BY orden_contribucion
            """,
            (rs, fila) -> new Factor(
                rs.getInt("orden_contribucion"),
                rs.getString("nombre_factor"),
                rs.getBigDecimal("contribucion"),
                rs.getBigDecimal("contribucion_relativa_pct")),
            idPrediccion);
    }

    /**
     * Rutas para el filtro del tablero. Se devuelven todas, con su bandera de
     * elegibilidad, para que la pantalla pueda explicar por que una ruta no
     * tiene predicciones (RN-12) en lugar de mostrarla vacia sin motivo.
     */
    public List<Ruta> rutas() {
        return jdbc.query("""
            SELECT cod_ruta, ciudad_origen, ciudad_destino,
                   meses_historial, elegible_modelo
              FROM cds.dim_ruta
             WHERE activa
             ORDER BY cod_ruta
            """,
            (rs, fila) -> new Ruta(
                rs.getString("cod_ruta"),
                rs.getString("ciudad_origen"),
                rs.getString("ciudad_destino"),
                rs.getInt("meses_historial"),
                rs.getBoolean("elegible_modelo")));
    }

    /**
     * Rango de fechas con predicciones vigentes. El tablero lo usa para abrir
     * en una fecha que tenga datos en lugar de en el dia de hoy, que durante el
     * desarrollo suele estar vacio.
     */
    public Rango rango() {
        return jdbc.queryForObject("""
            SELECT MIN(fecha) AS desde, MAX(fecha) AS hasta
              FROM cds.r01_prediccion_demanda
            """,
            (rs, fila) -> new Rango(
                rs.getDate("desde") == null ? null : rs.getDate("desde").toLocalDate(),
                rs.getDate("hasta") == null ? null : rs.getDate("hasta").toLocalDate()));
    }

    private static LocalDateTime aFechaHora(Timestamp valor) {
        return valor == null ? null : valor.toLocalDateTime();
    }

    // ── Tipos de salida ────────────────────────────────────────────────────

    public record Prediccion(long idPrediccion,
                             LocalDate fecha,
                             String franja,
                             String ruta,
                             String tramo,
                             String servicio,
                             BigDecimal demandaPredicha,
                             BigDecimal icInferior,
                             BigDecimal icSuperior,
                             BigDecimal ocupacionEstimadaPct,
                             int diasHorizonte,
                             LocalDateTime generadaEn,
                             String versionModelo,
                             boolean esServicioPaso) { }

    public record VentaAnticipada(LocalDate fecha,
                                  String franja,
                                  String ruta,
                                  String tramo,
                                  String servicio,
                                  long salidasCapturadas,
                                  long boletosAnticipados,
                                  long asientosComercializables,
                                  BigDecimal demandaPredicha,
                                  BigDecimal icInferior,
                                  BigDecimal icSuperior,
                                  Integer diasHorizonte,
                                  LocalDateTime generadaEn) { }

    public record PasajerosPorHora(LocalDate fecha,
                                   String franja,
                                   LocalTime horaInicio,
                                   BigDecimal pasajerosPredichos,
                                   Long boletosRegistrados,
                                   boolean esAnticipada) { }

    public record Factor(int orden,
                         String nombre,
                         BigDecimal contribucion,
                         BigDecimal contribucionRelativaPct) { }

    public record Rango(LocalDate desde, LocalDate hasta) { }

    public record Ruta(String codigo,
                       String origen,
                       String destino,
                       int mesesHistorial,
                       boolean elegibleModelo) { }
}
