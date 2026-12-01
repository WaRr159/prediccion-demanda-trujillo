package pe.cruzdelsur.prediccion.cobertura;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

/**
 * Vista «Capacidad y cobertura». Todo cuelga de /api/cobertura, que
 * ConfiguracionSeguridad reserva a jefatura, gerencia y responsable de datos.
 * El coordinador de ruta no la usa: ya ve el aviso de RN-12 en Predicciones.
 */
@RestController
@RequestMapping("/api/cobertura")
public class CoberturaControlador {

    private final CoberturaRepositorio repositorio;

    public CoberturaControlador(CoberturaRepositorio repositorio) {
        this.repositorio = repositorio;
    }

    @GetMapping("/censura")
    public List<CoberturaRepositorio.Censura> censura() {
        return repositorio.censura();
    }

    @GetMapping("/rutas")
    public List<CoberturaRepositorio.CoberturaRuta> rutas() {
        return repositorio.rutas();
    }
}
