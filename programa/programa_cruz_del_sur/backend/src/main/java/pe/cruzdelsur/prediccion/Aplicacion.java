package pe.cruzdelsur.prediccion;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

/**
 * Punto de entrada de la API del Sistema de Prediccion de Demanda Horaria.
 *
 * Corresponde al componente C8 (API de Aplicacion) del Diseno Arquitectonico:
 * es la fachada que el tablero consume y que delega la autorizacion en C12.
 *
 * Lo que esta API NO hace, a proposito:
 *  - No reimplementa las reglas de negocio. Viven en el motor de base de datos
 *    como restricciones y disparadores. Aqui solo se traducen sus errores.
 *  - No entrena ni ejecuta el modelo. Eso ocurre por lotes (C1, C3) y deja
 *    las predicciones escritas en la base; la API solo las lee.
 */
@SpringBootApplication
public class Aplicacion {

    public static void main(String[] args) {
        SpringApplication.run(Aplicacion.class, args);
    }
}
