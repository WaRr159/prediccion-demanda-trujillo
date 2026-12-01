package pe.cruzdelsur.prediccion.administracion;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;
import pe.cruzdelsur.prediccion.SolicitudInvalida;

import java.io.BufferedReader;
import java.io.File;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.time.LocalDateTime;
import java.util.ArrayDeque;
import java.util.Arrays;
import java.util.Deque;
import java.util.List;

/**
 * Reentrenamiento a pedido (RF-18) desde el panel de administracion.
 *
 * El modelo NO corre dentro de la API: el Diseno Arquitectonico define el
 * subsistema analitico como un proceso por lotes desacoplado (RNF-04). Esta
 * clase solo lanza ese proceso (entrenar_y_predecir.py) como programa aparte y
 * guarda sus ultimas lineas para mostrarlas. Hay una sola ejecucion a la vez.
 *
 * Se configura con variables de entorno (application.yml). Sin ellas el boton
 * responde que el reentrenamiento no esta configurado en este equipo.
 */
@Service
public class ReentrenamientoServicio {

    private static final Logger log = LoggerFactory.getLogger(ReentrenamientoServicio.class);
    private static final int LINEAS_GUARDADAS = 40;

    private final String directorio;
    private final String comando;
    private final String clavePipeline;
    private final String dbHost;
    private final String dbPort;
    private final String dbName;

    private final Deque<String> salida = new ArrayDeque<>();
    private volatile boolean enCurso;
    private volatile LocalDateTime inicio;
    private volatile LocalDateTime fin;
    private volatile Integer codigoSalida;
    private volatile String solicitadoPor;

    public ReentrenamientoServicio(@Value("${cds.reentrenamiento.directorio:}") String directorio,
                                   @Value("${cds.reentrenamiento.comando:}") String comando,
                                   @Value("${cds.reentrenamiento.clave-pipeline:}") String clavePipeline,
                                   @Value("${DB_HOST:localhost}") String dbHost,
                                   @Value("${DB_PORT:5432}") String dbPort,
                                   @Value("${DB_NAME:cruzdelsur}") String dbName) {
        this.directorio = directorio;
        this.comando = comando;
        this.clavePipeline = clavePipeline;
        this.dbHost = dbHost;
        this.dbPort = dbPort;
        this.dbName = dbName;
    }

    public boolean configurado() {
        return !directorio.isBlank() && !comando.isBlank() && !clavePipeline.isBlank()
            && new File(directorio).isDirectory();
    }

    public synchronized void iniciar(String usuario) {
        if (!configurado()) {
            throw new SolicitudInvalida("El reentrenamiento no está configurado en este equipo "
                + "(variables CDS_ANALITICA_MODELADO, CDS_REENTRENAR_COMANDO y CDS_PIPELINE_PASSWORD).");
        }
        if (enCurso) {
            throw new SolicitudInvalida("Ya hay un reentrenamiento en curso.");
        }
        enCurso = true;
        inicio = LocalDateTime.now();
        fin = null;
        codigoSalida = null;
        solicitadoPor = usuario;
        synchronized (salida) { salida.clear(); }

        Thread hilo = new Thread(this::ejecutar, "reentrenamiento");
        hilo.setDaemon(true);
        hilo.start();
    }

    private void ejecutar() {
        try {
            ProcessBuilder pb = new ProcessBuilder(Arrays.asList(comando.trim().split("\\s+")))
                .directory(new File(directorio))
                .redirectErrorStream(true);
            pb.environment().put("DB_HOST", dbHost);
            pb.environment().put("DB_PORT", dbPort);
            pb.environment().put("DB_NAME", dbName);
            pb.environment().put("DB_PASSWORD", clavePipeline);
            pb.environment().put("PYTHONIOENCODING", "utf-8");
            log.info("Reentrenamiento solicitado por {}: {}", solicitadoPor, comando);

            Process proceso = pb.start();
            try (BufferedReader lector = new BufferedReader(
                    new InputStreamReader(proceso.getInputStream(), StandardCharsets.UTF_8))) {
                String linea;
                while ((linea = lector.readLine()) != null) {
                    agregar(linea);
                }
            }
            codigoSalida = proceso.waitFor();
        } catch (Exception e) {
            agregar("ERROR: " + e.getMessage());
            codigoSalida = -1;
            log.error("Fallo el reentrenamiento", e);
        } finally {
            fin = LocalDateTime.now();
            enCurso = false;
        }
    }

    private void agregar(String linea) {
        synchronized (salida) {
            salida.addLast(linea);
            while (salida.size() > LINEAS_GUARDADAS) salida.removeFirst();
        }
    }

    public Estado estado() {
        List<String> lineas;
        synchronized (salida) { lineas = List.copyOf(salida); }
        return new Estado(configurado(), enCurso, inicio, fin, codigoSalida, solicitadoPor, lineas);
    }

    public record Estado(boolean configurado,
                         boolean enCurso,
                         LocalDateTime inicio,
                         LocalDateTime fin,
                         Integer codigoSalida,
                         String solicitadoPor,
                         List<String> ultimasLineas) { }
}
