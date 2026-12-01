package pe.cruzdelsur.prediccion;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.WebMvcTest;
import org.springframework.boot.test.mock.mockito.MockBean;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.mock.web.MockHttpSession;
import org.springframework.security.authentication.AuthenticationManager;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.test.web.servlet.MockMvc;
import pe.cruzdelsur.prediccion.operacion.OperacionControlador;
import pe.cruzdelsur.prediccion.operacion.OperacionRepositorio;
import pe.cruzdelsur.prediccion.prediccion.PrediccionControlador;
import pe.cruzdelsur.prediccion.prediccion.PrediccionRepositorio;
import pe.cruzdelsur.prediccion.seguridad.AutenticacionControlador;
import pe.cruzdelsur.prediccion.seguridad.ConfiguracionSeguridad;
import pe.cruzdelsur.prediccion.seguridad.UsuarioServicio;
import pe.cruzdelsur.prediccion.usuarios.UsuarioRepositorio;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.LocalDateTime;
import java.time.LocalTime;
import java.util.List;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.security.test.web.servlet.request.SecurityMockMvcRequestPostProcessors.user;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@WebMvcTest(controllers = {AutenticacionControlador.class, OperacionControlador.class,
    PrediccionControlador.class})
@Import(ConfiguracionSeguridad.class)
class PruebasSeguridadYAlertasTest {

    @Autowired
    private MockMvc mvc;

    @MockBean
    private AuthenticationManager gestor;

    @MockBean
    private UsuarioServicio usuarios;

    @MockBean
    private UsuarioRepositorio usuariosRepositorio;

    @MockBean
    private OperacionRepositorio operacionRepositorio;

    @MockBean
    private PrediccionRepositorio prediccionRepositorio;

    @Test
    void loginValidoDevuelveDatosDelUsuario() throws Exception {
        when(gestor.authenticate(any())).thenReturn(
            UsernamePasswordAuthenticationToken.authenticated(
                "coord.tru.01", null, List.of(new SimpleGrantedAuthority("ROLE_COORDINADOR"))));
        when(usuarios.datosDe("coord.tru.01")).thenReturn(
            new UsuarioServicio.DatosUsuario("coord.tru.01", "Coordinador Trujillo",
                "COORDINADOR", "COORDINADOR", false));

        var login = mvc.perform(post("/api/auth/login")
                .contentType(MediaType.APPLICATION_JSON)
                .content("""
                    {"usuario":"coord.tru.01","contrasena":"Coord2026"}
                    """))
            .andExpect(status().isOk())
            .andExpect(jsonPath("$.usuario").value("coord.tru.01"))
            .andExpect(jsonPath("$.rol").value("COORDINADOR"))
            .andReturn();

        mvc.perform(get("/api/auth/yo")
                .session((MockHttpSession) login.getRequest().getSession(false)))
            .andExpect(status().isOk())
            .andExpect(jsonPath("$.usuario").value("coord.tru.01"));
    }

    @Test
    void loginInvalidoDevuelve401() throws Exception {
        when(gestor.authenticate(any())).thenThrow(
            new org.springframework.security.authentication.BadCredentialsException("invalid"));

        mvc.perform(post("/api/auth/login")
                .contentType(MediaType.APPLICATION_JSON)
                .content("""
                    {"usuario":"coord.tru.01","contrasena":"incorrecta"}
                    """))
            .andExpect(status().isUnauthorized())
            .andExpect(jsonPath("$.mensaje").value("Usuario o contrasena incorrectos"));
    }

    @Test
    void alertasSePuedenConsultarConSesionAutenticada() throws Exception {
        when(operacionRepositorio.alertas("alta demanda", "activa", null)).thenReturn(List.of(
            new OperacionRepositorio.Alerta(7, 9L, "alta demanda", "activa",
                LocalDate.of(2026, 11, 4), "19:00", "TRU-LIM", "Trujillo - Chimbote",
                new BigDecimal("130.00"), "RN-07", new BigDecimal("125.00"),
                "Evaluar capacidad", true, null, null, LocalDateTime.of(2026, 11, 3, 10, 0))));

        mvc.perform(get("/api/alertas")
                .param("tipo", "alta demanda")
                .param("estado", "activa")
                .with(user("jefe.tru").roles("JEFATURA")))
            .andExpect(status().isOk())
            .andExpect(jsonPath("$[0].tipoAlerta").value("alta demanda"))
            .andExpect(jsonPath("$[0].esAccionable").value(true));

        verify(operacionRepositorio).alertas("alta demanda", "activa", null);
    }

    @Test
    void soloCoordinadorPuedeRegistrarDecisionSobreAlerta() throws Exception {
        mvc.perform(post("/api/decisiones/9")
                .with(user("coord.tru.01").roles("COORDINADOR"))
                .contentType(MediaType.APPLICATION_JSON)
                .content("""
                    {"clasificacion":"aceptada","comentario":"Revisada"}
                    """))
            .andExpect(status().isCreated())
            .andExpect(jsonPath("$.mensaje").value("Decisión registrada"));

        verify(operacionRepositorio).registrarDecision(
            eq(9L), eq("coord.tru.01"), eq("aceptada"), eq("Revisada"));
    }

    @Test
    void otrosPerfilesNoPuedenRegistrarDecisionSobreAlerta() throws Exception {
        mvc.perform(post("/api/decisiones/9")
                .with(user("jefe.tru").roles("JEFATURA"))
                .contentType(MediaType.APPLICATION_JSON)
                .content("""
                    {"clasificacion":"aceptada"}
                    """))
            .andExpect(status().isForbidden());

        verifyNoInteractions(operacionRepositorio);
    }

    @Test
    void ventasAnticipadasSePuedenConsultarConSesionAutenticada() throws Exception {
        when(prediccionRepositorio.ventasAnticipadas()).thenReturn(List.of(
            new PrediccionRepositorio.VentaAnticipada(
                LocalDate.of(2026, 11, 4), "19:00-20:00", "TRU-LIM",
                "Trujillo - Chimbote", "EVO", 2, 18, 80,
                new BigDecimal("24.00"), new BigDecimal("18.00"), new BigDecimal("30.00"),
                1, LocalDateTime.of(2026, 11, 3, 10, 0)),
            new PrediccionRepositorio.VentaAnticipada(
                LocalDate.of(2026, 11, 4), "20:00-21:00", "TRU-LIM",
                "Trujillo - Chimbote", "EVO", 1, 3, 40,
                null, null, null, null, null)));

        mvc.perform(get("/api/ventas-anticipadas")
                .with(user("jefe.tru").roles("JEFATURA")))
            .andExpect(status().isOk())
            .andExpect(jsonPath("$[0].salidasCapturadas").value(2))
            .andExpect(jsonPath("$[0].boletosAnticipados").value(18))
            .andExpect(jsonPath("$[0].demandaPredicha").value(24.00))
            .andExpect(jsonPath("$[1].demandaPredicha").doesNotExist());

        verify(prediccionRepositorio).ventasAnticipadas();
    }

    @Test
    void pasajerosPorHoraSumaLaVistaConSesionAutenticada() throws Exception {
        when(prediccionRepositorio.pasajerosPorHora(LocalDate.of(2026, 11, 4))).thenReturn(List.of(
            new PrediccionRepositorio.PasajerosPorHora(
                LocalDate.of(2026, 11, 4), "08:00-09:00", LocalTime.of(8, 0),
                new BigDecimal("125.50"), 92L, true)));

        mvc.perform(get("/api/pasajeros-por-hora")
                .param("fecha", "2026-11-04")
                .with(user("jefe.tru").roles("JEFATURA")))
            .andExpect(status().isOk())
            .andExpect(jsonPath("$[0].horaInicio").value("08:00:00"))
            .andExpect(jsonPath("$[0].pasajerosPredichos").value(125.50))
            .andExpect(jsonPath("$[0].boletosRegistrados").value(92))
            .andExpect(jsonPath("$[0].esAnticipada").value(true));

        verify(prediccionRepositorio).pasajerosPorHora(LocalDate.of(2026, 11, 4));
    }
}
