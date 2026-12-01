package pe.cruzdelsur.prediccion.cobertura;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.math.BigDecimal;
import java.util.List;

/**
 * Reportes R-09 (demanda censurada) y R-10 (cobertura de rutas).
 *
 * Como el resto de la API, se lee de las VISTAS que declara el documento
 * "Diseno de Base de Datos y Reportes": el calculo vive en la base.
 */
@Repository
public class CoberturaRepositorio {

    private final JdbcTemplate jdbc;

    public CoberturaRepositorio(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    /**
     * R-09 (RN-08). Donde la venta toca el techo de capacidad: en esas franjas
     * la demanda registrada subestima la real. Ordenado de mayor a menor censura.
     */
    public List<Censura> censura() {
        return jdbc.query("""
            SELECT ruta, tramo, franja, salidas_totales, salidas_censuradas,
                   censura_pct, ocupacion_promedio_pct, boletos_vendidos
              FROM cds.r09_censura_por_ruta
             ORDER BY censura_pct DESC, ruta, tramo, franja
            """,
            (rs, fila) -> new Censura(
                rs.getString("ruta"),
                rs.getString("tramo"),
                rs.getString("franja"),
                rs.getLong("salidas_totales"),
                rs.getLong("salidas_censuradas"),
                rs.getBigDecimal("censura_pct"),
                rs.getBigDecimal("ocupacion_promedio_pct"),
                rs.getLong("boletos_vendidos")));
    }

    /** R-10 (RN-12). Que rutas cubre el modelo y por que se excluyen las demas. */
    public List<CoberturaRuta> rutas() {
        return jdbc.query("""
            SELECT ruta, ciudad_origen, ciudad_destino, meses_historial, activa,
                   elegible_modelo, umbral_meses, motivo, tramos
              FROM cds.r10_cobertura_rutas
             ORDER BY elegible_modelo DESC, ruta
            """,
            (rs, fila) -> new CoberturaRuta(
                rs.getString("ruta"),
                rs.getString("ciudad_origen"),
                rs.getString("ciudad_destino"),
                rs.getInt("meses_historial"),
                rs.getBoolean("activa"),
                rs.getBoolean("elegible_modelo"),
                rs.getBigDecimal("umbral_meses"),
                rs.getString("motivo"),
                rs.getLong("tramos")));
    }

    public record Censura(String ruta,
                          String tramo,
                          String franja,
                          long salidasTotales,
                          long salidasCensuradas,
                          BigDecimal censuraPct,
                          BigDecimal ocupacionPromedioPct,
                          long boletosVendidos) { }

    public record CoberturaRuta(String ruta,
                                String origen,
                                String destino,
                                int mesesHistorial,
                                boolean activa,
                                boolean elegibleModelo,
                                BigDecimal umbralMeses,
                                String motivo,
                                long tramos) { }
}
