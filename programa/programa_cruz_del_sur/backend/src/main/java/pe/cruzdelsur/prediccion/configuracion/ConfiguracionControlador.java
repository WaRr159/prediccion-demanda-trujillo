package pe.cruzdelsur.prediccion.configuracion;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import org.springframework.format.annotation.DateTimeFormat;
import org.springframework.web.bind.annotation.*;
import pe.cruzdelsur.prediccion.SolicitudInvalida;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;

/**
 * Estado de los datos (RF-25), umbrales (RF-22) y salidas fuera de ventana (RN-04).
 *
 * Leer los umbrales lo puede cualquier perfil; cambiarlos, solo gerencia de
 * operaciones y responsable de datos e IA (decision del equipo, 09/10/2026).
 * La regla esta en ConfiguracionSeguridad.
 */
@RestController
@RequestMapping("/api")
public class ConfiguracionControlador {

    /**
     * Umbrales que se pueden cambiar desde el tablero, con el rango que tiene
     * sentido para cada uno. Los rangos no salen del SRS: solo evitan valores que
     * contradicen la propia regla (una "alta demanda" por debajo del promedio, un
     * porcentaje sobre 100). Quedan fuera:
     *  - RN-10: tambien lo fija una restriccion CHECK de la base.
     *  - RN-12: cambia que rutas entran al modelo.
     *  - RN-08: la marca de demanda censurada se guarda en cada salida al cargarla.
     *    Cambiar el umbral deja esas marcas incoherentes hasta la siguiente carga
     *    (lo detecta la prueba 17 de 07_verificacion.sql). Se cambia por SQL y
     *    seguido de una recarga.
     */
    private static final Map<String, Rango> EDITABLES = Map.of(
        "RN-06|umbral_baja_demanda_pct", new Rango(new BigDecimal("1"), new BigDecimal("99"),
            "La ocupación de baja demanda debe estar entre 1 y 99 %."),
        "RN-07|umbral_alta_demanda_pct", new Rango(new BigDecimal("101"), new BigDecimal("500"),
            "La alta demanda debe superar el promedio histórico: entre 101 y 500 %."),
        "MON|umbral_deriva", new Rango(new BigDecimal("1.01"), new BigDecimal("10"),
            "El umbral de deriva debe ser mayor que 1 (error observado peor que el de validación) y como máximo 10."));

    private record Rango(BigDecimal min, BigDecimal max, String mensaje) { }

    private final ConfiguracionRepositorio repositorio;

    public ConfiguracionControlador(ConfiguracionRepositorio repositorio) {
        this.repositorio = repositorio;
    }

    @GetMapping("/estado")
    public ConfiguracionRepositorio.EstadoDatos estado() {
        return repositorio.estado();
    }

    @GetMapping("/predicciones/fuera-de-ventana")
    public List<ConfiguracionRepositorio.SalidaFueraDeVentana> fueraDeVentana(
            @RequestParam @DateTimeFormat(iso = DateTimeFormat.ISO.DATE) LocalDate fecha,
            @RequestParam String ruta) {
        return repositorio.fueraDeVentana(fecha, ruta);
    }

    public record UmbralConEdicion(ConfiguracionRepositorio.Umbral umbral, boolean editable) { }

    @GetMapping("/umbrales")
    public List<UmbralConEdicion> umbrales() {
        return repositorio.umbrales().stream()
            .map(u -> new UmbralConEdicion(u,
                u.vigenteHasta() == null && EDITABLES.containsKey(u.codRegla() + "|" + u.nombreParametro())))
            .toList();
    }

    public record CambioUmbral(@NotBlank String codRegla,
                               @NotBlank String nombreParametro,
                               @NotNull BigDecimal valor) { }

    @PutMapping("/umbrales")
    public Map<String, String> cambiar(@Valid @RequestBody CambioUmbral cambio) {
        Rango rango = EDITABLES.get(cambio.codRegla() + "|" + cambio.nombreParametro());
        if (rango == null) {
            throw new SolicitudInvalida("Ese parámetro no se puede cambiar desde el tablero.");
        }
        if (cambio.valor().compareTo(rango.min()) < 0 || cambio.valor().compareTo(rango.max()) > 0) {
            throw new SolicitudInvalida(rango.mensaje());
        }
        BigDecimal actual = repositorio.valorVigente(cambio.codRegla(), cambio.nombreParametro());
        if (actual != null && actual.compareTo(cambio.valor()) == 0) {
            throw new SolicitudInvalida("El valor es igual al vigente: no hay nada que cambiar.");
        }
        repositorio.cambiarUmbral(cambio.codRegla(), cambio.nombreParametro(), cambio.valor());
        return Map.of("mensaje", "Umbral actualizado. Se aplica a las alertas que se generen desde ahora.");
    }
}
