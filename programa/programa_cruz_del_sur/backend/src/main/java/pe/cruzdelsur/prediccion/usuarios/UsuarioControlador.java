package pe.cruzdelsur.prediccion.usuarios;

import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Pattern;
import jakarta.validation.constraints.Size;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.Authentication;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.web.bind.annotation.*;
import pe.cruzdelsur.prediccion.SolicitudInvalida;
import pe.cruzdelsur.prediccion.seguridad.Perfil;

import java.util.Arrays;
import java.util.List;
import java.util.Map;

/**
 * Administracion de usuarios y perfiles (RF-33): gerencia de operaciones y
 * responsable de datos e IA (decision del equipo, 09/10/2026). La regla de
 * acceso esta en ConfiguracionSeguridad sobre /api/usuarios/**.
 *
 * No hay baja: se desactiva. Un administrador no puede desactivarse ni cambiarse
 * el perfil a si mismo, para que nadie se quede sin acceso por error.
 */
@RestController
@RequestMapping("/api/usuarios")
public class UsuarioControlador {

    /** Requisito minimo de contrasena. No lo fija el SRS: es una decision del equipo. */
    static final int LARGO_MINIMO_CONTRASENA = 8;

    private final UsuarioRepositorio repositorio;
    private final PasswordEncoder codificador;

    public UsuarioControlador(UsuarioRepositorio repositorio, PasswordEncoder codificador) {
        this.repositorio = repositorio;
        this.codificador = codificador;
    }

    @GetMapping
    public List<UsuarioRepositorio.Usuario> todos() {
        return repositorio.todos();
    }

    @GetMapping("/perfiles")
    public List<String> perfiles() {
        return Arrays.stream(Perfil.values()).map(Perfil::nombreEnBaseDeDatos).toList();
    }

    public record NuevoUsuario(
            @NotBlank @Pattern(regexp = "[a-z0-9._]{3,30}",
                message = "solo minúsculas, números, punto y guion bajo (3 a 30 caracteres)") String usuario,
            @NotBlank @Size(max = 100) String nombreCompleto,
            @NotBlank String perfil,
            @NotBlank @Size(min = LARGO_MINIMO_CONTRASENA, max = 72,
                message = "debe tener entre 8 y 72 caracteres") String contrasenaInicial) { }

    @PostMapping
    public ResponseEntity<Map<String, String>> crear(@Valid @RequestBody NuevoUsuario nuevo) {
        validarPerfil(nuevo.perfil());
        if (repositorio.existe(nuevo.usuario())) {
            throw new SolicitudInvalida("Ya existe un usuario con ese nombre de acceso.");
        }
        repositorio.crear(nuevo.usuario(), nuevo.nombreCompleto().trim(), nuevo.perfil(),
                          codificador.encode(nuevo.contrasenaInicial()));
        return ResponseEntity.status(HttpStatus.CREATED)
            .body(Map.of("mensaje", "Usuario creado. Deberá cambiar la contraseña al ingresar."));
    }

    public record CambioUsuario(@NotBlank @Size(max = 100) String nombreCompleto,
                                @NotBlank String perfil,
                                @NotNull Boolean activo) { }

    @PutMapping("/{usuario}")
    public Map<String, String> actualizar(@PathVariable String usuario,
                                          @Valid @RequestBody CambioUsuario cambio,
                                          Authentication quien) {
        validarPerfil(cambio.perfil());
        if (usuario.equals(quien.getName())) {
            UsuarioRepositorio.Usuario yo = repositorio.todos().stream()
                .filter(u -> u.usuario().equals(usuario)).findFirst().orElseThrow();
            if (!cambio.activo()) {
                throw new SolicitudInvalida("No puede desactivar su propia cuenta.");
            }
            if (!yo.perfil().equals(cambio.perfil())) {
                throw new SolicitudInvalida("No puede cambiar su propio perfil.");
            }
        }
        if (repositorio.actualizar(usuario, cambio.nombreCompleto().trim(), cambio.perfil(), cambio.activo()) == 0) {
            throw new SolicitudInvalida("El usuario no existe.");
        }
        return Map.of("mensaje", "Usuario actualizado.");
    }

    public record Restablecimiento(
            @NotBlank @Size(min = LARGO_MINIMO_CONTRASENA, max = 72,
                message = "debe tener entre 8 y 72 caracteres") String contrasenaNueva) { }

    /** El administrador asigna una contrasena temporal; el usuario debera cambiarla. */
    @PostMapping("/{usuario}/contrasena")
    public Map<String, String> restablecer(@PathVariable String usuario,
                                           @Valid @RequestBody Restablecimiento r) {
        if (!repositorio.existe(usuario)) {
            throw new SolicitudInvalida("El usuario no existe.");
        }
        repositorio.guardarContrasena(usuario, codificador.encode(r.contrasenaNueva()), true);
        return Map.of("mensaje", "Contraseña restablecida. El usuario deberá cambiarla al ingresar.");
    }

    private void validarPerfil(String perfil) {
        try {
            Perfil.desdeBaseDeDatos(perfil);
        } catch (IllegalStateException e) {
            throw new SolicitudInvalida("El perfil no es uno de los cuatro definidos en el SRS.");
        }
    }
}
