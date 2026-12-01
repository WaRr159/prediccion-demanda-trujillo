package pe.cruzdelsur.prediccion.resumen;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.math.BigDecimal;
import java.sql.Date;
import java.sql.Timestamp;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.LocalTime;
import java.util.List;

/**
 * Resumen de la semana para la pantalla de inicio: hoy y los 7 dias del
 * horizonte (RN-10). Lee las mismas vistas de reporte que las demas pantallas
 * (R-01, R-03, R-05, R-06), de modo que las cifras coinciden con ellas.
 */
@Repository
public class ResumenRepositorio {

    /** RN-10: horizonte maximo de prediccion. */
    static final int HORIZONTE_DIAS = 7;

    private final JdbcTemplate jdbc;

    public ResumenRepositorio(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public Resumen resumen(LocalDate hoy) {
        LocalDate hasta = hoy.plusDays(HORIZONTE_DIAS);
        Date d = Date.valueOf(hoy), h = Date.valueOf(hasta);

        Indicadores indicadores = jdbc.queryForObject("""
            SELECT COALESCE(SUM(demanda_predicha) FILTER (WHERE fecha = ?), 0)       AS hoy,
                   COALESCE(SUM(demanda_predicha) FILTER (WHERE fecha > ?), 0)       AS semana,
                   ROUND(AVG(ocupacion_estimada_pct), 1)                              AS ocupacion,
                   COUNT(*)                                                           AS celdas,
                   MAX(fecha)                                                         AS ultima_fecha,
                   MAX(timestamp_generacion)                                          AS generada,
                   MAX(version_modelo)                                                AS version
              FROM cds.r01_prediccion_demanda
             WHERE fecha BETWEEN ? AND ?
            """,
            (rs, i) -> new Indicadores(
                rs.getBigDecimal("hoy"), rs.getBigDecimal("semana"), rs.getBigDecimal("ocupacion"),
                rs.getLong("celdas"),
                rs.getDate("ultima_fecha") == null ? null : rs.getDate("ultima_fecha").toLocalDate(),
                aFechaHora(rs.getTimestamp("generada")), rs.getString("version")),
            d, d, d, h);

        List<Dia> dias = jdbc.query("""
            WITH pred AS (
                SELECT fecha, SUM(demanda_predicha) AS predichos
                  FROM cds.r01_prediccion_demanda
                 WHERE fecha BETWEEN ? AND ?
                 GROUP BY fecha
            ), vend AS (
                SELECT t.fecha, SUM(h.boletos_vendidos)::BIGINT AS vendidos
                  FROM cds.hecho_salida_tramo h
                  JOIN cds.dim_tiempo t ON t.id_fecha = h.id_fecha
                 WHERE t.fecha BETWEEN ? AND ? AND t.fecha > cds.fn_fecha_corte_definitiva()
                 GROUP BY t.fecha
            )
            SELECT g.fecha::DATE AS fecha, p.predichos, COALESCE(v.vendidos, 0) AS vendidos
              FROM generate_series(?::DATE, ?::DATE, INTERVAL '1 day') g(fecha)
              LEFT JOIN pred p ON p.fecha = g.fecha::DATE
              LEFT JOIN vend v ON v.fecha = g.fecha::DATE
             ORDER BY 1
            """,
            (rs, i) -> new Dia(rs.getDate("fecha").toLocalDate(),
                               rs.getBigDecimal("predichos"), rs.getLong("vendidos")),
            d, h, d, h, d, h);

        List<Ruta> rutas = jdbc.query("""
            SELECT p.ruta, r.ciudad_destino AS destino, SUM(p.demanda_predicha) AS predichos,
                   ROUND(AVG(p.ocupacion_estimada_pct), 1) AS ocupacion
              FROM cds.r01_prediccion_demanda p
              JOIN cds.dim_ruta r ON r.cod_ruta = p.ruta
             WHERE p.fecha BETWEEN ? AND ?
             GROUP BY p.ruta, r.ciudad_destino
             ORDER BY predichos DESC
            """,
            (rs, i) -> new Ruta(rs.getString("ruta"), rs.getString("destino"),
                                rs.getBigDecimal("predichos"), rs.getBigDecimal("ocupacion")),
            d, h);

        // Mapa de calor: se suman solo los tramos que salen de Trujillo, para no
        // contar dos veces al pasajero que viaja Trujillo - Lima (pasa por los dos tramos).
        List<Celda> calor = jdbc.query("""
            SELECT p.fecha, f.hora_inicio, SUM(p.demanda_predicha) AS predichos
              FROM cds.r01_prediccion_demanda p
              JOIN cds.dim_franja_horaria f ON f.etiqueta_franja = p.franja
             WHERE p.fecha BETWEEN ? AND ? AND p.tramo LIKE 'Trujillo -%'
             GROUP BY p.fecha, f.hora_inicio
             ORDER BY p.fecha, f.hora_inicio
            """,
            (rs, i) -> new Celda(rs.getDate("fecha").toLocalDate(),
                                 rs.getTime("hora_inicio").toLocalTime(), rs.getBigDecimal("predichos")),
            d, h);

        List<Alertas> alertas = jdbc.query("""
            SELECT tipo_alerta, COUNT(*) AS total,
                   COUNT(*) FILTER (WHERE es_accionable AND decision_registrada IS NULL) AS pendientes
              FROM cds.r03_bandeja_alertas
             WHERE estado_alerta = 'activa' AND fecha BETWEEN ? AND ?
             GROUP BY tipo_alerta
             ORDER BY tipo_alerta
            """,
            (rs, i) -> new Alertas(rs.getString("tipo_alerta"), rs.getLong("total"), rs.getLong("pendientes")),
            d, h);

        Modelo modelo = jdbc.query("""
            SELECT vm.etiqueta_version, vm.nombre_algoritmo, vm.es_baseline,
                   (SELECT valor_metrica FROM cds.metrica_modelo m
                     WHERE m.id_version_modelo = vm.id_version_modelo
                       AND m.nombre_metrica = 'WAPE' AND m.tipo_conjunto = 'prueba') AS wape_prueba,
                   (SELECT diagnostico FROM cds.r06_desempeno_modelo r
                     WHERE r.version_modelo = vm.etiqueta_version ORDER BY r.fecha DESC LIMIT 1) AS diagnostico
              FROM cds.version_modelo vm
             WHERE vm.estado_operacion = 'en produccion'
            """,
            rs -> rs.next()
                ? new Modelo(rs.getString("etiqueta_version"), rs.getString("nombre_algoritmo"),
                             rs.getBoolean("es_baseline"), rs.getBigDecimal("wape_prueba"),
                             rs.getString("diagnostico"))
                : null);

        Adopcion adopcion = jdbc.query("""
            SELECT semana, recomendaciones_accionables, decisiones_registradas, adopcion_pct, meta_pct
              FROM cds.r05_adopcion_semanal
             WHERE semana <= ?
             ORDER BY semana DESC
             LIMIT 1
            """,
            rs -> rs.next()
                ? new Adopcion(rs.getDate("semana").toLocalDate(), rs.getLong("recomendaciones_accionables"),
                               rs.getLong("decisiones_registradas"), rs.getBigDecimal("adopcion_pct"),
                               rs.getBigDecimal("meta_pct"))
                : null,
            d);   // la semana en curso o la ultima con recomendaciones, no una semana futura

        LocalDate corte = jdbc.queryForObject("SELECT cds.fn_fecha_corte_definitiva()", LocalDate.class);

        return new Resumen(hoy, hasta, corte, indicadores, dias, rutas, calor, alertas, modelo, adopcion);
    }

    private static LocalDateTime aFechaHora(Timestamp valor) {
        return valor == null ? null : valor.toLocalDateTime();
    }

    // ── Tipos de salida ────────────────────────────────────────────────────

    public record Resumen(LocalDate desde, LocalDate hasta, LocalDate corteDefinitivo,
                          Indicadores indicadores, List<Dia> dias, List<Ruta> rutas,
                          List<Celda> mapaCalor, List<Alertas> alertas,
                          Modelo modelo, Adopcion adopcion) { }

    public record Indicadores(BigDecimal pasajerosHoy, BigDecimal pasajerosSemana,
                              BigDecimal ocupacionPromedioPct, long predicciones,
                              LocalDate ultimaFechaPredicha, LocalDateTime generadaEn,
                              String versionModelo) { }

    public record Dia(LocalDate fecha, BigDecimal pasajerosPredichos, long boletosVendidos) { }

    public record Ruta(String ruta, String destino, BigDecimal pasajerosPredichos,
                       BigDecimal ocupacionPromedioPct) { }

    public record Celda(LocalDate fecha, LocalTime hora, BigDecimal pasajerosPredichos) { }

    public record Alertas(String tipo, long total, long pendientesDeDecision) { }

    public record Modelo(String version, String algoritmo, boolean esBaseline,
                         BigDecimal wapePrueba, String diagnostico) { }

    public record Adopcion(LocalDate semana, long accionables, long decisiones,
                           BigDecimal adopcionPct, BigDecimal metaPct) { }
}
