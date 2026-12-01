package pe.cruzdelsur.prediccion.seguridad;

import org.springframework.dao.EmptyResultDataAccessException;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.userdetails.User;
import org.springframework.security.core.userdetails.UserDetails;
import org.springframework.security.core.userdetails.UserDetailsService;
import org.springframework.security.core.userdetails.UsernameNotFoundException;
import org.springframework.stereotype.Service;

import java.util.List;

/**
 * Carga el usuario desde seg.v_autenticacion, la unica fuente de identidad y
 * perfil del sistema (componente C12).
 *
 * El backend se conecta con el usuario de base de datos cds_app, que lee el
 * hash solo a traves de esta vista. Desde 16_parche_requisitos.sql puede ademas
 * escribir hashes nuevos (RF-33: alta, restablecimiento y cambio de contrasena),
 * pero no leer la tabla de credenciales directamente.
 */
@Service
public class UsuarioServicio implements UserDetailsService {

    private static final String CONSULTA = """
        SELECT usuario_acceso, hash_contrasena, perfil, activo
          FROM seg.v_autenticacion
         WHERE usuario_acceso = ?
        """;

    private final JdbcTemplate jdbc;

    public UsuarioServicio(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    @Override
    public UserDetails loadUserByUsername(String usuario) throws UsernameNotFoundException {
        try {
            return jdbc.queryForObject(CONSULTA, (rs, fila) -> {
                Perfil perfil = Perfil.desdeBaseDeDatos(rs.getString("perfil"));
                return User.withUsername(rs.getString("usuario_acceso"))
                           // El hash viene de una columna CHAR(60): se recorta
                           // por si el motor devuelve relleno a la derecha.
                           .password(rs.getString("hash_contrasena").trim())
                           .authorities(List.of(new SimpleGrantedAuthority(perfil.autoridad())))
                           .disabled(!rs.getBoolean("activo"))
                           .build();
            }, usuario);

        } catch (EmptyResultDataAccessException e) {
            // Mismo mensaje exista o no el usuario: no se revela cuales existen.
            throw new UsernameNotFoundException("Credenciales invalidas");
        }
    }

    /** Datos del usuario que el tablero necesita para dibujar su pantalla. */
    public DatosUsuario datosDe(String usuario) {
        return jdbc.queryForObject("""
            SELECT usuario_acceso, nombre_completo, perfil, requiere_cambio
              FROM seg.v_autenticacion
             WHERE usuario_acceso = ?
            """,
            (rs, fila) -> new DatosUsuario(
                rs.getString("usuario_acceso"),
                rs.getString("nombre_completo"),
                rs.getString("perfil"),
                Perfil.desdeBaseDeDatos(rs.getString("perfil")).name(),
                rs.getBoolean("requiere_cambio")),
            usuario);
    }

    public record DatosUsuario(String usuario,
                               String nombreCompleto,
                               String perfil,
                               String rol,
                               boolean requiereCambioContrasena) { }
}
