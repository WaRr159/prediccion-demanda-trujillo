package pe.cruzdelsur.prediccion.usuarios;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;
import org.springframework.transaction.annotation.Transactional;

import java.sql.Timestamp;
import java.time.LocalDateTime;
import java.util.List;

/**
 * Administracion de usuarios y perfiles (RF-33).
 *
 * La identidad y el perfil estan en cds.dim_usuario; el hash en seg.credencial.
 * cds_app puede insertar y actualizar ambas (16_parche_requisitos.sql), pero no
 * borrar: un usuario que deja de operar se desactiva, para conservar la
 * trazabilidad de las decisiones que registro.
 */
@Repository
public class UsuarioRepositorio {

    private final JdbcTemplate jdbc;

    public UsuarioRepositorio(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    public List<Usuario> todos() {
        return jdbc.query("""
            SELECT u.usuario_acceso, u.nombre_completo, u.perfil, u.activo,
                   (v.id_usuario IS NOT NULL) AS tiene_credencial,
                   COALESCE(v.requiere_cambio, TRUE) AS requiere_cambio,
                   (SELECT MAX(d.timestamp_registro) FROM cds.decision d
                     WHERE d.id_usuario = u.id_usuario) AS ultima_decision
              FROM cds.dim_usuario u
              LEFT JOIN seg.v_autenticacion v ON v.id_usuario = u.id_usuario
             ORDER BY u.activo DESC, u.perfil, u.usuario_acceso
            """,
            (rs, fila) -> new Usuario(
                rs.getString("usuario_acceso"),
                rs.getString("nombre_completo"),
                rs.getString("perfil"),
                rs.getBoolean("activo"),
                rs.getBoolean("tiene_credencial"),
                rs.getBoolean("requiere_cambio"),
                aFechaHora(rs.getTimestamp("ultima_decision"))));
    }

    public boolean existe(String usuarioAcceso) {
        Integer n = jdbc.queryForObject(
            "SELECT COUNT(*) FROM cds.dim_usuario WHERE usuario_acceso = ?", Integer.class, usuarioAcceso);
        return n != null && n > 0;
    }

    /** Alta con contrasena inicial: queda marcada para cambio en el primer ingreso. */
    @Transactional
    public void crear(String usuarioAcceso, String nombreCompleto, String perfil, String hash) {
        Integer id = jdbc.queryForObject("""
            INSERT INTO cds.dim_usuario (usuario_acceso, nombre_completo, perfil, activo)
            VALUES (?, ?, ?, TRUE)
            RETURNING id_usuario
            """, Integer.class, usuarioAcceso, nombreCompleto, perfil);
        jdbc.update("""
            INSERT INTO seg.credencial (id_usuario, hash_contrasena, requiere_cambio)
            VALUES (?, ?, TRUE)
            """, id, hash);
    }

    public int actualizar(String usuarioAcceso, String nombreCompleto, String perfil, boolean activo) {
        return jdbc.update("""
            UPDATE cds.dim_usuario SET nombre_completo = ?, perfil = ?, activo = ?
             WHERE usuario_acceso = ?
            """, nombreCompleto, perfil, activo, usuarioAcceso);
    }

    /**
     * Guarda un hash nuevo. requiereCambio=TRUE cuando lo asigna un administrador
     * (el usuario debe cambiarlo); FALSE cuando lo cambia el propio usuario.
     * Si el usuario no tenia credencial, se crea.
     */
    @Transactional
    public void guardarContrasena(String usuarioAcceso, String hash, boolean requiereCambio) {
        Integer id = jdbc.queryForObject(
            "SELECT id_usuario FROM cds.dim_usuario WHERE usuario_acceso = ?", Integer.class, usuarioAcceso);
        int filas = jdbc.update("""
            UPDATE seg.credencial
               SET hash_contrasena = ?, requiere_cambio = ?, fecha_actualizacion = CURRENT_TIMESTAMP
             WHERE id_usuario = ?
            """, hash, requiereCambio, id);
        if (filas == 0) {
            jdbc.update("""
                INSERT INTO seg.credencial (id_usuario, hash_contrasena, requiere_cambio)
                VALUES (?, ?, ?)
                """, id, hash, requiereCambio);
        }
    }

    private static LocalDateTime aFechaHora(Timestamp valor) {
        return valor == null ? null : valor.toLocalDateTime();
    }

    public record Usuario(String usuario,
                          String nombreCompleto,
                          String perfil,
                          boolean activo,
                          boolean tieneCredencial,
                          boolean requiereCambioContrasena,
                          LocalDateTime ultimaDecision) { }
}
