import { useEffect, useState } from 'react'
import { Link, Navigate, NavLink, Route, Routes, useLocation, useNavigate } from 'react-router-dom'
import { api } from './api.js'
import Acceso from './Acceso.jsx'
import Resumen from './Resumen.jsx'
import Predicciones from './Predicciones.jsx'
import VentasAnticipadas from './VentasAnticipadas.jsx'
import PasajerosPorHora from './PasajerosPorHora.jsx'
import Alertas from './Alertas.jsx'
import Seguimiento from './Seguimiento.jsx'
import Administracion from './Administracion.jsx'
import Cobertura from './Cobertura.jsx'
import Umbrales from './Umbrales.jsx'
import Usuarios from './Usuarios.jsx'
import Cuenta from './Cuenta.jsx'
import EstadoDatos from './EstadoDatos.jsx'
import { Constelacion, Logo } from './Marca.jsx'

/**
 * Qué pantallas ve cada perfil y en qué dirección vive cada una. Sale de la
 * tabla de interfaces del SRS (9.1).
 *
 * Cada pantalla tiene su propia ruta (/predicciones, /alertas, ...), así la
 * barra de direcciones dice en qué vista se está, se puede recargar sin perder
 * la vista y el botón «atrás» del navegador funciona.
 *
 * Ocultar una pantalla NO es el control de acceso: es comodidad. El control
 * está en la API (ConfiguracionSeguridad) y, detrás de ella, en los
 * disparadores de la base. Si alguien llamara al endpoint directamente,
 * recibiría un 403 igual.
 */
export const PANTALLAS = [
  {
    // Primera pantalla después del login para todos los perfiles.
    ruta: '/resumen', titulo: 'Resumen', roles: null, componente: Resumen,
    interfaces: 'Dashboard de la semana',
    descripcion: 'Cómo viene la demanda de hoy y los próximos 7 días, alertas abiertas y estado del modelo.',
  },
  {
    ruta: '/predicciones', titulo: 'Predicciones', roles: null, componente: Predicciones,
    interfaces: 'I-1 Pantalla de predicciones · I-2 Panel de explicación',
    descripcion: 'Demanda esperada por franja horaria y los factores que explican cada predicción.',
  },
  {
    ruta: '/ventas-anticipadas', titulo: 'Ventas anticipadas', roles: null, componente: VentasAnticipadas,
    interfaces: 'Ventas futuras capturadas comparadas con la predicción vigente',
    descripcion: 'Salidas programadas, boletos vendidos anticipadamente y demanda estimada por franja.',
  },
  {
    ruta: '/pasajeros-por-hora', titulo: 'Pasajeros por hora', roles: null, componente: PasajerosPorHora,
    interfaces: 'Total horario de pasajeros sumando rutas y tramos',
    descripcion: 'Volumen horario registrado y demanda predicha agregados para todas las rutas.',
  },
  {
    ruta: '/alertas', titulo: 'Alertas', roles: ['COORDINADOR'], componente: Alertas,
    interfaces: 'I-3 Bandeja de alertas · I-4 Formulario de decisión',
    descripcion: 'Alertas detectadas por las reglas de negocio y registro de la decisión del coordinador.',
  },
  {
    ruta: '/seguimiento', titulo: 'Seguimiento', roles: ['JEFATURA', 'GERENCIA'], componente: Seguimiento,
    interfaces: 'I-5 Panel de seguimiento',
    descripcion: 'Adopción semanal de las recomendaciones y demanda predicha frente a la observada.',
  },
  {
    ruta: '/cobertura', titulo: 'Capacidad y cobertura', roles: ['JEFATURA', 'GERENCIA', 'DATOS'], componente: Cobertura,
    interfaces: 'Reportes R-09 (demanda censurada) · R-10 (cobertura de rutas)',
    descripcion: 'Qué rutas cubre el modelo y en qué horarios la venta toca el techo de capacidad.',
  },
  {
    ruta: '/administracion', titulo: 'Administración', roles: ['DATOS'], componente: Administracion,
    interfaces: 'I-6 Panel de administración',
    descripcion: 'Estado de las cargas de datos, comparativo de modelos, monitoreo y reentrenamiento a pedido.',
  },
  {
    ruta: '/umbrales', titulo: 'Umbrales', roles: ['GERENCIA', 'DATOS'], componente: Umbrales,
    interfaces: 'RF-22 Configuración de umbrales',
    descripcion: 'Valores que disparan las alertas de alta y baja demanda, la demanda censurada y la señal de deriva.',
  },
  {
    ruta: '/usuarios', titulo: 'Usuarios', roles: ['GERENCIA', 'DATOS'], componente: Usuarios,
    interfaces: 'RF-33 Administración de usuarios y perfiles',
    descripcion: 'Alta de usuarios, perfil, activación y restablecimiento de contraseña.',
  },
  {
    // No va en el menú: se abre desde «Mi cuenta» en la cabecera.
    ruta: '/cuenta', titulo: 'Mi cuenta', roles: null, componente: Cuenta, enMenu: false,
    interfaces: 'RF-33 Cambio de contraseña',
    descripcion: 'Cambie la contraseña con la que ingresa al sistema.',
  },
]

const permitida = (pantalla, usuario) => !pantalla.roles || pantalla.roles.includes(usuario.rol)

export default function App() {
  const [usuario, setUsuario] = useState(null)
  const [comprobando, setComprobando] = useState(true)
  const navegar = useNavigate()
  const ubicacion = useLocation()

  useEffect(() => {
    api.yo()
      .then(setUsuario)
      .catch(() => setUsuario(null))
      .finally(() => setComprobando(false))
  }, [])

  if (comprobando) return null

  if (!usuario) {
    // Se recuerda a dónde quería ir para llevarlo ahí después de entrar.
    const destino = ubicacion.pathname === '/acceso' ? ubicacion.state?.desde : ubicacion.pathname
    return (
      <Routes>
        <Route
          path="/acceso"
          element={<Acceso alEntrar={(u) => {
            setUsuario(u)
            const pedida = PANTALLAS.find((p) => p.ruta === destino)
            navegar(pedida && permitida(pedida, u) ? pedida.ruta : '/predicciones', { replace: true })
          }} />}
        />
        <Route path="*" element={<Navigate to="/acceso" replace state={{ desde: destino }} />} />
      </Routes>
    )
  }

  const visibles = PANTALLAS.filter((p) => permitida(p, usuario) && p.enMenu !== false)

  // Tras cambiar la contraseña se vuelve a pedir el usuario para quitar el aviso.
  const refrescarUsuario = () => api.yo().then(setUsuario).catch(() => {})

  async function salir() {
    await api.cerrarSesion().catch(() => {})
    setUsuario(null)
    navegar('/acceso', { replace: true })
  }

  const iniciales = usuario.nombreCompleto
    .split(/\s+/).filter(Boolean).slice(0, 2).map((p) => p[0].toUpperCase()).join('')

  return (
    <div className="marco">
      <header className="cabecera">
        <div className="cabecera-fila">
          <Link to={visibles[0].ruta} className="cabecera-logo" aria-label="Inicio">
            <Logo alto={36} />
          </Link>
          <div className="titulo-app">
            <b>Predicción de Demanda</b>
            <span>Agencia Trujillo</span>
          </div>

          <div className="identidad">
            <span className="avatar" aria-hidden="true">{iniciales}</span>
            <span className="quien">
              <b>{usuario.nombreCompleto}</b>
              <span>{usuario.perfil}</span>
            </span>
            <NavLink to="/cuenta" className={({ isActive }) => `pestana ${isActive ? 'activa' : ''}`}>
              Mi cuenta
            </NavLink>
            <button className="plano" onClick={salir}>Salir</button>
          </div>
        </div>

        <nav className="menu">
          {visibles.map((p) => (
            <NavLink
              key={p.ruta}
              to={p.ruta}
              className={({ isActive }) => `pestana ${isActive ? 'activa' : ''}`}
            >
              {p.titulo}
            </NavLink>
          ))}
        </nav>
      </header>
      <div className="franja-marca" aria-hidden="true" />

      <main className="contenido">
        {usuario.requiereCambioContrasena && ubicacion.pathname !== '/cuenta' && (
          <div className="aviso" style={{ marginBottom: 20 }}>
            Esta cuenta conserva la contraseña inicial.{' '}
            <Link className="enlace" to="/cuenta">Cámbiela ahora</Link>.
          </div>
        )}

        <Routes>
          <Route path="/" element={<Navigate to={visibles[0].ruta} replace />} />
          <Route path="/acceso" element={<Navigate to={visibles[0].ruta} replace />} />
          {PANTALLAS.map((p) => (
            <Route
              key={p.ruta}
              path={p.ruta}
              element={permitida(p, usuario)
                ? <Vista pantalla={p} usuario={usuario} refrescarUsuario={refrescarUsuario} />
                : <SinPermiso pantalla={p} inicio={visibles[0].ruta} />}
            />
          ))}
          <Route path="*" element={<NoEncontrada inicio={visibles[0].ruta} />} />
        </Routes>
      </main>

      <footer className="pie">
        <span>Sistema de Predicción de Demanda Horaria de Pasajeros · Piloto Agencia Trujillo</span>
        <Logo alto={26} className="esquina-inf" />
      </footer>
    </div>
  )
}

/** Envoltura común: título de la vista, interfaz del SRS y título de la pestaña. */
function Vista({ pantalla, usuario, refrescarUsuario }) {
  useEffect(() => {
    document.title = `${pantalla.titulo} · Predicción de Demanda — Cruz del Sur`
  }, [pantalla])

  const Contenido = pantalla.componente
  return (
    <>
      <div className="encabezado-vista">
        <Constelacion className="encabezado-estrellas" />
        <h2>{pantalla.titulo}</h2>
        <p>{pantalla.descripcion}</p>
        <span className="marca">{pantalla.interfaces}</span>
      </div>
      {pantalla.ruta !== '/cuenta' && <EstadoDatos />}
      <Contenido usuario={usuario} refrescarUsuario={refrescarUsuario} />
    </>
  )
}

function SinPermiso({ pantalla, inicio }) {
  return (
    <div className="tarjeta">
      <h2>Sin permiso para «{pantalla.titulo}»</h2>
      <p className="subtitulo">
        Su perfil no tiene acceso a esta vista. Aunque se llamara a la API
        directamente, el servidor respondería 403.
      </p>
      <Link className="enlace" to={inicio}>Volver al inicio</Link>
    </div>
  )
}

function NoEncontrada({ inicio }) {
  const { pathname } = useLocation()
  return (
    <div className="tarjeta">
      <h2>La vista «{pathname}» no existe</h2>
      <p className="subtitulo">
        Vistas disponibles: {PANTALLAS.map((p) => p.ruta).join(', ')}.
      </p>
      <Link className="enlace" to={inicio}>Volver al inicio</Link>
    </div>
  )
}
