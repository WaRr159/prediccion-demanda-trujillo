package pe.cruzdelsur.prediccion.operacion;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDate;
import java.util.List;
import java.util.Map;

/**
 * Bandeja de alertas, formulario de decision y panel de seguimiento.
 *
 * Quien puede llamar a que esta en ConfiguracionSeguridad: /api/decisiones solo
 * admite el perfil de coordinador de ruta. Esa es la primera barrera; la
 * segunda es el disparador de RNF-03 en la base, que vuelve a comprobarlo.
 */
@RestController
@RequestMapping("/api")
public class OperacionControlador {

    private final OperacionRepositorio repositorio;

    public OperacionControlador(OperacionRepositorio repositorio) {
        this.repositorio = repositorio;
    }

    @GetMapping("/alertas")
    public List<OperacionRepositorio.Alerta> alertas(
            @RequestParam(required = false) String tipo,
            @RequestParam(required = false) String estado,
            @RequestParam(required = false)
            @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate fecha) {
        return repositorio.alertas(tipo, estado, fecha);
    }

    @GetMapping("/alertas/fechas")
    public List<LocalDate> fechasConAlertas() {
        return repositorio.fechasConAlertas();
    }

    /**
     * Las tres clasificaciones admitidas son las de RF-25 y las mismas que
     * acepta la restriccion CHECK de cds.decision. Se validan aqui tambien para
     * rechazar el error antes de ocupar una conexion a la base.
     */
    public record PeticionDecision(
            @NotBlank @Pattern(regexp = "aceptada|ajustada|descartada") String clasificacion,
            @Size(max = 500) String comentario) { }

    @PostMapping("/decisiones/{idRecomendacion}")
    public ResponseEntity<Map<String, String>> registrarDecision(
            @PathVariable long idRecomendacion,
            @Valid @RequestBody PeticionDecision peticion,
            Authentication autenticacion) {

        repositorio.registrarDecision(idRecomendacion, autenticacion.getName(),
                                      peticion.clasificacion(), peticion.comentario());

        return ResponseEntity.status(HttpStatus.CREATED)
                             .body(Map.of("mensaje", "Decisión registrada"));
    }

    @GetMapping("/seguimiento/predicho-vs-real")
    public List<OperacionRepositorio.PredichoVsReal> predichoVsReal() {
        return repositorio.predichoVsReal();
    }

    @GetMapping("/seguimiento/adopcion")
    public List<OperacionRepositorio.Adopcion> adopcion() {
        return repositorio.adopcionSemanal();
    }
}
