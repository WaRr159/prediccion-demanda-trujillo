package pe.cruzdelsur.prediccion.seguridad;

import jakarta.servlet.http.HttpServletRequest;
import jakarta.servlet.http.HttpSession;
import jakarta.validation.Valid;
import jakarta.validation.constraints.NotBlank;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.authentication.AuthenticationManager;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.AuthenticationException;
import org.springframework.security.core.context.SecurityContext;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.security.web.context.HttpSessionSecurityContextRepository;
import org.springframework.web.bind.annotation.*;

import java.util.Map;

/** Inicio y cierre de sesion del tablero. */
@RestController
@RequestMapping("/api/auth")
public class AutenticacionControlador {

    private final AuthenticationManager gestor;
    private final UsuarioServicio usuarios;
    private final pe.cruzdelsur.prediccion.usuarios.UsuarioRepositorio usuariosRepositorio;
    private final org.springframework.security.crypto.password.PasswordEncoder codificador;

    public AutenticacionControlador(AuthenticationManager gestor, UsuarioServicio usuarios,
                                    pe.cruzdelsur.prediccion.usuarios.UsuarioRepositorio usuariosRepositorio,
                                    org.springframework.security.crypto.password.PasswordEncoder codificador) {
        this.gestor = gestor;
        this.usuarios = usuarios;
        this.usuariosRepositorio = usuariosRepositorio;
        this.codificador = codificador;
    }

    public record PeticionLogin(@NotBlank String usuario, @NotBlank String contrasena) { }

    @PostMapping("/login")
    public ResponseEntity<?> login(@Valid @RequestBody PeticionLogin peticion, HttpServletRequest http) {
        try {
            Authentication autenticacion = gestor.authenticate(
                new UsernamePasswordAuthenticationToken(peticion.usuario(), peticion.contrasena()));

            // Guardar el contexto en la sesion para que las peticiones
            // siguientes lleguen autenticadas con la cookie.
            SecurityContext contexto = SecurityContextHolder.createEmptyContext();
            contexto.setAuthentication(autenticacion);
            SecurityContextHolder.setContext(contexto);
            http.getSession(true).setAttribute(
                HttpSessionSecurityContextRepository.SPRING_SECURITY_CONTEXT_KEY, contexto);

            return ResponseEntity.ok(usuarios.datosDe(autenticacion.getName()));

        } catch (AuthenticationException e) {
            // Un solo mensaje para usuario inexistente y contrasena incorrecta.
            return ResponseEntity.status(HttpStatus.UNAUTHORIZED)
                                 .body(Map.of("mensaje", "Usuario o contrasena incorrectos"));
        }
    }

    @GetMapping("/yo")
    public UsuarioServicio.DatosUsuario yo(Authentication autenticacion) {
        return usuarios.datosDe(autenticacion.getName());
    }

    public record CambioContrasena(
            @NotBlank String contrasenaActual,
            @NotBlank @jakarta.validation.constraints.Size(min = 8, max = 72,
                message = "debe tener entre 8 y 72 caracteres") String contrasenaNueva) { }

    /**
     * El propio usuario cambia su contrasena (RF-33). Se exige la actual: una
     * sesion abierta en un equipo ajeno no basta para cambiarla.
     */
    @PostMapping("/contrasena")
    public ResponseEntity<Map<String, String>> cambiarContrasena(
            @Valid @RequestBody CambioContrasena cambio, Authentication autenticacion) {
        try {
            gestor.authenticate(new UsernamePasswordAuthenticationToken(
                autenticacion.getName(), cambio.contrasenaActual()));
        } catch (AuthenticationException e) {
            return ResponseEntity.badRequest().body(Map.of("mensaje", "La contraseña actual no es correcta."));
        }
        if (cambio.contrasenaActual().equals(cambio.contrasenaNueva())) {
            return ResponseEntity.badRequest()
                .body(Map.of("mensaje", "La contraseña nueva debe ser distinta de la actual."));
        }
        usuariosRepositorio.guardarContrasena(autenticacion.getName(),
            codificador.encode(cambio.contrasenaNueva()), false);
        return ResponseEntity.ok(Map.of("mensaje", "Contraseña actualizada."));
    }

    @PostMapping("/logout")
    public ResponseEntity<Void> logout(HttpServletRequest http) {
        HttpSession sesion = http.getSession(false);
        if (sesion != null) {
            sesion.invalidate();
        }
        SecurityContextHolder.clearContext();
        return ResponseEntity.noContent().build();
    }
}
