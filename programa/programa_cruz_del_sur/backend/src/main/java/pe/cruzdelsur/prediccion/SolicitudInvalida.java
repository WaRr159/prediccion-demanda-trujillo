package pe.cruzdelsur.prediccion;

/**
 * Peticion que no tiene sentido antes de llegar a la base (por ejemplo, un umbral
 * de baja demanda de 150 %). ManejadorDeErrores la devuelve como 400 con su mensaje.
 *
 * No sustituye a las reglas del motor: solo filtra lo que el motor no puede saber.
 */
public class SolicitudInvalida extends RuntimeException {
    public SolicitudInvalida(String mensaje) {
        super(mensaje);
    }
}
