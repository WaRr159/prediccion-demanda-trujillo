import { useState } from 'react'
import { api } from './api.js'

/** Cambio de contraseña del propio usuario (RF-33). Disponible para todos los perfiles. */
export default function Cuenta({ usuario, refrescarUsuario }) {
  const [actual, setActual] = useState('')
  const [nueva, setNueva] = useState('')
  const [repetida, setRepetida] = useState('')
  const [error, setError] = useState(null)
  const [aviso, setAviso] = useState(null)
  const [enviando, setEnviando] = useState(false)

  async function enviar(evento) {
    evento.preventDefault()
    setError(null)
    setAviso(null)
    if (nueva !== repetida) {
      setError('La contraseña nueva y su repetición no coinciden.')
      return
    }
    setEnviando(true)
    try {
      const r = await api.cambiarMiContrasena(actual, nueva)
      setAviso(r.mensaje)
      setActual(''); setNueva(''); setRepetida('')
      await refrescarUsuario()
    } catch (e) {
      setError(e.message)
    } finally {
      setEnviando(false)
    }
  }

  return (
    <div className="tarjeta" style={{ maxWidth: 520 }}>
      <h2>Cambiar contraseña</h2>
      <p className="subtitulo">
        {usuario.nombreCompleto} · {usuario.perfil} · usuario <b>{usuario.usuario}</b>
      </p>

      <form onSubmit={enviar} style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
        <div className="campo">
          <label htmlFor="c-actual">Contraseña actual</label>
          <input id="c-actual" type="password" required autoComplete="current-password"
                 value={actual} onChange={(e) => setActual(e.target.value)} />
        </div>
        <div className="campo">
          <label htmlFor="c-nueva">Contraseña nueva (mínimo 8 caracteres)</label>
          <input id="c-nueva" type="password" required minLength={8} autoComplete="new-password"
                 value={nueva} onChange={(e) => setNueva(e.target.value)} />
        </div>
        <div className="campo">
          <label htmlFor="c-repetida">Repita la contraseña nueva</label>
          <input id="c-repetida" type="password" required minLength={8} autoComplete="new-password"
                 value={repetida} onChange={(e) => setRepetida(e.target.value)} />
        </div>

        {error && <div className="aviso error" role="alert">{error}</div>}
        {aviso && <div className="aviso" role="status">{aviso}</div>}

        <button className="principal" type="submit" disabled={enviando} style={{ alignSelf: 'flex-start' }}>
          {enviando ? 'Guardando…' : 'Cambiar contraseña'}
        </button>
      </form>
    </div>
  )
}
