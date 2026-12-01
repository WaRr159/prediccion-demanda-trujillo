package pe.cruzdelsur.prediccion.seguridad;

import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;

/**
 * Utilidad de linea de comandos para generar el hash de una contrasena.
 *
 * PostgreSQL no genera hashes BCrypt sin la extension pgcrypto, asi que el hash
 * se calcula aqui y se guarda en seg.credencial con un UPDATE.
 *
 * Uso (desde la carpeta backend):
 *
 *     mvn -q compile exec:java \
 *         -Dexec.mainClass=pe.cruzdelsur.prediccion.seguridad.GeneradorDeHash \
 *         -Dexec.args="MiContrasena"
 *
 * Si el complemento exec no esta disponible, se puede ejecutar la clase desde
 * el entorno de desarrollo pasando la contrasena como argumento.
 *
 * No imprime la contrasena, solo el hash.
 */
public final class GeneradorDeHash {

    private GeneradorDeHash() { }

    public static void main(String[] args) {
        if (args.length != 1 || args[0].isBlank()) {
            System.err.println("Uso: GeneradorDeHash <contrasena>");
            System.exit(1);
        }

        String hash = new BCryptPasswordEncoder().encode(args[0]);

        System.out.println(hash);
        System.out.println();
        System.out.println("UPDATE seg.credencial");
        System.out.println("   SET hash_contrasena = '" + hash + "',");
        System.out.println("       requiere_cambio = FALSE,");
        System.out.println("       fecha_actualizacion = CURRENT_TIMESTAMP");
        System.out.println(" WHERE id_usuario = (SELECT id_usuario FROM cds.dim_usuario");
        System.out.println("                      WHERE usuario_acceso = '<usuario>');");
    }
}
