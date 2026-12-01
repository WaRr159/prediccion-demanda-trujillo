package pe.cruzdelsur.prediccion.seguridad;

import jakarta.servlet.http.HttpServletResponse;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.security.authentication.AuthenticationManager;
import org.springframework.security.config.annotation.authentication.configuration.AuthenticationConfiguration;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.annotation.web.configuration.EnableWebSecurity;
import org.springframework.security.config.annotation.web.configurers.AbstractHttpConfigurer;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.web.SecurityFilterChain;

/**
 * Control de acceso basado en roles (RNF-03, RF-32).
 *
 * La autorizacion se resuelve ANTES de llegar a cualquier servicio de dominio,
 * como establece el Diseno Arquitectonico. Se usa sesion con cookie en lugar de
 * token: el tablero y la API se sirven desde el mismo origen durante el piloto,
 * la sesion se invalida del lado del servidor al cerrar sesion y evita tener
 * que manejar la caducidad y renovacion de un token.
 */
@Configuration
@EnableWebSecurity
public class ConfiguracionSeguridad {

    @Bean
    public SecurityFilterChain cadenaDeFiltros(HttpSecurity http) throws Exception {
        http
            // La API no sirve formularios HTML; el navegador no envia la cookie
            // a otro origen porque es SameSite por omision. Si el tablero se
            // despliega en un dominio distinto al de la API, hay que volver a
            // activar CSRF y configurar CORS.
            .csrf(AbstractHttpConfigurer::disable)

            .sessionManagement(s -> s.sessionCreationPolicy(SessionCreationPolicy.IF_REQUIRED))

            .authorizeHttpRequests(rutas -> rutas
                .requestMatchers("/api/auth/login").permitAll()
                .requestMatchers("/api/salud").permitAll()

                // Documentacion de la API (Swagger). Solo desarrollo: antes
                // del piloto conviene desactivarla con springdoc.api-docs.enabled=false.
                .requestMatchers("/swagger", "/swagger/**", "/swagger-ui/**",
                                 "/swagger-ui.html", "/v3/api-docs/**").permitAll()

                // Panel de administracion: estado de cargas, metricas del
                // modelo y versiones. Solo el responsable de datos (SRS 9.1).
                .requestMatchers("/api/admin/**").hasRole(Perfil.DATOS.name())

                // Registrar una decision es potestad del coordinador (RF-25).
                // El disparador de la base lo vuelve a verificar: esto es la
                // primera barrera, no la unica.
                .requestMatchers("/api/decisiones/**").hasRole(Perfil.COORDINADOR.name())

                // Panel de seguimiento: jefatura de agencia y gerencia de
                // operaciones, segun la tabla de interfaces del SRS (9.1).
                .requestMatchers("/api/seguimiento/**")
                    .hasAnyRole(Perfil.JEFATURA.name(), Perfil.GERENCIA.name())

                // Capacidad y cobertura (R-09, R-10): decisiones de capacidad
                // y alcance del modelo. Acordado por el equipo el 9/10/2026.
                .requestMatchers("/api/cobertura/**")
                    .hasAnyRole(Perfil.JEFATURA.name(), Perfil.GERENCIA.name(), Perfil.DATOS.name())

                // RF-22: todos ven los umbrales vigentes; solo gerencia y datos
                // los cambian. RF-33: administrar usuarios, los mismos dos
                // perfiles. Acordado por el equipo el 9/10/2026.
                .requestMatchers(org.springframework.http.HttpMethod.PUT, "/api/umbrales/**")
                    .hasAnyRole(Perfil.GERENCIA.name(), Perfil.DATOS.name())
                .requestMatchers("/api/usuarios/**")
                    .hasAnyRole(Perfil.GERENCIA.name(), Perfil.DATOS.name())

                .anyRequest().authenticated())

            // Sin esto, Spring responde con una redireccion a un formulario de
            // login que no existe. El tablero necesita un 401 limpio.
            .exceptionHandling(e -> e
                .authenticationEntryPoint((peticion, respuesta, ex) ->
                    responder(respuesta, HttpStatus.UNAUTHORIZED, "No autenticado"))
                .accessDeniedHandler((peticion, respuesta, ex) ->
                    responder(respuesta, HttpStatus.FORBIDDEN,
                              "Su perfil no tiene permiso para esta operacion")));

        return http.build();
    }

    private void responder(HttpServletResponse respuesta, HttpStatus estado, String mensaje)
            throws java.io.IOException {
        respuesta.setStatus(estado.value());
        respuesta.setContentType(MediaType.APPLICATION_JSON_VALUE);
        respuesta.setCharacterEncoding("UTF-8");
        respuesta.getWriter().write("{\"mensaje\":\"" + mensaje + "\"}");
    }

    /** BCrypt. Es lo que genera los hashes almacenados en seg.credencial. */
    @Bean
    public PasswordEncoder codificadorDeContrasenas() {
        return new BCryptPasswordEncoder();
    }

    @Bean
    public AuthenticationManager gestorDeAutenticacion(AuthenticationConfiguration config)
            throws Exception {
        return config.getAuthenticationManager();
    }
}
