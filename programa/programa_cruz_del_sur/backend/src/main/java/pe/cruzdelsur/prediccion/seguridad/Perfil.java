package pe.cruzdelsur.prediccion.seguridad;

/**
 * Los cuatro perfiles de usuario definidos en la seccion 3.2 del SRS.
 *
 * La base de datos los guarda con su nombre en texto y una restriccion CHECK
 * que no admite otros valores (ver cds.dim_usuario.perfil, ID-7). Aqui se
 * traducen a un rol de Spring Security, porque un nombre con espacios y
 * mayusculas no sirve como autoridad.
 *
 * Si se agrega un perfil, hay que tocar los dos lados: la lista CHECK de la
 * base y este enumerado. Es deliberado: obliga a que la decision sea explicita.
 */
public enum Perfil {

    COORDINADOR("coordinador de ruta"),
    JEFATURA("jefatura de agencia"),
    DATOS("responsable de datos e IA"),
    GERENCIA("gerencia de operaciones");

    private final String nombreEnBaseDeDatos;

    Perfil(String nombreEnBaseDeDatos) {
        this.nombreEnBaseDeDatos = nombreEnBaseDeDatos;
    }

    public String nombreEnBaseDeDatos() {
        return nombreEnBaseDeDatos;
    }

    /** Autoridad de Spring Security. El prefijo ROLE_ es el que espera hasRole(). */
    public String autoridad() {
        return "ROLE_" + name();
    }

    /**
     * Traduce el texto almacenado en la base. La comparacion ignora mayusculas
     * porque "responsable de datos e IA" lleva mayusculas en la sigla.
     */
    public static Perfil desdeBaseDeDatos(String valor) {
        for (Perfil p : values()) {
            if (p.nombreEnBaseDeDatos.equalsIgnoreCase(valor)) {
                return p;
            }
        }
        throw new IllegalStateException(
            "Perfil desconocido en la base de datos: '" + valor + "'. "
            + "Revisar que la lista CHECK de cds.dim_usuario.perfil y el enumerado Perfil coincidan.");
    }
}
