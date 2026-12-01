import { useEffect, useMemo, useState } from 'react'
import {
  Bar, CartesianGrid, Cell, ComposedChart, Legend, Line, ResponsiveContainer,
  Tooltip, XAxis, YAxis,
} from 'recharts'
import { api } from './api.js'
import Exportar from './Exportar.jsx'

const numero = (valor) => Number(valor ?? 0)
const formato = (valor) => new Intl.NumberFormat('es-PE', { maximumFractionDigits: 1 }).format(valor)
/** "2026-11-10" → "10/11/2026", como en el resto del tablero. */
const formatoFecha = (iso) => (iso ? iso.split('-').reverse().join('/') : '')

// RN-04: ventana operativa 06:30–22:30. Las franjas que empiezan fuera de ella
// (04:30, 22:30…) tienen salidas registradas pero el modelo no las predice.
const fueraDeVentana = (hora) => hora < '06:30' || hora >= '22:30'

/** Volumen de pasajeros por franja, sumando todas las rutas y sus tramos. */
export default function PasajerosPorHora() {
  const [fechas, setFechas] = useState([])
  const [fecha, setFecha] = useState('')
  const [filas, setFilas] = useState([])
  const [error, setError] = useState(null)
  const [cargandoFechas, setCargandoFechas] = useState(true)
  const [cargando, setCargando] = useState(false)

  useEffect(() => {
    let vigente = true
    api.fechasPasajerosPorHora()
      .then((disponibles) => {
        if (!vigente) return
        setFechas(disponibles)
        const hoy = new Date()
        const hoyTexto = `${hoy.getFullYear()}-${String(hoy.getMonth() + 1).padStart(2, '0')}-${String(hoy.getDate()).padStart(2, '0')}`
        setFecha(disponibles.find((f) => f >= hoyTexto) ?? disponibles[disponibles.length - 1] ?? '')
      })
      .catch((e) => vigente && setError(e.message))
      .finally(() => vigente && setCargandoFechas(false))
    return () => { vigente = false }
  }, [])

  useEffect(() => {
    if (!fecha) return undefined
    let vigente = true
    setCargando(true)
    setError(null)
    api.pasajerosPorHora(fecha)
      .then((datos) => vigente && setFilas(datos))
      .catch((e) => vigente && setError(e.message))
      .finally(() => vigente && setCargando(false))
    return () => { vigente = false }
  }, [fecha])

  const datos = useMemo(() => filas.map((f) => {
    const hora = f.horaInicio.slice(0, 5)
    const predichos = f.pasajerosPredichos == null ? null : numero(f.pasajerosPredichos)
    return {
      ...f,
      hora,
      predichos,
      registrados: f.boletosRegistrados == null ? null : numero(f.boletosRegistrados),
      fueraVentana: predichos == null && fueraDeVentana(hora),
    }
  }), [filas])
  const hayFueraDeVentana = datos.some((f) => f.fueraVentana)

  const resumen = datos.reduce((acum, f) => ({
    predichos: acum.predichos + numero(f.predichos),
    registrados: acum.registrados + numero(f.registrados),
    franjas: acum.franjas + 1,
  }), { predichos: 0, registrados: 0, franjas: 0 })

  const mayor = datos.reduce((max, fila) =>
    fila.registrados != null && (!max || fila.registrados > max.registrados) ? fila : max, null)
  const tipoRegistro = datos[0]?.esAnticipada ? 'boletos anticipados' : 'ventas definitivas'
  const encabezadoRegistro = datos[0]?.esAnticipada ? 'Boletos anticipados' : 'Pasajeros registrados'

  return (
    <>
      <div className="aviso" style={{ marginBottom: 20 }}>
        Vista por hora que suma los boletos registrados y las predicciones de todas las rutas y todos
        sus tramos. Como el modelo trabaja por tramo, un pasajero que viaja por varios tramos puede
        contarse más de una vez: el total representa volumen de pasajeros por tramo, no personas únicas.
        {datos[0]?.esAnticipada && ' Los boletos de esta fecha son anticipados y no equivalen a ventas finales.'}
      </div>

      <div className="filtros">
        <div className="campo">
          <label htmlFor="fecha-pasajeros-hora">Fecha</label>
          <select
            id="fecha-pasajeros-hora"
            value={fecha}
            onChange={(e) => setFecha(e.target.value)}
            disabled={!fechas.length}
          >
            {!fechas.length
              ? <option value="">Sin fechas disponibles</option>
              : fechas.map((f) => <option key={f} value={f}>{formatoFecha(f)}</option>)}
          </select>
        </div>
      </div>

      {error && <div className="aviso error" role="alert">{error}</div>}

      <div className="resumen-anticipadas">
        <Indicador titulo="Pasajeros predichos (total horario)" valor={formato(resumen.predichos)} />
        <Indicador titulo={`${encabezadoRegistro} (total horario)`} valor={formato(resumen.registrados)} />
        <Indicador titulo="Franjas con datos" valor={formato(resumen.franjas)} />
      </div>

      <div className="tarjeta">
        <div className="titulo-con-accion">
          <h2>{fecha ? `Pasajeros por hora · ${formatoFecha(fecha)}` : 'Pasajeros por hora'}</h2>
          <Exportar archivo={`pasajeros_por_hora_${fecha || 'sin_fecha'}`} hojas={[{
            nombre: 'Pasajeros por hora',
            columnas: [
              { titulo: 'Fecha', campo: 'fecha' },
              { titulo: 'Hora', campo: (f) => f.horaInicio?.slice(0, 5) },
              { titulo: 'Franja', campo: 'franja' },
              { titulo: 'Pasajeros predichos', campo: 'pasajerosPredichos' },
              { titulo: encabezadoRegistro, campo: 'boletosRegistrados' },
              { titulo: 'Tipo de venta', campo: (f) => f.esAnticipada ? 'Anticipada' : 'Definitiva' },
            ],
            filas,
          }]} />
        </div>
        <p className="subtitulo">
          {cargandoFechas || cargando
            ? 'Cargando…'
            : `${resumen.franjas} franjas horarias · todos los servicios y rutas`}
        </p>

        {datos.length > 0 ? (
          <div style={{ width: '100%', height: 360 }}>
            <ResponsiveContainer>
              <ComposedChart data={datos} margin={{ top: 8, right: 12, bottom: 4, left: 0 }}>
                <CartesianGrid vertical={false} />
                <XAxis dataKey="hora" tickLine={false} interval={0} tick={<HoraEje datos={datos} />} />
                <YAxis
                  tickLine={false}
                  axisLine={false}
                  width={55}
                  label={{
                    value: 'pasajeros por tramo',
                    angle: -90,
                    position: 'insideLeft',
                    style: { fill: 'var(--tinta-apagada)', fontSize: 12 },
                  }}
                />
                <Tooltip content={<Sugerencia tituloRegistro={tipoRegistro} />} />
                <Legend />
                <Bar
                  dataKey="registrados"
                  name={encabezadoRegistro}
                  fill="var(--azul)"
                  radius={[4, 4, 0, 0]}
                  isAnimationActive={false}
                >
                  {datos.map((f) => (
                    <Cell key={f.hora} fill={f.fueraVentana ? 'var(--eje)' : 'var(--azul)'} />
                  ))}
                </Bar>
                {/* El eje solo muestra las horas con salidas (de 07:30 salta a 18:30):
                    la línea une franjas con salidas, no indica demanda entre ellas.
                    Se corta en las franjas sin predicción (fuera de ventana). */}
                <Line
                  dataKey="predichos"
                  name="Demanda predicha"
                  stroke="var(--naranja)"
                  strokeWidth={2}
                  dot={{ r: 3 }}
                  connectNulls={false}
                  isAnimationActive={false}
                />
              </ComposedChart>
            </ResponsiveContainer>
          </div>
        ) : (
          !cargando && <div className="aviso">No hay pasajeros registrados ni predicciones para esta fecha.</div>
        )}

        {hayFueraDeVentana && (
          <p className="sello">
            * Barras grises: salidas fuera de la ventana operativa 06:30–22:30. Están programadas y
            tienen venta, pero el modelo no las predice (RN-04). El eje muestra solo las horas con
            salidas.
          </p>
        )}
        {mayor && (
          <p className="sello">
            Mayor volumen registrado: {formato(mayor.registrados)} pasajeros por tramo a las {mayor.hora}.
          </p>
        )}
      </div>
    </>
  )
}

function Sugerencia({ active, payload, label, tituloRegistro }) {
  if (!active || !payload?.length) return null
  const fila = payload[0].payload
  return (
    <div className="sugerencia">
      <div className="titulo">{fila.franja || label}</div>
      <div className="fila">
        {fila.registrados == null ? 'Sin registro' : `${formato(fila.registrados)} ${tituloRegistro}`}
      </div>
      <div className="fila">
        {fila.predichos != null
          ? `${formato(fila.predichos)} pasajeros predichos`
          : fila.fueraVentana ? 'Fuera de la ventana operativa: sin predicción (RN-04)' : 'Sin predicción'}
      </div>
    </div>
  )
}

/** Hora del eje; las franjas fuera de la ventana operativa llevan * y van en gris. */
function HoraEje({ x, y, payload, datos }) {
  const fuera = datos.find((f) => f.hora === payload.value)?.fueraVentana
  return (
    <text x={x} y={y + 14} textAnchor="middle" fontSize={12}
          fill={fuera ? 'var(--tinta-apagada)' : 'var(--tinta-2)'}>
      {payload.value}{fuera ? '*' : ''}
    </text>
  )
}

function Indicador({ titulo, valor }) {
  return (
    <div className="indicador-anticipadas">
      <span>{titulo}</span>
      <strong>{valor}</strong>
    </div>
  )
}
