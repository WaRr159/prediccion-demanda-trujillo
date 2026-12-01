import { useEffect, useState } from 'react'
import { api } from './api.js'
import Exportar from './Exportar.jsx'

const TIPOS = ['alta demanda', 'baja demanda', 'disponibilidad insuficiente']
// Los mismos valores que admite ck_alerta_estado en cds.alerta (01_esquema.sql).
const ESTADOS = ['activa', 'atendida', 'vencida']

/**
 * Bandeja de alertas (R-03) y formulario de decisión (RF-25).
 *
 * Las dos pantallas van juntas a propósito: el documento de diseño establece
 * que la decisión se registra sin abandonar la bandeja.
 *
 * Esta pantalla no decide si una alerta admite decisión. Lo decide el motor:
 * `esAccionable` viene de la base y, si aun así se intentara registrar una
 * decisión sobre un servicio de paso, el disparador de RN-05 la rechaza y el
 * mensaje que se muestra es el suyo.
 */
export default function Alertas() {
  const [tipo, setTipo] = useState('')
  const [estado, setEstado] = useState('activa')
  const [fecha, setFecha] = useState('')
  const [fechas, setFechas] = useState([])
  const [alertas, setAlertas] = useState([])
  const [abierta, setAbierta] = useState(null)
  const [error, setError] = useState(null)
  const [cargando, setCargando] = useState(true)
  const [recarga, setRecarga] = useState(0)

  // La bandeja responde «qué requiere atención hoy», así que abre en la fecha
  // más reciente que tenga alertas en lugar de volcarlas todas.
  useEffect(() => {
    let vigente = true
    api.fechasConAlertas()
      .then((lista) => {
        if (!vigente) return
        setFechas(lista)
        setFecha((actual) => actual || lista[0] || '')
        // Sin ninguna fecha con alertas no hay nada que pedir: se deja de
        // esperar para que la bandeja diga que está vacía.
        if (lista.length === 0) setCargando(false)
      })
      .catch((e) => vigente && setError(e.message))
    return () => { vigente = false }
  }, [])

  useEffect(() => {
    if (!fecha) return
    let vigente = true
    setCargando(true)
    api.alertas({ tipo, estado, fecha })
      .then((r) => vigente && setAlertas(r))
      .catch((e) => vigente && setError(e.message))
      .finally(() => vigente && setCargando(false))
    return () => { vigente = false }
  }, [tipo, estado, fecha, recarga])

  const grupos = Object.entries(
    alertas.reduce((acumulado, a) => {
      (acumulado[a.tipoAlerta] ??= []).push(a)
      return acumulado
    }, {}),
  )

  return (
    <>
      <div className="filtros">
        <div className="campo">
          <label htmlFor="tipo">Tipo de alerta</label>
          <select id="tipo" value={tipo} onChange={(e) => setTipo(e.target.value)}>
            <option value="">Todas</option>
            {TIPOS.map((t) => <option key={t} value={t}>{t}</option>)}
          </select>
        </div>
        <div className="campo">
          <label htmlFor="fecha-alerta">Fecha</label>
          <select
            id="fecha-alerta"
            value={fecha}
            onChange={(e) => setFecha(e.target.value)}
            disabled={fechas.length === 0}
          >
            {fechas.length === 0
              ? <option value="">Sin fechas con alertas</option>
              : fechas.map((f) => <option key={f} value={f}>{f}</option>)}
          </select>
        </div>
        <div className="campo">
          <label htmlFor="estado">Estado</label>
          <select id="estado" value={estado} onChange={(e) => setEstado(e.target.value)}>
            <option value="">Todos</option>
            {ESTADOS.map((t) => <option key={t} value={t}>{t}</option>)}
          </select>
        </div>
      </div>

      {error && <div className="aviso error" role="alert">{error}</div>}

      <div className="tarjeta">
        <div className="titulo-con-accion">
          <h2>
            {fecha
              ? `Alertas ${estado || 'de todos los estados'} del ${fecha}`
              : 'Todavía no hay alertas registradas'}
          </h2>
          <Exportar archivo={`alertas_${fecha || 'sin_fecha'}`} hojas={[{
            nombre: 'Alertas',
            columnas: [
              { titulo: 'Alerta', campo: 'idAlerta' },
              { titulo: 'Tipo', campo: 'tipoAlerta', ancho: 26 },
              { titulo: 'Estado', campo: 'estadoAlerta' },
              { titulo: 'Fecha', campo: 'fecha' },
              { titulo: 'Franja', campo: 'franja' },
              { titulo: 'Ruta', campo: 'ruta' },
              { titulo: 'Tramo', campo: 'tramo', ancho: 24 },
              { titulo: 'Regla', campo: 'reglaAplicada' },
              { titulo: 'Valor evaluado', campo: 'valorEvaluado' },
              { titulo: 'Umbral', campo: 'umbralEvaluado' },
              { titulo: 'Recomendación', campo: 'textoRecomendacion', ancho: 70 },
              { titulo: 'Accionable', campo: 'esAccionable' },
              { titulo: 'Decisión registrada', campo: 'decisionRegistrada', ancho: 20 },
              { titulo: 'Detectada', campo: 'detectadaEn', ancho: 22 },
            ],
            filas: alertas,
          }]} />
        </div>
        <p className="subtitulo">
          {cargando ? 'Cargando…' : `${alertas.length} alertas · `}
          las recomendaciones son informativas: la decisión es del coordinador
        </p>

        {/* Agrupadas por tipo de alerta, como establece el diseño de R-03. */}
        {grupos.map(([tipoGrupo, lista]) => (
          <section key={tipoGrupo} className="grupo">
            <h3 className="titulo-grupo">
              {tipoGrupo} <span className="apagado">· {lista.length}</span>
            </h3>
            {lista.map((a) => (
              <Fila
                key={a.idAlerta}
                alerta={a}
                abierta={abierta === a.idAlerta}
                alAbrir={() => setAbierta(abierta === a.idAlerta ? null : a.idAlerta)}
                alRegistrar={() => { setAbierta(null); setRecarga((n) => n + 1) }}
              />
            ))}
          </section>
        ))}

        {!cargando && alertas.length === 0 && (
          <div className="aviso">No hay alertas con esos filtros.</div>
        )}
      </div>
    </>
  )
}

function Fila({ alerta: a, abierta, alAbrir, alRegistrar }) {
  return (
    <div className={`alerta ${a.esAccionable ? '' : 'no-accionable'}`}>
      <div className="alerta-cabecera">
        <div>
          <span className={`etiqueta t-${a.tipoAlerta.split(' ')[0]}`}>{a.tipoAlerta}</span>
          <strong> {a.ruta} · {a.tramo}</strong>
          <span className="apagado"> · {a.fecha} · {a.franja}</span>
        </div>
        <div className="apagado">
          {a.reglaAplicada} · valor {Number(a.valorEvaluado).toFixed(1)} ·
          umbral {Number(a.umbralEvaluado).toFixed(0)}
        </div>
      </div>
      <div className="apagado">
        Estado: <b>{a.estadoAlerta}</b> · detectada el{' '}
        {new Date(a.detectadaEn).toLocaleString('es-PE')} · alerta #{a.idAlerta}
      </div>

      <p className="recomendacion">{a.textoRecomendacion}</p>
      {!a.esAccionable && <p className="nota">{a.notaAccionabilidad}</p>}

      {a.decisionRegistrada ? (
        <p className="nota decidida">Decisión registrada: <b>{a.decisionRegistrada}</b></p>
      ) : a.esAccionable ? (
        abierta
          ? <Formulario idRecomendacion={a.idRecomendacion} alRegistrar={alRegistrar} />
          : <button className="principal" onClick={alAbrir}>Registrar decisión</button>
      ) : null}
    </div>
  )
}

/** Formulario de decisión. Las tres clasificaciones son las de RF-25. */
function Formulario({ idRecomendacion, alRegistrar }) {
  const [clasificacion, setClasificacion] = useState('aceptada')
  const [comentario, setComentario] = useState('')
  const [error, setError] = useState(null)
  const [enviando, setEnviando] = useState(false)

  async function enviar(evento) {
    evento.preventDefault()
    setEnviando(true)
    setError(null)
    try {
      await api.registrarDecision(idRecomendacion, clasificacion, comentario)
      alRegistrar()
    } catch (e) {
      // Si el motor rechazó la decisión, aquí llega su propio mensaje:
      // por ejemplo «RN-05: la recomendación no es accionable».
      setError(e.message)
      setEnviando(false)
    }
  }

  return (
    <form className="decision" onSubmit={enviar}>
      <div className="campo">
        <label htmlFor={`cl-${idRecomendacion}`}>Decisión adoptada</label>
        <select
          id={`cl-${idRecomendacion}`}
          value={clasificacion}
          onChange={(e) => setClasificacion(e.target.value)}
        >
          <option value="aceptada">Aceptada</option>
          <option value="ajustada">Ajustada</option>
          <option value="descartada">Descartada</option>
        </select>
      </div>

      <div className="campo crece">
        <label htmlFor={`co-${idRecomendacion}`}>Comentario (opcional)</label>
        <input
          id={`co-${idRecomendacion}`}
          maxLength={500}
          value={comentario}
          onChange={(e) => setComentario(e.target.value)}
          placeholder="Motivo o ajuste aplicado"
        />
      </div>

      <button className="principal" type="submit" disabled={enviando}>
        {enviando ? 'Registrando…' : 'Guardar'}
      </button>

      {error && <div className="aviso error ancho" role="alert">{error}</div>}
    </form>
  )
}
