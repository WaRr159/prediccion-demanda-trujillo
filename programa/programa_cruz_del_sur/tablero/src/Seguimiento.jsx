import { useEffect, useState } from 'react'
import { api } from './api.js'
import Exportar from './Exportar.jsx'

/**
 * Panel de seguimiento (SRS 9.1): jefatura de agencia y gerencia de operaciones.
 *
 * El indicador de adopción no se dibuja como gráfico: son dos semanas. Con dos
 * puntos, una cifra grande con su meta al lado se lee mejor que una línea.
 */
export default function Seguimiento() {
  const [adopcion, setAdopcion] = useState([])
  const [comparacion, setComparacion] = useState([])
  const [error, setError] = useState(null)
  const [cargando, setCargando] = useState(true)

  useEffect(() => {
    let vigente = true
    Promise.all([api.adopcion(), api.predichoVsReal()])
      .then(([a, c]) => { if (vigente) { setAdopcion(a); setComparacion(c) } })
      .catch((e) => vigente && setError(e.message))
      .finally(() => vigente && setCargando(false))
    return () => { vigente = false }
  }, [])

  if (cargando) return <div className="aviso">Cargando…</div>
  if (error) return <div className="aviso error" role="alert">{error}</div>

  const ultima = adopcion[adopcion.length - 1]
  const cumple = ultima && Number(ultima.adopcionPct) >= Number(ultima.metaPct)

  return (
    <>
      <div className="barra-acciones">
        <Exportar archivo="seguimiento" hojas={[
          {
            nombre: 'Adopción semanal (R-05)',
            columnas: [
              { titulo: 'Semana', campo: 'semana' },
              { titulo: 'Accionables', campo: 'recomendacionesAccionables' },
              { titulo: 'Decididas', campo: 'decisionesRegistradas' },
              { titulo: 'Pendientes', campo: 'pendientesDeDecision' },
              { titulo: 'Aceptadas', campo: 'aceptadas' },
              { titulo: 'Ajustadas', campo: 'ajustadas' },
              { titulo: 'Descartadas', campo: 'descartadas' },
              { titulo: 'Adopción %', campo: 'adopcionPct' },
              { titulo: 'Meta %', campo: 'metaPct' },
            ],
            filas: adopcion,
          },
          {
            nombre: 'Predicho vs real (R-04)',
            columnas: [
              { titulo: 'Fecha', campo: 'fecha' },
              { titulo: 'Franja', campo: 'franja' },
              { titulo: 'Ruta', campo: 'ruta' },
              { titulo: 'Tramo', campo: 'tramo', ancho: 24 },
              { titulo: 'Predicha', campo: 'demandaPredicha' },
              { titulo: 'Real', campo: 'demandaReal' },
              { titulo: 'Desviación', campo: 'desviacionAbsoluta' },
              { titulo: 'Desviación %', campo: 'desviacionPct' },
              { titulo: 'Censurada', campo: 'demandaCensurada' },
              { titulo: 'Advertencia', campo: 'advertencia', ancho: 60 },
            ],
            filas: comparacion,
          },
        ]} texto="Exportar todo a Excel" />
      </div>

      {ultima && (
        <div className="tarjeta">
          <h2>Adopción de las recomendaciones</h2>
          <p className="subtitulo">
            Semana del {ultima.semana} · proporción de recomendaciones accionables
            sobre las que el coordinador registró una decisión
          </p>

          <div className="cifras">
            <div className="cifra">
              <div className={`valor ${cumple ? 'bueno' : 'critico'}`}>
                {Number(ultima.adopcionPct).toFixed(1)} %
              </div>
              <div className="etiqueta-cifra">
                adopción · meta {Number(ultima.metaPct).toFixed(0)} %
              </div>
            </div>
            <div className="cifra">
              <div className="valor">{ultima.decisionesRegistradas}</div>
              <div className="etiqueta-cifra">
                decisiones de {ultima.recomendacionesAccionables} accionables
              </div>
            </div>
            <div className="cifra">
              <div className="valor">{ultima.pendientesDeDecision}</div>
              <div className="etiqueta-cifra">pendientes de decisión</div>
            </div>
          </div>

          <table style={{ marginTop: 18 }}>
            <thead>
              <tr>
                <th>Semana</th>
                <th className="numero">Accionables</th>
                <th className="numero">Decididas</th>
                <th className="numero">Aceptadas</th>
                <th className="numero">Ajustadas</th>
                <th className="numero">Descartadas</th>
                <th className="numero">Adopción</th>
              </tr>
            </thead>
            <tbody>
              {adopcion.map((s) => (
                <tr key={s.semana} style={{ cursor: 'default' }}>
                  <td>{s.semana}</td>
                  <td className="numero">{s.recomendacionesAccionables}</td>
                  <td className="numero">{s.decisionesRegistradas}</td>
                  <td className="numero">{s.aceptadas}</td>
                  <td className="numero">{s.ajustadas}</td>
                  <td className="numero">{s.descartadas}</td>
                  <td className="numero">{Number(s.adopcionPct).toFixed(1)} %</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      <div className="tarjeta">
        <h2>Demanda predicha frente a la observada</h2>
        <p className="subtitulo">
          Las salidas marcadas como demanda censurada se señalan: la venta
          registrada subestima la demanda real (RN-08).
        </p>

        <table>
          <thead>
            <tr>
              <th>Fecha</th>
              <th>Franja</th>
              <th>Ruta</th>
              <th>Tramo</th>
              <th className="numero">Predicha</th>
              <th className="numero">Real</th>
              <th className="numero">Desviación</th>
              <th>Nota</th>
            </tr>
          </thead>
          <tbody>
            {comparacion.slice(0, 25).map((c, i) => (
              <tr key={i} style={{ cursor: 'default' }}>
                <td>{c.fecha}</td>
                <td>{c.franja}</td>
                <td>{c.ruta}</td>
                <td>{c.tramo}</td>
                <td className="numero">{Number(c.demandaPredicha).toFixed(1)}</td>
                <td className="numero">{c.demandaReal}</td>
                <td className="numero">
                  {Number(c.desviacionAbsoluta).toFixed(1)}
                  {c.desviacionPct !== null && ` (${Number(c.desviacionPct).toFixed(1)} %)`}
                </td>
                <td>
                  {c.demandaCensurada && <span className="marca">censurada</span>}
                  {c.advertencia && <span className="apagado"> {c.advertencia}</span>}
                </td>
              </tr>
            ))}
          </tbody>
        </table>

        {comparacion.length > 25 && (
          <p className="sello">
            Se muestran las 25 más recientes de {comparacion.length} comparaciones.
          </p>
        )}
      </div>
    </>
  )
}
