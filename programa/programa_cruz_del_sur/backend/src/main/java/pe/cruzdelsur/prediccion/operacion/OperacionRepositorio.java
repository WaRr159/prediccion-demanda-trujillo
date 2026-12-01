package pe.cruzdelsur.prediccion.operacion;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;

/**
 * Bandeja de alertas (R-03) y registro de decisiones (R-25).
 *
 * El registro de la decision es la unica escritura que hace esta API. Todo lo
 * demas es lectura. Las comprobaciones de si la decision es admisible no estan
 * aqui: las hace el motor con el disparador de RN-15 y RNF-03, y con la clave
 * unica de IR-4 que impide decidir dos veces sobre la misma recomendacion.
 */
@Repository
public class OperacionRepositorio {

    private final JdbcTemplate jdbc;

    public OperacionRepositorio(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    /** R-03. Filtros por tipo, estado y fecha, como pide el diseno. */
    public List<Alerta> alertas(String tipo, String estado, LocalDate fecha) {
        StringBuilder sql = new StringBuilder("""
            SELECT id_alerta, id_recomendacion, tipo_alerta, estado_alerta,
                   fecha, franja, ruta, tramo, valor_evaluado,
                   regla_aplicada, umbral_evaluado, texto_recomendacion,
                   es_accionable, nota_accionabilidad, decision_registrada,
                   timestamp_deteccion
              FROM cds.r03_bandeja_alertas
             WHERE 1 = 1
            """);
        List<Object> parametros = new ArrayList<>();

        if (tipo != null && !tipo.isBlank()) {
            sql.append(" AND tipo_alerta = ?");
            parametros.add(tipo);
        }
        if (estado != null && !estado.isBlank()) {
            sql.append(" AND estado_alerta = ?");
            parametros.add(estado);
        }
        if (fecha != null) {
            sql.append(" AND fecha = ?");
            parametros.add(java.sql.Date.valueOf(fecha));
        }
        sql.append(" ORDER BY tipo_alerta, fecha DESC, franja");

        return jdbc.query(sql.toString(), (rs, fila) -> new Alerta(
                rs.getLong("id_alerta"),
                (Long) rs.getObject("id_recomendacion"),
                rs.getString("tipo_alerta"),
                rs.getString("estado_alerta"),
                rs.getDate("fecha").toLocalDate(),
                rs.getString("franja"),
                rs.getString("ruta"),
                rs.getString("tramo"),
                rs.getBigDecimal("valor_evaluado"),
                rs.getString("regla_aplicada"),
                rs.getBigDecimal("umbral_evaluado"),
                rs.getString("texto_recomendacion"),
                rs.getBoolean("es_accionable"),
                rs.getString("nota_accionabilidad"),
                rs.getString("decision_registrada"),
                rs.getTimestamp("timestamp_deteccion").toLocalDateTime()),
            parametros.toArray());
    }

    /** Fechas que tienen alertas, para que la bandeja abra en una con datos. */
    public List<LocalDate> fechasConAlertas() {
        return jdbc.queryForList(
            "SELECT DISTINCT fecha FROM cds.r03_bandeja_alertas ORDER BY fecha DESC",
            LocalDate.class);
    }

    /**
     * RF-25. Registra la decision del coordinador.
     *
     * No se valida aqui que la recomendacion sea accionable ni que el perfil
     * pueda decidir: si no lo son, el motor lanza el error con el texto de la
     * regla y ManejadorDeErrores lo devuelve como 422.
     */
    public void registrarDecision(long idRecomendacion, String usuarioAcceso,
                                  String clasificacion, String comentario) {
        jdbc.update("""
            INSERT INTO cds.decision (id_recomendacion, id_usuario, clasificacion, comentario)
            VALUES (?, (SELECT id_usuario FROM cds.dim_usuario WHERE usuario_acceso = ?), ?, ?)
            """,
            idRecomendacion, usuarioAcceso, clasificacion,
            comentario == null || comentario.isBlank() ? null : comentario);
    }

    /** R-04. Comparacion entre lo predicho y lo realmente observado. */
    public List<PredichoVsReal> predichoVsReal() {
        return jdbc.query("""
            SELECT fecha, franja, ruta, tramo, demanda_predicha, demanda_real,
                   desviacion_absoluta, desviacion_pct, flag_demanda_censurada, advertencia
              FROM cds.r04_predicho_vs_real
             ORDER BY fecha DESC, franja
            """,
            (rs, fila) -> new PredichoVsReal(
                rs.getDate("fecha").toLocalDate(),
                rs.getString("franja"),
                rs.getString("ruta"),
                rs.getString("tramo"),
                rs.getBigDecimal("demanda_predicha"),
                rs.getInt("demanda_real"),
                rs.getBigDecimal("desviacion_absoluta"),
                rs.getBigDecimal("desviacion_pct"),
                rs.getBoolean("flag_demanda_censurada"),
                rs.getString("advertencia")));
    }

    /** R-05. Indicador semanal de adopcion frente a la meta del 70 %. */
    public List<Adopcion> adopcionSemanal() {
        return jdbc.query("""
            SELECT semana, recomendaciones_accionables, decisiones_registradas,
                   pendientes_de_decision, aceptadas, ajustadas, descartadas,
                   adopcion_pct, meta_pct
              FROM cds.r05_adopcion_semanal
             ORDER BY semana
            """,
            (rs, fila) -> new Adopcion(
                rs.getDate("semana").toLocalDate(),
                rs.getLong("recomendaciones_accionables"),
                rs.getLong("decisiones_registradas"),
                rs.getLong("pendientes_de_decision"),
                rs.getLong("aceptadas"),
                rs.getLong("ajustadas"),
                rs.getLong("descartadas"),
                rs.getBigDecimal("adopcion_pct"),
                rs.getBigDecimal("meta_pct")));
    }

    public record Alerta(long idAlerta,
                         Long idRecomendacion,
                         String tipoAlerta,
                         String estadoAlerta,
                         LocalDate fecha,
                         String franja,
                         String ruta,
                         String tramo,
                         BigDecimal valorEvaluado,
                         String reglaAplicada,
                         BigDecimal umbralEvaluado,
                         String textoRecomendacion,
                         boolean esAccionable,
                         String notaAccionabilidad,
                         String decisionRegistrada,
                         LocalDateTime detectadaEn) { }

    public record PredichoVsReal(LocalDate fecha,
                                 String franja,
                                 String ruta,
                                 String tramo,
                                 BigDecimal demandaPredicha,
                                 int demandaReal,
                                 BigDecimal desviacionAbsoluta,
                                 BigDecimal desviacionPct,
                                 boolean demandaCensurada,
                                 String advertencia) { }

    public record Adopcion(LocalDate semana,
                           long recomendacionesAccionables,
                           long decisionesRegistradas,
                           long pendientesDeDecision,
                           long aceptadas,
                           long ajustadas,
                           long descartadas,
                           BigDecimal adopcionPct,
                           BigDecimal metaPct) { }
}
