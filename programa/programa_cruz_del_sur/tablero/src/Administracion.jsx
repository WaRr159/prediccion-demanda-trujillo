import { useEffect, useState } from 'react'
import { api } from './api.js'
import Exportar from './Exportar.jsx'

/**
 * Panel de administración (SRS 9.1): responsable de datos e IA.
 *
 * Reúne el estado de las cargas (R-07), el comparativo de modelos (R-08), el
 * monitoreo del modelo en operación (R-06) y el reentrenamiento a pedido (RF-18).
 *
 * El sistema señala la degradación; reentrenar sigue siendo una decisión humana
 * (componente C11): el botón existe, pero lo pulsa una persona.
 */
export default function Administracion() {
  const [cargas, setCargas] = useState([])
  const [modelos, setModelos] = useState([])
  const [monitoreo, setMonitoreo] = useState([])
  const [error, setError] = useState(null)
  const [cargando, setCargando] = useState(true)

  useEffect(() => {
    let vigente = true
    Promise.all([api.cargas(), api.modelos(), api.monitoreo()])
      .then(([a, b, c]) => {
        if (!vigente) return
        setCargas(a); setModelos(b); setMonitoreo(c)
      })
      .catch((e) => vigente && setError(e.message))
      .finally(() => vigente && setCargando(false))
    return () => { vigente = false }
  }, [])

  if (cargando) return <div className="aviso">Cargando…</div>
  if (error) return <div className="aviso error" role="alert">{error}</div>

  const degradado = monitoreo.filter((m) => m.senalDegradacion)

  return (
    <>
      <div className="barra-acciones">
        <Exportar archivo="administracion" hojas={[
          {
            nombre: 'Cargas (R-07)',
            columnas: [
              { titulo: '#', campo: 'id' },
              { titulo: 'Inicio', campo: 'inicio', ancho: 22 },
              { titulo: 'Fin', campo: 'fin', ancho: 22 },
              { titulo: 'Duración', campo: 'duracion' },
              { titulo: 'Estado', campo: 'estado' },
              { titulo: 'Origen', campo: 'origenDatos', ancho: 30 },
              { titulo: 'Leídos', campo: 'registrosLeidos' },
              { titulo: 'Cargados', campo: 'registrosCargados' },
              { titulo: 'Rechazados', campo: 'registrosRechazados' },
              { titulo: 'Tasa de rechazo %', campo: 'tasaRechazoPct' },
              { titulo: 'Etapas con rechazo', campo: 'etapasConRechazo', ancho: 30 },
            ],
            filas: cargas,
          },
          {
            nombre: 'Modelos (R-08)',
            columnas: [
              { titulo: 'Versión', campo: 'versionModelo', ancho: 22 },
              { titulo: 'Algoritmo', campo: 'algoritmo', ancho: 40 },
              { titulo: 'Baseline', campo: 'esBaseline' },
              { titulo: 'Estado', campo: 'estadoOperacion' },
              { titulo: 'Dataset', campo: 'versionDataset' },
              { titulo: 'MAE', campo: 'mae' },
              { titulo: 'RMSE', campo: 'rmse' },
              { titulo: 'MAPE', campo: 'mape' },
              { titulo: 'WAPE', campo: 'wape' },
              { titulo: 'Supera baseline', campo: 'superaBaseline' },
              { titulo: 'Justificación', campo: 'justificacion', ancho: 80 },
            ],
            filas: modelos,
          },
          {
            nombre: 'Monitoreo (R-06)',
            columnas: [
              { titulo: 'Fecha', campo: 'fecha' },
              { titulo: 'Versión', campo: 'versionModelo', ancho: 22 },
              { titulo: 'Algoritmo', campo: 'algoritmo', ancho: 40 },
              { titulo: 'Estado', campo: 'estadoOperacion' },
              { titulo: 'Error observado', campo: 'errorObservado' },
              { titulo: 'Error validación', campo: 'errorValidacion' },
              { titulo: 'Ratio de deriva', campo: 'ratioDeriva' },
              { titulo: 'Señal de degradación', campo: 'senalDegradacion' },
              { titulo: 'Diagnóstico', campo: 'diagnostico', ancho: 50 },
            ],
            filas: monitoreo,
          },
        ]} texto="Exportar todo a Excel" />
      </div>

      <Reentrenamiento hayDegradacion={degradado.length > 0} />

      <div className="tarjeta">
        <h2>Estado de las cargas de datos</h2>
        <p className="subtitulo">
          Cada ejecución del proceso de ingesta deja su rastro aquí (RF-05).
        </p>

        <table>
          <thead>
            <tr>
              <th className="numero">#</th>
              <th>Inicio</th>
              <th>Fin</th>
              <th>Duración</th>
              <th>Estado</th>
              <th>Origen</th>
              <th className="numero">Leídos</th>
              <th className="numero">Cargados</th>
              <th className="numero">Rechazados</th>
              <th>Etapas con rechazo</th>
            </tr>
          </thead>
          <tbody>
            {cargas.map((c) => (
              <tr key={c.id} style={{ cursor: 'default' }}>
                <td className="numero">{c.id}</td>
                <td>{c.inicio.replace('T', ' ').slice(0, 19)}</td>
                <td>{c.fin ? c.fin.replace('T', ' ').slice(0, 19) : 'en curso'}</td>
                <td>{c.duracion ? c.duracion.split('.')[0] : '—'}</td>
                <td>{c.estado}</td>
                <td>{c.origenDatos}</td>
                <td className="numero">{c.registrosLeidos}</td>
                <td className="numero">{c.registrosCargados}</td>
                <td className="numero">
                  {c.registrosRechazados}
                  {c.tasaRechazoPct !== null &&
                    ` (${Number(c.tasaRechazoPct).toFixed(1)} %)`}
                </td>
                <td>{c.etapasConRechazo || '—'}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <div className="tarjeta">
        <h2>Comparativo de modelos</h2>
        <p className="subtitulo">
          Ningún modelo pasa a operación sin superar al baseline (RN-11). La base
          de datos lo impide, no solo el procedimiento.
        </p>

        <table>
          <thead>
            <tr>
              <th>Versión</th>
              <th>Algoritmo</th>
              <th>Estado</th>
              <th>Dataset</th>
              <th className="numero">MAE</th>
              <th className="numero">RMSE</th>
              <th className="numero">MAPE</th>
              <th className="numero">WAPE</th>
              <th>Supera baseline</th>
              <th>Justificación</th>
            </tr>
          </thead>
          <tbody>
            {modelos.map((m) => (
              <tr key={m.versionModelo} style={{ cursor: 'default' }}>
                <td>{m.versionModelo}{m.esBaseline && <span className="marca"> baseline</span>}</td>
                <td>{m.algoritmo}</td>
                <td>{m.estadoOperacion}</td>
                <td>{m.versionDataset}</td>
                <td className="numero">{m.mae === null ? '—' : Number(m.mae).toFixed(2)}</td>
                <td className="numero">{m.rmse === null ? '—' : Number(m.rmse).toFixed(2)}</td>
                <td className="numero">{m.mape === null ? '—' : Number(m.mape).toFixed(2)}</td>
                <td className="numero">{m.wape === null ? '—' : Number(m.wape).toFixed(3)}</td>
                <td>{m.esBaseline ? '—' : (m.superaBaseline ? 'sí' : 'no')}</td>
                <td>{m.justificacion || '—'}</td>
              </tr>
            ))}
          </tbody>
        </table>

        <p className="sello">
          MAPE aparece vacío cuando la demanda real fue cero: la métrica no está
          definida en ese caso y se registra como ausente en lugar de como cero.
        </p>
      </div>

      <div className="tarjeta">
        <h2>Monitoreo del modelo en operación</h2>
        <p className="subtitulo">
          Compara el error observado contra el de validación. El sistema señala
          la degradación; la decisión de reentrenar es humana (RF-29, RF-30).
        </p>

        {degradado.length > 0 && (
          <div className="aviso error" style={{ marginBottom: 16 }}>
            Señal de degradación en {degradado.length} de {monitoreo.length} días
            evaluados. El más reciente: {degradado[degradado.length - 1].fecha}.
            Requiere evaluar un reentrenamiento.
          </div>
        )}

        <table>
          <thead>
            <tr>
              <th>Fecha</th>
              <th>Versión</th>
              <th>Algoritmo</th>
              <th>Estado</th>
              <th className="numero">Error observado</th>
              <th className="numero">Error validación</th>
              <th className="numero">Ratio</th>
              <th>Diagnóstico</th>
            </tr>
          </thead>
          <tbody>
            {monitoreo.map((m) => (
              <tr key={m.fecha} style={{ cursor: 'default' }}>
                <td>{m.fecha}</td>
                <td>{m.versionModelo}</td>
                <td>{m.algoritmo}</td>
                <td>{m.estadoOperacion}</td>
                <td className="numero">{Number(m.errorObservado).toFixed(2)}</td>
                <td className="numero">{Number(m.errorValidacion).toFixed(2)}</td>
                <td className="numero">{Number(m.ratioDeriva).toFixed(2)}</td>
                <td>
                  {m.senalDegradacion
                    ? <span className="marca critica">{m.diagnostico}</span>
                    : m.diagnostico}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </>
  )
}

/**
 * Reentrenamiento a pedido (RF-18). Lanza el proceso por lotes del modelo y
 * muestra su avance; el resultado aparece en «Comparativo de modelos» al terminar.
 */
function Reentrenamiento({ hayDegradacion }) {
  const [estado, setEstado] = useState(null)
  const [error, setError] = useState(null)

  const consultar = () => api.estadoReentrenamiento().then(setEstado).catch((e) => setError(e.message))

  useEffect(() => { consultar() }, [])

  // Mientras corre, se consulta cada 3 segundos.
  useEffect(() => {
    if (!estado?.enCurso) return
    const t = setInterval(consultar, 3000)
    return () => clearInterval(t)
  }, [estado?.enCurso])

  async function iniciar() {
    setError(null)
    try {
      await api.reentrenar()
      await consultar()
    } catch (e) {
      setError(e.message)
    }
  }

  if (!estado) return null
  const termino = !estado.enCurso && estado.fin

  return (
    <div className="tarjeta">
      <div className="titulo-con-accion">
        <h2>Reentrenamiento del modelo</h2>
        <button className="principal" onClick={iniciar} disabled={!estado.configurado || estado.enCurso}>
          {estado.enCurso ? 'Reentrenando…' : 'Reentrenar ahora'}
        </button>
      </div>
      <p className="subtitulo">
        Corre el ciclo diario: completa los horarios de hoy + 7 días que aún no se capturaron (sin venta),
        carga los datos, entrena de nuevo el baseline y los candidatos con los datos definitivos y genera
        la predicción de los próximos 7 días (RF-18). Pasa a producción solo si supera al baseline (RN-11).
        {hayDegradacion && <b> Hay señal de degradación: se recomienda reentrenar.</b>}
      </p>

      {!estado.configurado && (
        <div className="aviso">
          No está configurado en este equipo. Para habilitarlo, inicie el backend con las variables
          CDS_ANALITICA_MODELADO (carpeta analitica\modelado) y CDS_PIPELINE_PASSWORD. También puede
          reentrenar por línea de comandos: <code>py entrenar_y_predecir.py</code>.
        </div>
      )}
      {error && <div className="aviso error" role="alert">{error}</div>}

      {estado.inicio && (
        <p className="sello">
          Última ejecución: {new Date(estado.inicio).toLocaleString('es-PE')} por {estado.solicitadoPor}
          {termino && <> · terminó {new Date(estado.fin).toLocaleString('es-PE')} ·{' '}
            {estado.codigoSalida === 0
              ? <b style={{ color: 'var(--bueno)' }}>correcta</b>
              : <b style={{ color: 'var(--critico)' }}>con error (código {estado.codigoSalida})</b>}</>}
        </p>
      )}
      {estado.ultimasLineas?.length > 0 && (
        <pre className="consola">{estado.ultimasLineas.join('\n')}</pre>
      )}
    </div>
  )
}
