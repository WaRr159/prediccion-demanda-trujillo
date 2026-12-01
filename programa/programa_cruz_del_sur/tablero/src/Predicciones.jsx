import { useEffect, useMemo, useState } from 'react'
import { api } from './api.js'
import GraficoDemanda from './GraficoDemanda.jsx'
import Exportar from './Exportar.jsx'

/** Pantalla de predicciones y panel de explicación (SRS 9.1, RF-21, RF-13). */
export default function Predicciones() {
  const [rutas, setRutas] = useState([])
  const [fecha, setFecha] = useState('')
  const [ruta, setRuta] = useState('')
  const [tramo, setTramo] = useState('')
  const [filas, setFilas] = useState([])
  const [seleccion, setSeleccion] = useState(null)
  const [factores, setFactores] = useState([])
  const [error, setError] = useState(null)
  const [cargando, setCargando] = useState(true)
  const [rango, setRango] = useState(null)

  // Arranque: rutas disponibles y una fecha que tenga datos. Se abre en el día
  // de hoy si ya tiene predicción; si no, en la última fecha predicha.
  useEffect(() => {
    let vigente = true
    Promise.all([api.rutas(), api.rangoDeFechas()])
      .then(([listaRutas, r]) => {
        if (!vigente) return
        setRutas(listaRutas)
        setRango(r)
        const elegibles = listaRutas.filter((x) => x.elegibleModelo)
        setRuta(elegibles[0]?.codigo ?? listaRutas[0]?.codigo ?? '')
        const hoy = fechaLocal(new Date())
        setFecha(r?.desde && r.desde <= hoy && hoy <= r.hasta ? hoy : (r?.hasta ?? ''))
      })
      .catch((e) => setError(e.message))
    return () => { vigente = false }
  }, [])

  // Cada cambio de filtro recarga. No se filtra en el navegador: la consulta
  // va a la base, que es donde está el índice.
  useEffect(() => {
    if (!fecha || !ruta) return
    let vigente = true
    setCargando(true)
    setError(null)
    api.predicciones({ fecha, ruta })
      .then((resultado) => {
        if (!vigente) return
        setFilas(resultado)
        setSeleccion(null)
        setFactores([])
      })
      .catch((e) => vigente && setError(e.message))
      .finally(() => vigente && setCargando(false))
    return () => { vigente = false }
  }, [fecha, ruta])

  // RN-04: salidas de esta fecha y ruta fuera de la ventana operativa. No
  // tienen predicción, pero existen: se avisa para que no parezcan omitidas.
  const [fueraDeVentana, setFueraDeVentana] = useState([])
  useEffect(() => {
    if (!fecha || !ruta) return
    let vigente = true
    api.fueraDeVentana(fecha, ruta)
      .then((r) => vigente && setFueraDeVentana(r))
      .catch(() => vigente && setFueraDeVentana([]))
    return () => { vigente = false }
  }, [fecha, ruta])

  // En el orden del recorrido: primero el tramo que sale de Trujillo.
  const tramos = useMemo(
    () => [...new Set(filas.map((f) => f.tramo))]
      .sort((a, b) => Number(!a.startsWith('Trujillo')) - Number(!b.startsWith('Trujillo'))),
    [filas],
  )

  // Si el tramo elegido no existe en el nuevo resultado, se vuelve al primero.
  // Si no hay ningún tramo, se limpia: dejarlo colgado haría que el subtítulo
  // del gráfico anunciara un tramo que no se está mostrando.
  useEffect(() => {
    if (tramos.length === 0) setTramo('')
    else if (!tramos.includes(tramo)) setTramo(tramos[0])
  }, [tramos, tramo])

  const filasDelTramo = useMemo(
    () => filas.filter((f) => f.tramo === tramo),
    [filas, tramo],
  )

  const rutaElegida = rutas.find((r) => r.codigo === ruta)
  const sello = filas[0]

  async function verFactores(fila) {
    setSeleccion(fila)
    setFactores([])
    try {
      setFactores(await api.factores(fila.idPrediccion))
    } catch (e) {
      setError(e.message)
    }
  }

  return (
    <>
      <div className="filtros">
        <div className="campo">
          <label htmlFor="fecha">Fecha</label>
          <input
            id="fecha"
            type="date"
            value={fecha}
            min={rango?.desde ?? undefined}
            max={rango?.hasta ?? undefined}
            onChange={(e) => setFecha(e.target.value)}
            title={rango?.hasta ? `Hay predicción hasta el ${formatoFecha(rango.hasta)}` : undefined}
          />
        </div>

        <div className="campo">
          <label htmlFor="ruta">Ruta</label>
          <select id="ruta" value={ruta} onChange={(e) => setRuta(e.target.value)}>
            {rutas.map((r) => (
              <option key={r.codigo} value={r.codigo}>
                {r.origen} – {r.destino}
                {!r.elegibleModelo ? ' (sin predicción)' : ''}
              </option>
            ))}
          </select>
        </div>

        {tramos.length > 1 && (
          <div className="campo">
            <label htmlFor="tramo">Tramo</label>
            <select id="tramo" value={tramo} onChange={(e) => setTramo(e.target.value)}>
              {tramos.map((t) => <option key={t} value={t}>{t}</option>)}
            </select>
          </div>
        )}
      </div>

      {error && <div className="aviso error" role="alert">{error}</div>}

      {rutaElegida && !rutaElegida.elegibleModelo && (
        <div className="aviso" style={{ marginBottom: 20 }}>
          {rutaElegida.mesesHistorial === 0
            ? <>Esta ruta todavía no tiene historial cargado, así que la regla
                RN-12 la deja fuera del modelo. El valor cero significa que el
                dato aún no se conoce, no que la ruta sea nueva: se calcula solo
                cuando se carguen sus ventas.</>
            : <>Esta ruta está excluida del modelo durante el piloto: su historial
                cargado cubre {rutaElegida.mesesHistorial} meses y la regla RN-12
                exige al menos 24.</>}
        </div>
      )}

      {fueraDeVentana.length > 0 && (
        <div className="aviso" style={{ marginBottom: 20 }}>
          {fueraDeVentana.length === 1 ? 'Una salida' : `${fueraDeVentana.length} salidas`} de
          esta fecha y ruta {fueraDeVentana.length === 1 ? 'queda' : 'quedan'} fuera de la ventana
          operativa 06:30–22:30 y no {fueraDeVentana.length === 1 ? 'tiene' : 'tienen'} predicción
          (RN-04): {fueraDeVentana.map((s) => `${s.hora} ${s.servicio}`).join(', ')}.
        </div>
      )}

      <div className="tarjeta">
        <h2>Demanda esperada por franja horaria</h2>
        <p className="subtitulo">
          {tramo || '—'} · línea: demanda predicha · banda: intervalo de confianza
        </p>

        {cargando
          ? <div className="aviso">Cargando…</div>
          : <GraficoDemanda filas={filasDelTramo} />}

        {sello && (
          <p className="sello">
            Generada el {new Date(sello.generadaEn).toLocaleString('es-PE')} ·
            modelo {sello.versionModelo} · horizonte {sello.diasHorizonte} días
          </p>
        )}
      </div>

      <div className="tarjeta">
        <div className="titulo-con-accion">
          <h2>Detalle por franja</h2>
          <Exportar archivo={`predicciones_${ruta}_${fecha}`} hojas={[{
            nombre: 'Predicciones',
            columnas: [
              { titulo: 'Fecha', campo: 'fecha' },
              { titulo: 'Franja', campo: 'franja' },
              { titulo: 'Ruta', campo: 'ruta' },
              { titulo: 'Tramo', campo: 'tramo', ancho: 24 },
              { titulo: 'Servicio', campo: 'servicio' },
              { titulo: 'Servicio de paso', campo: 'esServicioPaso' },
              { titulo: 'Demanda predicha', campo: 'demandaPredicha' },
              { titulo: 'IC inferior', campo: 'icInferior' },
              { titulo: 'IC superior', campo: 'icSuperior' },
              { titulo: 'Ocupación estimada %', campo: 'ocupacionEstimadaPct' },
              { titulo: 'Horizonte (días)', campo: 'diasHorizonte' },
              { titulo: 'Generada', campo: 'generadaEn', ancho: 22 },
              { titulo: 'Modelo', campo: 'versionModelo', ancho: 22 },
            ],
            filas,
          }]} />
        </div>
        <p className="subtitulo">
          Seleccione una fila para ver los factores que explican la predicción.
        </p>

        <table>
          <thead>
            <tr>
              <th>Franja</th>
              <th>Tramo</th>
              <th>Servicio</th>
              <th className="numero">Predicha</th>
              <th className="numero">Intervalo</th>
              <th className="numero">Ocupación</th>
            </tr>
          </thead>
          <tbody>
            {filas.map((f) => (
                <tr
                  key={f.idPrediccion}
                  aria-selected={seleccion?.idPrediccion === f.idPrediccion || undefined}
                  onClick={() => verFactores(f)}
                >
                  <td>{f.franja}</td>
                  <td>{f.tramo}</td>
                  <td>
                    {f.servicio}
                    {f.esServicioPaso && (
                      <span className="etiqueta" title="Servicio de paso: la capacidad se define en el origen; solo informativo (RN-05)"> paso</span>
                    )}
                  </td>
                  <td className="numero">{Number(f.demandaPredicha).toFixed(1)}</td>
                  <td className="numero">
                    {Number(f.icInferior).toFixed(1)} – {Number(f.icSuperior).toFixed(1)}
                  </td>
                  <td className="numero">{Number(f.ocupacionEstimadaPct).toFixed(1)} %</td>
                </tr>
            ))}
            {filas.length === 0 && !cargando && (
              <tr><td colSpan={6}>Sin predicciones para esta fecha y ruta.</td></tr>
            )}
          </tbody>
        </table>
      </div>

      {seleccion && (
        <div className="tarjeta">
          <h2>Por qué esta predicción</h2>
          <p className="subtitulo">
            {seleccion.franja} · {seleccion.tramo} · factores ordenados por contribución
          </p>

          {factores.length === 0
            ? <div className="aviso">Sin factores registrados para esta predicción.</div>
            : (
              <table>
                <thead>
                  <tr>
                    <th className="numero">#</th>
                    <th>Factor</th>
                    <th className="numero">Contribución (pasajeros)</th>
                    <th className="numero">Peso relativo</th>
                  </tr>
                </thead>
                <tbody>
                  {factores.map((f) => (
                    <tr key={f.orden} style={{ cursor: 'default' }}>
                      <td className="numero">{f.orden}</td>
                      <td>{f.nombre}</td>
                      <td className="numero">{formatoPasajeros(f.contribucion)}</td>
                      <td className="numero">
                        {Number(f.contribucionRelativaPct).toFixed(1)} %
                      </td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          {factores.length > 0 && (
            <p className="sello">
              Cuántos pasajeros suma (+) o resta (−) cada factor frente a un caso promedio.
              Es una aproximación: no se suman exactamente a la predicción.
            </p>
          )}
        </div>
      )}
    </>
  )
}

/** AAAA-MM-DD del día local (toISOString daría la fecha en UTC). */
function fechaLocal(d) {
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
}

function formatoFecha(iso) {
  const [a, m, d] = iso.split('-')
  return `${d}/${m}/${a}`
}

/** Un decimal y la unidad: con tres decimales ("8.652") parecía un número de miles. */
function formatoPasajeros(valor) {
  const n = Number(valor)
  const signo = n > 0 ? '+' : n < 0 ? '−' : ''
  return `${signo}${Math.abs(n).toLocaleString('es-PE', { minimumFractionDigits: 1, maximumFractionDigits: 1 })} pas.`
}
