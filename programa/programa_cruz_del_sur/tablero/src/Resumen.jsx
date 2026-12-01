import { useEffect, useMemo, useState } from 'react'
import {
  Bar, BarChart, CartesianGrid, Legend, ResponsiveContainer, Tooltip, XAxis, YAxis,
} from 'recharts'
import { Link } from 'react-router-dom'
import { api } from './api.js'

const numero = (v) => Number(v ?? 0)
const entero = (v) => new Intl.NumberFormat('es-PE', { maximumFractionDigits: 0 }).format(numero(v))
const DIAS = ['dom', 'lun', 'mar', 'mié', 'jue', 'vie', 'sáb']

/** "2026-11-12" → "mié 12/11" (sin pasar por Date en UTC, que correría el día). */
function etiquetaDia(iso) {
  const [a, m, d] = iso.split('-').map(Number)
  return `${DIAS[new Date(a, m - 1, d).getDay()]} ${String(d).padStart(2, '0')}/${String(m).padStart(2, '0')}`
}

const NOMBRE_ALERTA = {
  'alta demanda': 'Alta demanda',
  'baja demanda': 'Baja demanda',
  'disponibilidad insuficiente': 'Disponibilidad insuficiente',
}

/** Dashboard de la semana: hoy y los 7 días del horizonte (RN-10). */
export default function Resumen() {
  const [datos, setDatos] = useState(null)
  const [error, setError] = useState(null)

  useEffect(() => {
    let vigente = true
    api.resumen()
      .then((r) => vigente && setDatos(r))
      .catch((e) => vigente && setError(e.message))
    return () => { vigente = false }
  }, [])

  const dias = useMemo(() => (datos?.dias ?? []).map((d) => ({
    dia: etiquetaDia(d.fecha),
    predichos: d.pasajerosPredichos == null ? null : Math.round(numero(d.pasajerosPredichos)),
    vendidos: numero(d.boletosVendidos),
  })), [datos])

  const rutas = useMemo(() => (datos?.rutas ?? []).map((r) => ({
    ruta: r.destino, predichos: Math.round(numero(r.pasajerosPredichos)), ocupacion: numero(r.ocupacionPromedioPct),
  })), [datos])

  if (error) return <div className="aviso error" role="alert">{error}</div>
  if (!datos) return <div className="aviso">Cargando…</div>

  const ind = datos.indicadores
  const totalAlertas = datos.alertas.reduce((s, a) => s + a.total, 0)
  const faltan = !ind.ultimaFechaPredicha || ind.ultimaFechaPredicha < datos.hasta
  const sinVenta = dias.filter((d) => d.predichos != null && d.vendidos === 0).length

  return (
    <>
      {faltan && (
        <div className="aviso" style={{ marginBottom: 20 }}>
          {ind.ultimaFechaPredicha
            ? <>Hay predicciones solo hasta el {etiquetaDia(ind.ultimaFechaPredicha)}. </>
            : <>No hay predicciones para estos días. </>}
          El sistema lanza solo el ciclo diario al arrancar y cada hora cuando faltan días: en unos
          minutos estarán listas (recargue la página). También se puede pulsar «Reentrenar ahora» en
          Administración.
        </div>
      )}

      <div className="cifras" style={{ marginBottom: 20 }}>
        <Cifra valor={entero(ind.pasajerosHoy)} etiqueta={`Pasajeros previstos hoy (${etiquetaDia(datos.desde)})`} />
        <Cifra valor={entero(ind.pasajerosSemana)} etiqueta="Pasajeros previstos, próximos 7 días" />
        <Cifra valor={ind.ocupacionPromedioPct == null ? '—' : `${numero(ind.ocupacionPromedioPct).toFixed(1)} %`}
               etiqueta="Ocupación prevista promedio" />
        <Cifra valor={entero(totalAlertas)} etiqueta="Alertas activas en la semana"
               clase={totalAlertas > 0 ? 'critico' : ''} />
      </div>

      <div className="rejilla-resumen">
        <div className="tarjeta">
          <h2>Demanda por día</h2>
          <p className="subtitulo">
            Pasajeros previstos (todas las rutas y tramos) frente a los pasajes ya vendidos según la última captura
          </p>
          <div style={{ width: '100%', height: 280 }}>
            <ResponsiveContainer>
              <BarChart data={dias} margin={{ top: 8, right: 8, bottom: 4, left: 0 }}>
                <CartesianGrid vertical={false} />
                <XAxis dataKey="dia" tickLine={false} />
                <YAxis tickLine={false} axisLine={false} width={50} />
                <Tooltip formatter={(v) => entero(v)} />
                <Legend />
                <Bar dataKey="predichos" name="Previstos" fill="var(--azul)" radius={[4, 4, 0, 0]} isAnimationActive={false} />
                <Bar dataKey="vendidos" name="Ya vendidos" fill="var(--amarillo-2)" radius={[4, 4, 0, 0]} isAnimationActive={false} />
              </BarChart>
            </ResponsiveContainer>
          </div>
          {sinVenta > 0 && (
            <p className="sello">
              {sinVenta === 1 ? 'Un día no tiene' : `${sinVenta} días no tienen`} venta capturada: su programación
              se completó con la plantilla semanal y la predicción es solo la del modelo.
            </p>
          )}
        </div>

        <div className="tarjeta">
          <h2>Demanda por ruta</h2>
          <p className="subtitulo">Pasajeros previstos en los 8 días · ocupación promedio</p>
          <table>
            <thead>
              <tr><th>Destino</th><th className="numero">Pasajeros</th><th className="numero">Ocupación</th></tr>
            </thead>
            <tbody>
              {rutas.map((r) => (
                <tr key={r.ruta} style={{ cursor: 'default' }}>
                  <td>{r.ruta}</td>
                  <td className="numero">{entero(r.predichos)}</td>
                  <td className="numero">{r.ocupacion.toFixed(1)} %</td>
                </tr>
              ))}
              {rutas.length === 0 && <tr><td colSpan={3}>Sin predicciones.</td></tr>}
            </tbody>
          </table>
        </div>
      </div>

      <MapaCalor celdas={datos.mapaCalor} />

      <div className="rejilla-resumen">
        <div className="tarjeta">
          <h2>Alertas activas</h2>
          <p className="subtitulo">De hoy a {etiquetaDia(datos.hasta)}</p>
          {datos.alertas.length === 0
            ? <div className="aviso">No hay alertas activas en la semana.</div>
            : (
              <table>
                <thead>
                  <tr><th>Tipo</th><th className="numero">Activas</th><th className="numero">Sin decisión</th></tr>
                </thead>
                <tbody>
                  {datos.alertas.map((a) => (
                    <tr key={a.tipo} style={{ cursor: 'default' }}>
                      <td>{NOMBRE_ALERTA[a.tipo] ?? a.tipo}</td>
                      <td className="numero">{a.total}</td>
                      <td className="numero">{a.pendientesDeDecision}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            )}
          <p className="sello"><Link className="enlace" to="/alertas">Ir a la bandeja de alertas</Link> (coordinador de ruta)</p>
        </div>

        <div className="tarjeta">
          <h2>Modelo y datos</h2>
          <dl className="ficha">
            <dt>Modelo en uso</dt>
            <dd>{datos.modelo ? `${datos.modelo.algoritmo}${datos.modelo.esBaseline ? ' (modelo de referencia)' : ''}` : '—'}</dd>
            <dt>Error en prueba (WAPE)</dt>
            <dd>{datos.modelo?.wapePrueba == null ? '—' : `${numero(datos.modelo.wapePrueba).toFixed(2)} %`}</dd>
            <dt>Monitoreo</dt>
            <dd>{datos.modelo?.diagnostico ?? 'Sin registros de monitoreo'}</dd>
            <dt>Predicción generada</dt>
            <dd>{ind.generadaEn ? new Date(ind.generadaEn).toLocaleString('es-PE') : '—'}</dd>
            <dt>Ventas definitivas hasta</dt>
            <dd>{datos.corteDefinitivo ? etiquetaDia(datos.corteDefinitivo) : '—'}</dd>
            <dt>Adopción de recomendaciones</dt>
            <dd>
              {datos.adopcion?.adopcionPct == null
                ? 'Sin recomendaciones accionables todavía'
                : `${numero(datos.adopcion.adopcionPct).toFixed(1)} % (meta ${numero(datos.adopcion.metaPct).toFixed(0)} %)`}
            </dd>
          </dl>
        </div>
      </div>
    </>
  )
}

function Cifra({ valor, etiqueta, clase = '' }) {
  return (
    <div className="cifra">
      <div className={`valor ${clase}`}>{valor}</div>
      <div className="etiqueta-cifra">{etiqueta}</div>
    </div>
  )
}

/** Día × hora de salida. Solo tramos que salen de Trujillo, para no contar dos veces al que va a Lima. */
function MapaCalor({ celdas }) {
  const { fechas, horas, valor, max } = useMemo(() => {
    const fechas = [...new Set(celdas.map((c) => c.fecha))].sort()
    const horas = [...new Set(celdas.map((c) => c.hora.slice(0, 5)))].sort()
    const valor = new Map(celdas.map((c) => [`${c.fecha}|${c.hora.slice(0, 5)}`, numero(c.pasajerosPredichos)]))
    return { fechas, horas, valor, max: Math.max(1, ...valor.values()) }
  }, [celdas])

  return (
    <div className="tarjeta">
      <h2>¿A qué hora se concentra la demanda?</h2>
      <p className="subtitulo">
        Pasajeros previstos por día y hora de salida desde Trujillo · más oscuro = más pasajeros
      </p>
      {fechas.length === 0
        ? <div className="aviso">Sin predicciones para la semana.</div>
        : (
          <div className="mapa-calor" style={{ gridTemplateColumns: `76px repeat(${horas.length}, minmax(34px, 1fr))` }}>
            <div />
            {horas.map((h) => <div key={h} className="mapa-hora">{h}</div>)}
            {fechas.map((f) => (
              <div key={f} style={{ display: 'contents' }}>
                <div className="mapa-dia">{etiquetaDia(f)}</div>
                {horas.map((h) => {
                  const v = valor.get(`${f}|${h}`)
                  const t = v == null ? 0 : 0.08 + 0.92 * (v / max)
                  return (
                    <div
                      key={h}
                      className="mapa-celda"
                      title={v == null ? `${etiquetaDia(f)} ${h}: sin salidas` : `${etiquetaDia(f)} ${h}: ${entero(v)} pasajeros`}
                      style={{
                        background: v == null ? 'transparent' : `color-mix(in srgb, var(--marino) ${Math.round(t * 100)}%, #eef4fb)`,
                        color: t > 0.55 ? '#fff' : 'var(--tinta-2)',
                      }}
                    >
                      {v == null ? '' : entero(v)}
                    </div>
                  )
                })}
              </div>
            ))}
          </div>
        )}
    </div>
  )
}
