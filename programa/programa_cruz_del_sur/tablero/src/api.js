/**
 * Único punto de contacto con la API.
 *
 * Dos decisiones que conviene no deshacer:
 *
 * 1. `credentials: 'include'` en todas las llamadas. La sesión viaja en una
 *    cookie; sin esto el navegador no la envía y toda petición responde 401.
 *
 * 2. El mensaje de error se toma del campo `mensaje` de la respuesta. Cuando el
 *    motor de base de datos rechaza una operación por una regla de negocio, la
 *    API devuelve 422 con el texto de la propia regla, por ejemplo:
 *    «RN-12: la ruta TRU-CHY no es elegible». Ese texto está escrito para el
 *    coordinador: hay que mostrarlo tal cual, no sustituirlo por «Error».
 */

class ErrorDeApi extends Error {
  constructor(mensaje, estado) {
    super(mensaje)
    this.estado = estado
  }
}

async function pedir(ruta, opciones = {}) {
  const respuesta = await fetch(ruta, {
    credentials: 'include',
    headers: { 'Content-Type': 'application/json' },
    ...opciones,
  })

  if (respuesta.status === 204) return null

  const cuerpo = await respuesta.json().catch(() => null)

  if (!respuesta.ok) {
    throw new ErrorDeApi(
      cuerpo?.mensaje ?? `La petición falló (${respuesta.status})`,
      respuesta.status,
    )
  }
  return cuerpo
}

const parametros = (objeto) => {
  const buscados = new URLSearchParams()
  for (const [clave, valor] of Object.entries(objeto)) {
    if (valor !== undefined && valor !== null && valor !== '') {
      buscados.set(clave, valor)
    }
  }
  const texto = buscados.toString()
  return texto ? `?${texto}` : ''
}

export const api = {
  iniciarSesion: (usuario, contrasena) =>
    pedir('/api/auth/login', {
      method: 'POST',
      body: JSON.stringify({ usuario, contrasena }),
    }),

  cerrarSesion: () => pedir('/api/auth/logout', { method: 'POST' }),

  yo: () => pedir('/api/auth/yo'),

  rutas: () => pedir('/api/rutas'),

  // Pantalla de inicio: hoy y los 7 días del horizonte (RN-10).
  resumen: () => pedir('/api/resumen'),

  rangoDeFechas: () => pedir('/api/predicciones/rango'),

  predicciones: (filtros) => pedir(`/api/predicciones${parametros(filtros)}`),

  ventasAnticipadas: () => pedir('/api/ventas-anticipadas'),

  fechasPasajerosPorHora: () => pedir('/api/pasajeros-por-hora/fechas'),

  pasajerosPorHora: (fecha) =>
    pedir(`/api/pasajeros-por-hora${parametros({ fecha })}`),

  // El filtro de R-02 es la predicción seleccionada, no la combinación de
  // fecha, franja y ruta: esa combinación tiene una predicción por tramo.
  factores: (idPrediccion) => pedir(`/api/predicciones/${idPrediccion}/factores`),

  alertas: (filtros) => pedir(`/api/alertas${parametros(filtros)}`),

  fechasConAlertas: () => pedir('/api/alertas/fechas'),

  registrarDecision: (idRecomendacion, clasificacion, comentario) =>
    pedir(`/api/decisiones/${idRecomendacion}`, {
      method: 'POST',
      body: JSON.stringify({ clasificacion, comentario }),
    }),

  adopcion: () => pedir('/api/seguimiento/adopcion'),

  predichoVsReal: () => pedir('/api/seguimiento/predicho-vs-real'),

  cargas: () => pedir('/api/admin/cargas'),

  modelos: () => pedir('/api/admin/modelos'),

  monitoreo: () => pedir('/api/admin/monitoreo'),

  censura: () => pedir('/api/cobertura/censura'),

  coberturaRutas: () => pedir('/api/cobertura/rutas'),

  // RF-25: última carga, datos definitivos y última predicción.
  estado: () => pedir('/api/estado'),

  // RN-04: salidas sin predicción por estar fuera de la ventana operativa.
  fueraDeVentana: (fecha, ruta) =>
    pedir(`/api/predicciones/fuera-de-ventana${parametros({ fecha, ruta })}`),

  // RF-22
  umbrales: () => pedir('/api/umbrales'),
  cambiarUmbral: (codRegla, nombreParametro, valor) =>
    pedir('/api/umbrales', {
      method: 'PUT',
      body: JSON.stringify({ codRegla, nombreParametro, valor }),
    }),

  // RF-33
  usuarios: () => pedir('/api/usuarios'),
  perfiles: () => pedir('/api/usuarios/perfiles'),
  crearUsuario: (datos) =>
    pedir('/api/usuarios', { method: 'POST', body: JSON.stringify(datos) }),
  actualizarUsuario: (usuario, datos) =>
    pedir(`/api/usuarios/${encodeURIComponent(usuario)}`, { method: 'PUT', body: JSON.stringify(datos) }),
  restablecerContrasena: (usuario, contrasenaNueva) =>
    pedir(`/api/usuarios/${encodeURIComponent(usuario)}/contrasena`, {
      method: 'POST',
      body: JSON.stringify({ contrasenaNueva }),
    }),
  cambiarMiContrasena: (contrasenaActual, contrasenaNueva) =>
    pedir('/api/auth/contrasena', {
      method: 'POST',
      body: JSON.stringify({ contrasenaActual, contrasenaNueva }),
    }),

  // RF-18
  estadoReentrenamiento: () => pedir('/api/admin/reentrenamiento'),
  reentrenar: () => pedir('/api/admin/reentrenamiento', { method: 'POST' }),
}

export { ErrorDeApi }
