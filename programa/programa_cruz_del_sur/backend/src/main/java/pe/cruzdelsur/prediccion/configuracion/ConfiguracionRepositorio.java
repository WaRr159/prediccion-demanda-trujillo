package pe.cruzdelsur.prediccion.configuracion;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

import java.math.BigDecimal;
import java.sql.Timestamp;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.List;

/**
 * Estado de los datos (RF-25) y umbrales de las reglas de negocio (RF-22).
 *
 * Los umbrales viven en cds.parametro_regla con vigencia temporal: cambiar uno
 * no sobrescribe el anterior, cierra su vigencia e inserta el nuevo. Asi queda
 * trazado con que umbral se genero cada alerta.
 */
@Repository
public class ConfiguracionRepositorio {

    private final JdbcTemplate jdbc;

    public ConfiguracionRepositorio(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    /** RF-25: cuando se cargaron los datos, hasta que fecha son definitivos y cuando se predijo. */
    public EstadoDatos estado() {
        return jdbc.queryForObject("""
            SELECT (SELECT fecha_hora_fin FROM cds.ejecucion_carga
                     WHERE fecha_hora_fin IS NOT NULL AND estado IN ('exitosa', 'parcial')
                     ORDER BY fecha_hora_fin DESC LIMIT 1)                  AS ultima_carga,
                   (SELECT estado FROM cds.ejecucion_carga
                     WHERE fecha_hora_fin IS NOT NULL
                     ORDER BY fecha_hora_fin DESC LIMIT 1)                  AS estado_ultima_carga,
                   cds.fn_fecha_corte_definitiva()                          AS datos_definitivos_hasta,
                   (SELECT MAX(timestamp_generacion) FROM cds.prediccion)   AS ultima_prediccion,
                   (SELECT etiqueta_version FROM cds.version_modelo
                     WHERE estado_operacion = 'en produccion'
                     ORDER BY id_version_modelo DESC LIMIT 1)               AS modelo_en_produccion
            """,
            (rs, fila) -> new EstadoDatos(
                aFechaHora(rs.getTimestamp("ultima_carga")),
                rs.getString("estado_ultima_carga"),
                rs.getDate("datos_definitivos_hasta") == null ? null
                    : rs.getDate("datos_definitivos_hasta").toLocalDate(),
                aFechaHora(rs.getTimestamp("ultima_prediccion")),
                rs.getString("modelo_en_produccion")));
    }

    /** Valores vigentes y su historial, del mas reciente al mas antiguo. */
    public List<Umbral> umbrales() {
        return jdbc.query("""
            SELECT id_parametro_regla, cod_regla, nombre_parametro, valor_parametro,
                   vigente_desde, vigente_hasta
              FROM cds.parametro_regla
             ORDER BY cod_regla, nombre_parametro, vigente_desde DESC
            """,
            (rs, fila) -> new Umbral(
                rs.getLong("id_parametro_regla"),
                rs.getString("cod_regla"),
                rs.getString("nombre_parametro"),
                rs.getBigDecimal("valor_parametro"),
                aFechaHora(rs.getTimestamp("vigente_desde")),
                aFechaHora(rs.getTimestamp("vigente_hasta"))));
    }

    public BigDecimal valorVigente(String codRegla, String nombreParametro) {
        List<BigDecimal> valores = jdbc.queryForList("""
            SELECT valor_parametro FROM cds.parametro_regla
             WHERE cod_regla = ? AND nombre_parametro = ? AND vigente_hasta IS NULL
            """, BigDecimal.class, codRegla, nombreParametro);
        return valores.isEmpty() ? null : valores.get(0);
    }

    /** Cierra la vigencia del valor actual e inserta el nuevo, en una sola transaccion. */
    @Transactional
    public void cambiarUmbral(String codRegla, String nombreParametro, BigDecimal valor) {
        jdbc.update("""
            UPDATE cds.parametro_regla SET vigente_hasta = CURRENT_TIMESTAMP
             WHERE cod_regla = ? AND nombre_parametro = ? AND vigente_hasta IS NULL
            """, codRegla, nombreParametro);
        jdbc.update("""
            INSERT INTO cds.parametro_regla (cod_regla, nombre_parametro, valor_parametro)
            VALUES (?, ?, ?)
            """, codRegla, nombreParametro, valor);
    }

    /**
     * RN-04: salidas de una fecha y ruta que caen fuera de la ventana operativa
     * y por eso no tienen prediccion. Se informan para que el coordinador no
     * crea que no existen.
     */
    public List<SalidaFueraDeVentana> fueraDeVentana(LocalDate fecha, String ruta) {
        return jdbc.query("""
            SELECT DISTINCT to_char(h.hora_salida_programada, 'HH24:MI') AS hora, s.cod_servicio
              FROM cds.hecho_salida_tramo h
              JOIN cds.dim_tiempo         t  ON t.id_fecha    = h.id_fecha
              JOIN cds.dim_franja_horaria f  ON f.id_franja   = h.id_franja
              JOIN cds.dim_ruta           r  ON r.id_ruta     = h.id_ruta
              JOIN cds.dim_servicio       s  ON s.id_servicio = h.id_servicio
             WHERE t.fecha = ? AND r.cod_ruta = ? AND NOT f.en_ventana_operativa
             ORDER BY 1, 2
            """,
            (rs, fila) -> new SalidaFueraDeVentana(rs.getString("hora"), rs.getString("cod_servicio")),
            java.sql.Date.valueOf(fecha), ruta);
    }

    private static LocalDateTime aFechaHora(Timestamp valor) {
        return valor == null ? null : valor.toLocalDateTime();
    }

    public record EstadoDatos(LocalDateTime ultimaCarga,
                              String estadoUltimaCarga,
                              LocalDate datosDefinitivosHasta,
                              LocalDateTime ultimaPrediccion,
                              String modeloEnProduccion) { }

    public record Umbral(long id,
                         String codRegla,
                         String nombreParametro,
                         BigDecimal valor,
                         LocalDateTime vigenteDesde,
                         LocalDateTime vigenteHasta) { }

    public record SalidaFueraDeVentana(String hora, String servicio) { }
}
