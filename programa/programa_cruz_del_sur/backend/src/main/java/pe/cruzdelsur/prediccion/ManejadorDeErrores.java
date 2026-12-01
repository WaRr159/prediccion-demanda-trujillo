package pe.cruzdelsur.prediccion;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.dao.DataAccessException;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;

import java.util.LinkedHashMap;
import java.util.Map;

/**
 * Traduce los errores de la base de datos a respuestas HTTP.
 *
 * ESTO ES CENTRAL EN ESTE PROYECTO. Las reglas de negocio no estan en el codigo
 * Java: estan en el motor, como restricciones CHECK, claves unicas y
 * disparadores en PL/pgSQL. Cuando una operacion viola una regla, el motor la
 * rechaza y la API debe devolver un 422 ("se entendio la peticion pero viola una
 * regla"), nunca un 500 generico.
 *
 * Hay dos clases de mensaje y se tratan distinto:
 *
 *  1. Los de los DISPARADORES ya estan escritos para la persona que los va a
 *     leer, por ejemplo "RN-12: la ruta TRU-CHY no es elegible (menos de 24
 *     meses de historial)". Se devuelven tal cual.
 *
 *  2. Los de las RESTRICCIONES DECLARATIVAS los escribe PostgreSQL, y dicen
 *     cosas como 'duplicate key value violates unique constraint
 *     "decision_id_recomendacion_key"'. Eso no se le muestra a un coordinador
 *     de ruta. Por eso el mapa de abajo traduce las restricciones que un
 *     usuario puede alcanzar desde el tablero.
 *
 * Una restriccion que no este en el mapa cae en un mensaje generico: se
 * registra en el log con su nombre para poder agregarla despues.
 */
@RestControllerAdvice
public class ManejadorDeErrores {

    private static final Logger log = LoggerFactory.getLogger(ManejadorDeErrores.class);

    /**
     * Restricciones que un usuario puede alcanzar desde el tablero, con el
     * mensaje que debe leer. Entre parentesis queda la regla de origen para que
     * el soporte pueda rastrearla.
     */
    private static final Map<String, String> MENSAJES = new LinkedHashMap<>();
    static {
        MENSAJES.put("decision_id_recomendacion_key",
            "Esta recomendación ya tiene una decisión registrada. "
            + "Solo se admite una decisión por recomendación (IR-4).");
        MENSAJES.put("ck_decision_clasif",
            "La decisión debe ser aceptada, ajustada o descartada.");
        MENSAJES.put("uq_salida_fisica",
            "Ya existe un registro para esa misma salida física: "
            + "misma fecha, hora, servicio y tramo (RN-09).");
        MENSAJES.put("ck_modelo_rn11",
            "Un modelo no puede pasar a producción sin superar al baseline (RN-11).");
        MENSAJES.put("ck_pred_ic",
            "El intervalo de confianza está invertido: el límite inferior supera al superior.");
        MENSAJES.put("ck_pred_ic_cont",
            "La demanda predicha debe quedar dentro de su intervalo de confianza.");
        MENSAJES.put("ck_usuario_perfil",
            "El perfil indicado no es uno de los cuatro definidos para el sistema.");
        MENSAJES.put("ck_alerta_tipo",
            "El tipo de alerta no es uno de los tres previstos.");
        MENSAJES.put("dim_usuario_usuario_acceso_key",
            "Ya existe un usuario con ese nombre de acceso.");
        MENSAJES.put("ck_param_vigencia",
            "La vigencia del umbral es inválida: el fin debe ser posterior al inicio.");
    }

    @ExceptionHandler(SolicitudInvalida.class)
    public ResponseEntity<Map<String, String>> solicitudInvalida(SolicitudInvalida e) {
        return ResponseEntity.badRequest().body(Map.of("mensaje", e.getMessage()));
    }

    /** Errores de @Valid: se devuelve el primero, en el mismo formato que el resto de la API. */
    @ExceptionHandler(org.springframework.web.bind.MethodArgumentNotValidException.class)
    public ResponseEntity<Map<String, String>> datosInvalidos(
            org.springframework.web.bind.MethodArgumentNotValidException e) {
        String mensaje = e.getBindingResult().getFieldErrors().stream()
            .findFirst()
            .map(f -> "Campo «" + f.getField() + "»: " + f.getDefaultMessage())
            .orElse("Los datos enviados no son válidos.");
        return ResponseEntity.badRequest().body(Map.of("mensaje", mensaje));
    }

    @ExceptionHandler(DataAccessException.class)
    public ResponseEntity<Map<String, String>> errorDeBaseDeDatos(DataAccessException e) {
        String mensaje = e.getMostSpecificCause().getMessage();

        // 1. Mensaje de un disparador: ya viene escrito para el usuario.
        if (mensaje != null && (mensaje.contains("RN-") || mensaje.contains("RNF-"))) {
            log.info("Regla de negocio aplicada por el motor: {}", primeraLinea(mensaje));
            return ResponseEntity.unprocessableEntity()
                                 .body(Map.of("mensaje", primeraLinea(mensaje)));
        }

        // 2. Restriccion declarativa: se traduce por el nombre de la restriccion.
        if (mensaje != null) {
            for (Map.Entry<String, String> entrada : MENSAJES.entrySet()) {
                if (mensaje.contains(entrada.getKey())) {
                    log.info("Restricción aplicada por el motor: {}", entrada.getKey());
                    return ResponseEntity.unprocessableEntity()
                                         .body(Map.of("mensaje", entrada.getValue()));
                }
            }
        }

        // 3. Restriccion no prevista: no se expone el texto interno, pero queda
        //    en el log con su nombre para poder agregarla al mapa.
        if (esRestriccion(mensaje)) {
            log.warn("Restricción sin mensaje asignado. Agregar a MENSAJES: {}", mensaje);
            return ResponseEntity.unprocessableEntity()
                                 .body(Map.of("mensaje",
                                     "La operación no cumple una regla del sistema y fue rechazada."));
        }

        log.error("Error de base de datos no previsto", e);
        return ResponseEntity.status(HttpStatus.INTERNAL_SERVER_ERROR)
                             .body(Map.of("mensaje", "Error al consultar la base de datos"));
    }

    /** Textos con los que PostgreSQL anuncia una restriccion, en ingles y espanol. */
    private boolean esRestriccion(String mensaje) {
        if (mensaje == null) {
            return false;
        }
        return mensaje.contains("viola la restricci")
            || mensaje.contains("llave duplicada")
            || mensaje.contains("violates check constraint")
            || mensaje.contains("violates unique constraint")
            || mensaje.contains("violates foreign key constraint");
    }

    /**
     * PostgreSQL agrega DETAIL y CONTEXT en lineas siguientes, y antepone
     * "ERROR:" a la primera; nada de eso le sirve al usuario del tablero.
     */
    private String primeraLinea(String mensaje) {
        int corte = mensaje.indexOf('\n');
        String linea = corte < 0 ? mensaje : mensaje.substring(0, corte);
        return linea.replaceFirst("^ERROR:\\s*", "");
    }
}
