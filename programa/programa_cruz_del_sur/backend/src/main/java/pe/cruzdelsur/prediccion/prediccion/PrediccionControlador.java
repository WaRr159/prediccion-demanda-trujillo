package pe.cruzdelsur.prediccion.prediccion;

import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.web.bind.annotation.*;

import java.time.LocalDate;
import java.util.List;
import java.util.Map;

/**
 * Pantalla de predicciones y panel de explicacion (SRS 9.1, RF-21).
 *
 * Toda respuesta incluye el momento en que se genero la prediccion y la version
 * del modelo, porque RNF-10 exige que cada pantalla muestre la antiguedad del
 * dato, y RNF-08 que cada prediccion sea reproducible.
 */
@RestController
@RequestMapping("/api")
public class PrediccionControlador {

    private final PrediccionRepositorio repositorio;

    public PrediccionControlador(PrediccionRepositorio repositorio) {
        this.repositorio = repositorio;
    }

    @GetMapping("/salud")
    public Map<String, String> salud() {
        return Map.of("estado", "activo");
    }

    @GetMapping("/rutas")
    public List<PrediccionRepositorio.Ruta> rutas() {
        return repositorio.rutas();
    }

    @GetMapping("/predicciones/rango")
    public PrediccionRepositorio.Rango rango() {
        return repositorio.rango();
    }

    @GetMapping("/predicciones")
    public List<PrediccionRepositorio.Prediccion> predicciones(
            @RequestParam(required = false) @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate fecha,
            @RequestParam(required = false) String ruta) {
        return repositorio.buscar(fecha, ruta);
    }

    @GetMapping("/ventas-anticipadas")
    public List<PrediccionRepositorio.VentaAnticipada> ventasAnticipadas() {
        return repositorio.ventasAnticipadas();
    }

    @GetMapping("/pasajeros-por-hora/fechas")
    public List<LocalDate> fechasPasajerosPorHora() {
        return repositorio.fechasPasajerosPorHora();
    }

    @GetMapping("/pasajeros-por-hora")
    public List<PrediccionRepositorio.PasajerosPorHora> pasajerosPorHora(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate fecha) {
        return repositorio.pasajerosPorHora(fecha);
    }

    @GetMapping("/predicciones/{idPrediccion}/factores")
    public List<PrediccionRepositorio.Factor> factores(@PathVariable long idPrediccion) {
        return repositorio.factoresDe(idPrediccion);
    }
}
