import { useEffect, useState } from 'react'
import { api } from './api.js'
import { Constelacion, Logo } from './Marca.jsx'

const RUTAS = ['Lima', 'Chimbote', 'Chiclayo', 'Piura', 'Huacho', 'Chepén', 'Pacasmayo']

/** Inicio de sesión. El perfil que devuelve la API decide qué pantallas se ven. */
export default function Acceso({ alEntrar }) {
  const [usuario, setUsuario] = useState('')
  const [contrasena, setContrasena] = useState('')
  const [error, setError] = useState(null)
  const [enviando, setEnviando] = useState(false)

  useEffect(() => {
    document.title = 'Acceso · Predicción de Demanda — Cruz del Sur'
  }, [])

  async function enviar(evento) {
    evento.preventDefault()
    setEnviando(true)
    setError(null)
    try {
      alEntrar(await api.iniciarSesion(usuario, contrasena))
    } catch (e) {
      setError(e.message)
    } finally {
      setEnviando(false)
    }
  }

  return (
    <div className="acceso">
      <section className="acceso-marca">
        <Logo alto={44} className="esquina-sup" />
        <Constelacion className="acceso-estrellas" />

        <div className="acceso-mensaje">
          <span className="sobretitulo">Agencia Trujillo · Piloto</span>
          <h1>Predicción de demanda horaria de pasajeros</h1>
          <p>
            Anticipe cuántos pasajeros viajarán en cada franja horaria y decida
            a tiempo cómo asignar la flota.
          </p>
          <ul className="acceso-puntos">
            <li><b>7 días</b> de predicción por franja, tramo y servicio</li>
            <li><b>Alertas</b> de alta y baja demanda con su recomendación</li>
            <li><b>Seguimiento</b> de las decisiones y de la precisión del modelo</li>
          </ul>
        </div>

        <div className="acceso-rutas" aria-label="Rutas desde Trujillo">
          <span className="origen">Trujillo</span>
          {RUTAS.map((r) => <span key={r}>{r}</span>)}
        </div>
      </section>

      <section className="acceso-formulario">
        <form onSubmit={enviar}>
          <h2>Bienvenido</h2>
          <p className="intro">Ingrese con su usuario del sistema.</p>

          <div className="campo">
            <label htmlFor="usuario">Usuario</label>
            <input
              id="usuario"
              autoComplete="username"
              autoFocus
              placeholder="p. ej. coord.tru.01"
              value={usuario}
              onChange={(e) => setUsuario(e.target.value)}
              required
            />
          </div>

          <div className="campo">
            <label htmlFor="contrasena">Contraseña</label>
            <input
              id="contrasena"
              type="password"
              autoComplete="current-password"
              value={contrasena}
              onChange={(e) => setContrasena(e.target.value)}
              required
            />
          </div>

          {error && <div className="aviso error" role="alert">{error}</div>}

          <button className="principal grande" type="submit" disabled={enviando}>
            {enviando ? 'Verificando…' : 'Ingresar'}
          </button>
        </form>

        <div className="sello-marca esquina-inf">
          <Logo alto={22} />
          <span>Transportes Cruz del Sur S.A.C. · Sistema de Predicción de Demanda</span>
        </div>
      </section>
    </div>
  )
}
