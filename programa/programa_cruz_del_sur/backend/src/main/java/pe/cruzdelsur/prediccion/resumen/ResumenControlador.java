package pe.cruzdelsur.prediccion.resumen;

import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.time.LocalDate;
import java.time.ZoneId;

/**
 * Pantalla de inicio: como viene la semana (hoy y los 7 dias del horizonte).
 * Disponible para todos los perfiles con sesion.
 */
@RestController
@RequestMapping("/api")
public class ResumenControlador {

    /** El "hoy" del tablero es el de la agencia, no el del servidor. */
    private static final ZoneId LIMA = ZoneId.of("America/Lima");

    private final ResumenRepositorio repositorio;

    public ResumenControlador(ResumenRepositorio repositorio) {
        this.repositorio = repositorio;
    }

    @GetMapping("/resumen")
    public ResumenRepositorio.Resumen resumen(
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate hoy) {
        return repositorio.resumen(hoy != null ? hoy : LocalDate.now(LIMA));
    }
}
