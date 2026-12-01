import { useEffect, useState } from 'react'
import { api } from './api.js'
import Exportar from './Exportar.jsx'

const VACIO = { usuario: '', nombreCompleto: '', perfil: '', contrasenaInicial: '' }

/**
 * Administración de usuarios y perfiles (RF-33): gerencia de operaciones y
 * responsable de datos e IA. No hay botón de borrar: un usuario se desactiva,
 * para no perder la trazabilidad de las decisiones que registró.
 */
export default function Usuarios({ usuario: yo }) {
  const [usuarios, setUsuarios] = useState([])
  const [perfiles, setPerfiles] = useState([])
  const [nuevo, setNuevo] = useState(VACIO)
  const [editando, setEditando] = useState(null)
  const [restableciendo, setRestableciendo] = useState(null)
  const [clave, setClave] = useState('')
  const [error, setError] = useState(null)
  const [aviso, setAviso] = useState(null)
  const [recarga, setRecarga] = useState(0)

  useEffect(() => {
    let vigente = true
    Promise.all([api.usuarios(), api.perfiles()])
      .then(([u, p]) => {
        if (!vigente) return
        setUsuarios(u)
        setPerfiles(p)
        setNuevo((n) => (n.perfil ? n : { ...n, perfil: p[0] }))
      })
      .catch((e) => vigente && setError(e.message))
    return () => { vigente = false }
  }, [recarga])

  async function ejecutar(accion) {
    setError(null)
    setAviso(null)
    try {
      const r = await accion()
      setAviso(r?.mensaje ?? 'Listo.')
      setRecarga((n) => n + 1)
      return true
    } catch (e) {
      setError(e.message)
      return false
    }
  }

  async function crear(evento) {
    evento.preventDefault()
    if (await ejecutar(() => api.crearUsuario(nuevo))) setNuevo({ ...VACIO, perfil: perfiles[0] })
  }

  async function guardarEdicion() {
    const { usuario, nombreCompleto, perfil, activo } = editando
    if (await ejecutar(() => api.actualizarUsuario(usuario, { nombreCompleto, perfil, activo }))) setEditando(null)
  }

  async function restablecer(usuario) {
    if (await ejecutar(() => api.restablecerContrasena(usuario, clave))) {
      setRestableciendo(null)
      setClave('')
    }
  }

  return (
    <>
      {error && <div className="aviso error" role="alert" style={{ marginBottom: 16 }}>{error}</div>}
      {aviso && <div className="aviso" role="status" style={{ marginBottom: 16 }}>{aviso}</div>}

      <div className="tarjeta">
        <div className="titulo-con-accion">
          <h2>Usuarios del sistema</h2>
          <Exportar archivo="usuarios" hojas={[{
            nombre: 'Usuarios',
            columnas: [
              { titulo: 'Usuario', campo: 'usuario', ancho: 18 },
              { titulo: 'Nombre', campo: 'nombreCompleto', ancho: 34 },
              { titulo: 'Perfil', campo: 'perfil', ancho: 28 },
              { titulo: 'Activo', campo: 'activo' },
              { titulo: 'Debe cambiar contraseña', campo: 'requiereCambioContrasena', ancho: 24 },
              { titulo: 'Última decisión', campo: 'ultimaDecision', ancho: 22 },
            ],
            filas: usuarios,
          }]} />
        </div>
        <p className="subtitulo">
          Los usuarios no se eliminan: se desactivan. Así se conserva quién registró cada decisión.
        </p>

        <table>
          <thead>
            <tr>
              <th>Usuario</th><th>Nombre</th><th>Perfil</th><th>Estado</th><th>Contraseña</th><th></th>
            </tr>
          </thead>
          <tbody>
            {usuarios.map((u) => {
              const enEdicion = editando?.usuario === u.usuario
              const soyYo = u.usuario === yo?.usuario
              return (
                <tr key={u.usuario} style={{ cursor: 'default', opacity: u.activo ? 1 : 0.6 }}>
                  <td>{u.usuario}{soyYo && <span className="marca"> usted</span>}</td>
                  <td>
                    {enEdicion
                      ? <input value={editando.nombreCompleto} aria-label="Nombre completo"
                               onChange={(e) => setEditando({ ...editando, nombreCompleto: e.target.value })} />
                      : u.nombreCompleto}
                  </td>
                  <td>
                    {enEdicion
                      ? <select value={editando.perfil} disabled={soyYo} aria-label="Perfil"
                                onChange={(e) => setEditando({ ...editando, perfil: e.target.value })}>
                          {perfiles.map((p) => <option key={p} value={p}>{p}</option>)}
                        </select>
                      : u.perfil}
                  </td>
                  <td>
                    {enEdicion
                      ? <label style={{ display: 'flex', gap: 6, alignItems: 'center' }}>
                          <input type="checkbox" checked={editando.activo} disabled={soyYo}
                                 onChange={(e) => setEditando({ ...editando, activo: e.target.checked })} />
                          activo
                        </label>
                      : (u.activo ? 'activo' : <span className="marca critica">inactivo</span>)}
                  </td>
                  <td>
                    {!u.tieneCredencial ? <span className="marca critica">sin contraseña</span>
                      : u.requiereCambioContrasena ? <span className="apagado">inicial (debe cambiarla)</span>
                      : 'personal'}
                  </td>
                  <td>
                    {enEdicion ? (
                      <span style={{ display: 'flex', gap: 6 }}>
                        <button className="principal" onClick={guardarEdicion}>Guardar</button>
                        <button className="plano" onClick={() => setEditando(null)}>Cancelar</button>
                      </span>
                    ) : restableciendo === u.usuario ? (
                      <span style={{ display: 'flex', gap: 6 }}>
                        <input type="password" placeholder="Contraseña temporal" value={clave}
                               autoComplete="new-password" aria-label="Contraseña temporal"
                               onChange={(e) => setClave(e.target.value)} style={{ width: 170 }} />
                        <button className="principal" onClick={() => restablecer(u.usuario)}>Asignar</button>
                        <button className="plano" onClick={() => { setRestableciendo(null); setClave('') }}>Cancelar</button>
                      </span>
                    ) : (
                      <span style={{ display: 'flex', gap: 6 }}>
                        <button className="plano" onClick={() => { setEditando({ ...u }); setRestableciendo(null) }}>Editar</button>
                        <button className="plano" onClick={() => { setRestableciendo(u.usuario); setEditando(null) }}>
                          Restablecer contraseña
                        </button>
                      </span>
                    )}
                  </td>
                </tr>
              )
            })}
          </tbody>
        </table>
      </div>

      <div className="tarjeta">
        <h2>Nuevo usuario</h2>
        <p className="subtitulo">
          La contraseña inicial es temporal: el usuario verá el aviso de cambiarla al ingresar.
        </p>
        <form className="filtros" onSubmit={crear} style={{ marginBottom: 0 }}>
          <div className="campo">
            <label htmlFor="nu-usuario">Usuario de acceso</label>
            <input id="nu-usuario" required value={nuevo.usuario} placeholder="coord.tru.03"
                   onChange={(e) => setNuevo({ ...nuevo, usuario: e.target.value.toLowerCase() })} />
          </div>
          <div className="campo">
            <label htmlFor="nu-nombre">Nombre completo</label>
            <input id="nu-nombre" required value={nuevo.nombreCompleto}
                   onChange={(e) => setNuevo({ ...nuevo, nombreCompleto: e.target.value })} />
          </div>
          <div className="campo">
            <label htmlFor="nu-perfil">Perfil</label>
            <select id="nu-perfil" value={nuevo.perfil} onChange={(e) => setNuevo({ ...nuevo, perfil: e.target.value })}>
              {perfiles.map((p) => <option key={p} value={p}>{p}</option>)}
            </select>
          </div>
          <div className="campo">
            <label htmlFor="nu-clave">Contraseña inicial (mín. 8)</label>
            <input id="nu-clave" type="password" required minLength={8} autoComplete="new-password"
                   value={nuevo.contrasenaInicial}
                   onChange={(e) => setNuevo({ ...nuevo, contrasenaInicial: e.target.value })} />
          </div>
          <button className="principal" type="submit">Crear usuario</button>
        </form>
      </div>
    </>
  )
}
