package pe.cruzdelsur.prediccion.administracion;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;

/**
 * Panel de administracion: estado de las cargas, monitoreo del modelo y
 * comparativo de versiones (SRS 9.1, componentes C11 y C4).
 *
 * Solo lo ve el responsable de datos e IA. La restriccion esta declarada en
 * ConfiguracionSeguridad sobre la ruta /api/admin/**.
 */
@Repository
public class AdministracionRepositorio {

    private final JdbcTemplate jdbc;

    public AdministracionRepositorio(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    /** R-07. Una fila por ejecucion del proceso de carga (RF-05). */
    public List<Carga> cargas() {
        return jdbc.query("""
            SELECT id_ejecucion_carga, fecha_hora_inicio, fecha_hora_fin,
                   duracion::text AS duracion, estado, origen_datos,
                   registros_leidos, registros_cargados, registros_rechazados,
                   tasa_rechazo_pct, etapas_con_rechazo
              FROM cds.r07_estado_cargas
             ORDER BY fecha_hora_inicio DESC
            """,
            (rs, fila) -> new Carga(
                rs.getLong("id_ejecucion_carga"),
                rs.getTimestamp("fecha_hora_inicio").toLocalDateTime(),
                rs.getTimestamp("fecha_hora_fin") == null
                    ? null : rs.getTimestamp("fecha_hora_fin").toLocalDateTime(),
                rs.getString("duracion"),
                rs.getString("estado"),
                rs.getString("origen_datos"),
                rs.getInt("registros_leidos"),
                rs.getInt("registros_cargados"),
                rs.getInt("registros_rechazados"),
                rs.getBigDecimal("tasa_rechazo_pct"),
                rs.getString("etapas_con_rechazo")));
    }

    /**
     * R-06. Monitoreo del modelo en operacion (RF-29, RF-30).
     *
     * La senal de degradacion la calcula la base, no esta pantalla: aqui solo
     * se muestra. El sistema senala, la decision de reentrenar es humana.
     */
    public List<Monitoreo> monitoreo() {
        return jdbc.query("""
            SELECT fecha, version_modelo, nombre_algoritmo, estado_operacion,
                   error_observado, error_validacion, ratio_deriva,
                   senal_degradacion, diagnostico
              FROM cds.r06_desempeno_modelo
             ORDER BY fecha
            """,
            (rs, fila) -> new Monitoreo(
                rs.getDate("fecha").toLocalDate(),
                rs.getString("version_modelo"),
                rs.getString("nombre_algoritmo"),
                rs.getString("estado_operacion"),
                rs.getBigDecimal("error_observado"),
                rs.getBigDecimal("error_validacion"),
                rs.getBigDecimal("ratio_deriva"),
                rs.getBoolean("senal_degradacion"),
                rs.getString("diagnostico")));
    }

    /** R-08. Comparativo de modelos candidatos frente al baseline (RF-08, RN-11). */
    public List<Modelo> comparativo() {
        return jdbc.query("""
            SELECT version_modelo, nombre_algoritmo, es_baseline, estado_operacion,
                   version_dataset, mae, rmse, mape, wape,
                   supera_baseline, justificacion_seleccion
              FROM cds.r08_comparativo_modelos
             ORDER BY es_baseline DESC, mae
            """,
            (rs, fila) -> new Modelo(
                rs.getString("version_modelo"),
                rs.getString("nombre_algoritmo"),
                rs.getBoolean("es_baseline"),
                rs.getString("estado_operacion"),
                rs.getString("version_dataset"),
                rs.getBigDecimal("mae"),
                rs.getBigDecimal("rmse"),
                rs.getBigDecimal("mape"),
                rs.getBigDecimal("wape"),
                rs.getBoolean("supera_baseline"),
                rs.getString("justificacion_seleccion")));
    }

    public record Carga(long id,
                        LocalDateTime inicio,
                        LocalDateTime fin,
                        String duracion,
                        String estado,
                        String origenDatos,
                        int registrosLeidos,
                        int registrosCargados,
                        int registrosRechazados,
                        BigDecimal tasaRechazoPct,
                        String etapasConRechazo) { }

    public record Monitoreo(LocalDate fecha,
                            String versionModelo,
                            String algoritmo,
                            String estadoOperacion,
                            BigDecimal errorObservado,
                            BigDecimal errorValidacion,
                            BigDecimal ratioDeriva,
                            boolean senalDegradacion,
                            String diagnostico) { }

    public record Modelo(String versionModelo,
                         String algoritmo,
                         boolean esBaseline,
                         String estadoOperacion,
                         String versionDataset,
                         BigDecimal mae,
                         BigDecimal rmse,
                         BigDecimal mape,
                         BigDecimal wape,
                         boolean superaBaseline,
                         String justificacion) { }
}
