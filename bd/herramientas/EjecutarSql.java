import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.sql.*;
import java.util.stream.Collectors;

/**
 * Sustituto minimo de psql para cuando Windows (Smart App Control) bloquea psql.exe.
 * Usa el driver JDBC que Maven ya descargo para el backend.
 *
 * Uso (PowerShell):
 *   $env:PGPASSWORD = '<clave>'
 *   java -cp "$env:USERPROFILE\.m2\repository\org\postgresql\postgresql\42.7.4\postgresql-42.7.4.jar" `
 *        EjecutarSql.java postgres cruzdelsur -f ..\bd_cruz_del_sur\15_parche_modelado.sql
 *   ... EjecutarSql.java postgres cruzdelsur -c "SELECT current_user"
 *
 * Las lineas que empiezan con '\' (meta-comandos de psql como \echo) se omiten.
 * Los RAISE NOTICE del servidor se imprimen como "NOTICE: ...".
 */
public class EjecutarSql {
    public static void main(String[] a) throws Exception {
        if (a.length < 4) {
            System.err.println("Uso: EjecutarSql <usuario> <base> (-c \"sql\" | -f archivo.sql)");
            System.exit(2);
        }
        String sql = a[2].equals("-f")
            ? Files.readAllLines(Path.of(a[3]), StandardCharsets.UTF_8).stream()
                   .filter(l -> !l.stripLeading().startsWith("\\"))
                   .collect(Collectors.joining("\n"))
            : a[3];
        String host = System.getenv().getOrDefault("CDS_PGHOST", "localhost");
        String puerto = System.getenv().getOrDefault("CDS_PGPORT", "5432");
        String url = "jdbc:postgresql://" + host + ":" + puerto + "/" + a[1];
        try (Connection c = DriverManager.getConnection(url, a[0], System.getenv("PGPASSWORD"));
             Statement s = c.createStatement()) {
            boolean hayResultado = s.execute(sql);
            while (true) {
                for (SQLWarning w = s.getWarnings(); w != null; w = w.getNextWarning()) {
                    System.out.println("NOTICE: " + w.getMessage());
                }
                s.clearWarnings();
                if (hayResultado) {
                    imprimir(s.getResultSet());
                } else if (s.getUpdateCount() == -1) {
                    break;
                }
                hayResultado = s.getMoreResults();
            }
            System.out.println("OK");
        } catch (SQLException e) {
            System.out.println("ERROR: " + e.getMessage());
            System.exit(1);
        }
    }

    private static void imprimir(ResultSet rs) throws SQLException {
        ResultSetMetaData md = rs.getMetaData();
        StringBuilder cab = new StringBuilder();
        for (int i = 1; i <= md.getColumnCount(); i++) cab.append(i > 1 ? " | " : "").append(md.getColumnLabel(i));
        System.out.println(cab);
        while (rs.next()) {
            StringBuilder f = new StringBuilder();
            for (int i = 1; i <= md.getColumnCount(); i++) f.append(i > 1 ? " | " : "").append(rs.getString(i));
            System.out.println(f);
        }
        System.out.println();
    }
}
