package pe.cruzdelsur.prediccion.administracion;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

/**
 * Panel de administracion. Todo cuelga de /api/admin, que ConfiguracionSeguridad
 * reserva al perfil de responsable de datos e IA.
 */
@RestController
@RequestMapping("/api/admin")
public class AdministracionControlador {

    private final AdministracionRepositorio repositorio;
    private final ReentrenamientoServicio reentrenamiento;

    public AdministracionControlador(AdministracionRepositorio repositorio,
                                     ReentrenamientoServicio reentrenamiento) {
        this.repositorio = repositorio;
        this.reentrenamiento = reentrenamiento;
    }

    /** RF-18: estado del ultimo reentrenamiento a pedido. */
    @GetMapping("/reentrenamiento")
    public ReentrenamientoServicio.Estado estadoReentrenamiento() {
        return reentrenamiento.estado();
    }

    /** RF-18: lanza el proceso por lotes de entrenamiento y prediccion. */
    @org.springframework.web.bind.annotation.PostMapping("/reentrenamiento")
    public org.springframework.http.ResponseEntity<java.util.Map<String, String>> reentrenar(
            org.springframework.security.core.Authentication quien) {
        reentrenamiento.iniciar(quien.getName());
        return org.springframework.http.ResponseEntity.accepted()
            .body(java.util.Map.of("mensaje", "Reentrenamiento iniciado. Puede tardar unos minutos."));
    }

    @GetMapping("/cargas")
    public List<AdministracionRepositorio.Carga> cargas() {
        return repositorio.cargas();
    }

    @GetMapping("/monitoreo")
    public List<AdministracionRepositorio.Monitoreo> monitoreo() {
        return repositorio.monitoreo();
    }

    @GetMapping("/modelos")
    public List<AdministracionRepositorio.Modelo> modelos() {
        return repositorio.comparativo();
    }
}
