package pe.cruzdelsur.prediccion;

import io.swagger.v3.oas.models.OpenAPI;
import io.swagger.v3.oas.models.info.Info;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

/**
 * Datos de cabecera de la documentacion Swagger (http://localhost:8080/swagger).
 *
 * La API usa sesion con cookie: en Swagger primero se ejecuta
 * POST /api/auth/login y las llamadas siguientes ya van autenticadas.
 */
@Configuration
public class ConfiguracionOpenApi {

    @Bean
    public OpenAPI documentacionApi() {
        return new OpenAPI().info(new Info()
            .title("API - Prediccion de Demanda Horaria (Cruz del Sur, piloto Trujillo)")
            .version("0.1.0")
            .description("Componente C8. Autenticarse primero con POST /api/auth/login; "
                       + "la sesion se mantiene con cookie."));
    }
}
