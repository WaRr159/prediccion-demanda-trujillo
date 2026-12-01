package pe.cruzdelsur.prediccion.administracion;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.context.annotation.Configuration;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.scheduling.annotation.EnableScheduling;
import org.springframework.scheduling.annotation.Scheduled;

import java.time.LocalDate;
import java.time.ZoneId;

/**
 * Mantiene la prediccion al dia sin depender de la tarea de Windows (RF-12).
 *
 * Al arrancar el backend y luego cada hora revisa si hay prediccion para hoy
 * y los 7 dias siguientes (RN-10). Si falta, lanza el ciclo diario (el mismo del boton
 * «Reentrenar ahora»), que completa los horarios, carga, monitorea y predice.
 * Asi, abrir el sistema el 18/11 deja listas las predicciones del 19 al 25/11
 * en unos minutos, aunque nadie haya corrido nada.
 *
 * Si el ciclo falla, se reintenta en la siguiente revision (una hora despues),
 * no en bucle.
 */
@Configuration
@EnableScheduling
public class ActualizacionAutomatica {

    private static final Logger log = LoggerFactory.getLogger(ActualizacionAutomatica.class);
    private static final ZoneId LIMA = ZoneId.of("America/Lima");
    private static final int HORIZONTE_DIAS = 7;

    private final JdbcTemplate jdbc;
    private final ReentrenamientoServicio reentrenamiento;

    public ActualizacionAutomatica(JdbcTemplate jdbc, ReentrenamientoServicio reentrenamiento) {
        this.jdbc = jdbc;
        this.reentrenamiento = reentrenamiento;
    }

    @Scheduled(initialDelay = 20_000, fixedDelay = 3_600_000)
    public void revisar() {
        if (!reentrenamiento.configurado() || reentrenamiento.estado().enCurso()) return;
        LocalDate hoy = LocalDate.now(LIMA);
        LocalDate objetivo = hoy.plusDays(HORIZONTE_DIAS);
        // Se exige cada dia, no solo el ultimo: tras varios dias apagado puede
        // haber prediccion del 24 al 30 y faltar la de hoy.
        Integer dias;
        try {
            dias = jdbc.queryForObject("""
                SELECT COUNT(DISTINCT fecha) FROM cds.r01_prediccion_demanda
                 WHERE fecha BETWEEN ? AND ?
                """, Integer.class, java.sql.Date.valueOf(hoy), java.sql.Date.valueOf(objetivo));
        } catch (Exception e) {
            log.warn("No se pudo revisar la vigencia de las predicciones: {}", e.getMessage());
            return;
        }
        if (dias != null && dias >= HORIZONTE_DIAS + 1) return;
        log.info("Hay prediccion para {} de los {} dias de {} a {}: se lanza el ciclo diario.",
                 dias, HORIZONTE_DIAS + 1, hoy, objetivo);
        try {
            reentrenamiento.iniciar("sistema (actualizacion automatica)");
        } catch (RuntimeException e) {
            log.warn("No se pudo lanzar el ciclo diario: {}", e.getMessage());
        }
    }
}
