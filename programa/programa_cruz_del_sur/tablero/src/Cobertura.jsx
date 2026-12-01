import { useEffect, useState } from 'react'
import { api } from './api.js'
import Exportar from './Exportar.jsx'

/**
 * Capacidad y cobertura: reportes R-10 (cobertura de rutas, RN-12) y R-09
 * (demanda censurada, RN-08). Jefatura, gerencia y responsable de datos.
 *
 * R-10 va primero porque responde la pregunta previa: qué rutas cubre el
 * modelo. R-09 se ordena de mayor a menor censura, que es lo que importa.
 */
export default function Cobertura() {
  const [rutas, setRutas] = useState([])
  const [censura, setCensura] = useState([])
  const [filtroRuta, setFiltroRuta] = useState('')
  const [error, setError] = useState(null)
  const [cargando, setCargando] = useState(true)

  useEffect(() => {
    let vigente = true
    Promise.all([api.coberturaRutas(), api.censura()])
      .then(([r, c]) => { if (vigente) { setRutas(r); setCensura(c) } })
      .catch((e) => vigente && setError(e.message))
      .finally(() => vigente && setCargando(false))
    return () => { vigente = false }
  }, [])

  if (cargando) return <div className="aviso">Cargando…</div>
  if (error) return <div className="aviso error" role="alert">{error}</div>

  const elegibles = rutas.filter((r) => r.elegibleModelo).length
  const umbral = rutas[0] ? Number(rutas[0].umbralMeses).toFixed(0) : '—'
  const rutasConCensura = [...new Set(censura.map((c) => c.ruta))]
  const filas = filtroRuta ? censura.filter((c) => c.ruta === filtroRuta) : censura

  return (
    <>
      <div className="barra-acciones">
        <Exportar archivo="capacidad_y_cobertura" hojas={[
          {
            nombre: 'Cobertura de rutas (R-10)',
            columnas: [
              { titulo: 'Ruta', campo: 'ruta' },
              { titulo: 'Origen', campo: 'origen' },
              { titulo: 'Destino', campo: 'destino' },
              { titulo: 'Meses de historial', campo: 'mesesHistorial' },
              { titulo: 'Umbral (meses)', campo: 'umbralMeses' },
              { titulo: 'Elegible', campo: 'elegibleModelo' },
              { titulo: 'Activa', campo: 'activa' },
              { titulo: 'Tramos', campo: 'tramos' },
              { titulo: 'Motivo', campo: 'motivo', ancho: 44 },
            ],
            filas: rutas,
          },
          {
            nombre: 'Demanda censurada (R-09)',
            columnas: [
              { titulo: 'Ruta', campo: 'ruta' },
              { titulo: 'Tramo', campo: 'tramo', ancho: 24 },
              { titulo: 'Franja', campo: 'franja' },
              { titulo: 'Salidas', campo: 'salidasTotales' },
              { titulo: 'Censuradas', campo: 'salidasCensuradas' },
              { titulo: '% censura', campo: 'censuraPct' },
              { titulo: 'Ocupación promedio %', campo: 'ocupacionPromedioPct' },
              { titulo: 'Boletos vendidos', campo: 'boletosVendidos' },
            ],
            filas: censura,
          },
        ]} texto="Exportar todo a Excel" />
      </div>

      <div className="tarjeta">
        <h2>Cobertura de rutas del modelo (R-10)</h2>
        <p className="subtitulo">
          Una ruta entra al modelo si tiene al menos {umbral} meses de historial
          cargado (RN-12). Cero meses significa que el dato aún no se conoce.
        </p>

        <div className="cifras" style={{ marginBottom: 18 }}>
          <div className="cifra">
            <div className="valor">{elegibles} de {rutas.length}</div>
            <div className="etiqueta-cifra">rutas cubiertas por el modelo</div>
          </div>
          <div className="cifra">
            <div className={`valor ${rutas.length - elegibles > 0 ? 'critico' : 'bueno'}`}>
              {rutas.length - elegibles}
            </div>
            <div className="etiqueta-cifra">rutas excluidas</div>
          </div>
        </div>

        <table>
          <thead>
            <tr>
              <th>Ruta</th>
              <th>Origen – destino</th>
              <th className="numero">Meses de historial</th>
              <th className="numero">Tramos</th>
              <th>Activa</th>
              <th>Motivo</th>
            </tr>
          </thead>
          <tbody>
            {rutas.map((r) => (
              <tr key={r.ruta} style={{ cursor: 'default' }}>
                <td>{r.ruta}</td>
                <td>{r.origen} – {r.destino}</td>
                <td className="numero">{r.mesesHistorial}</td>
                <td className="numero">{r.tramos}</td>
                <td>{r.activa ? 'sí' : 'no'}</td>
                <td>
                  {r.elegibleModelo
                    ? r.motivo
                    : <span className="marca critica">{r.motivo}</span>}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>

      <div className="tarjeta">
        <h2>Demanda censurada por ruta, tramo y franja (R-09)</h2>
        <p className="subtitulo">
          Una salida está censurada cuando la venta llegó al tope de capacidad:
          la demanda real fue mayor que lo vendido (RN-08). Ordenado de mayor a
          menor censura.
        </p>

        <div className="filtros">
          <div className="campo">
            <label htmlFor="ruta-censura">Ruta</label>
            <select id="ruta-censura" value={filtroRuta} onChange={(e) => setFiltroRuta(e.target.value)}>
              <option value="">Todas</option>
              {rutasConCensura.map((r) => <option key={r} value={r}>{r}</option>)}
            </select>
          </div>
        </div>

        <table>
          <thead>
            <tr>
              <th>Ruta</th>
              <th>Tramo</th>
              <th>Franja</th>
              <th className="numero">Salidas</th>
              <th className="numero">Censuradas</th>
              <th className="numero">% censura</th>
              <th className="numero">Ocupación promedio</th>
              <th className="numero">Boletos vendidos</th>
            </tr>
          </thead>
          <tbody>
            {filas.map((c) => (
              <tr key={`${c.ruta}|${c.tramo}|${c.franja}`} style={{ cursor: 'default' }}>
                <td>{c.ruta}</td>
                <td>{c.tramo}</td>
                <td>{c.franja}</td>
                <td className="numero">{c.salidasTotales.toLocaleString('es-PE')}</td>
                <td className="numero">{c.salidasCensuradas.toLocaleString('es-PE')}</td>
                <td className="numero">{Number(c.censuraPct).toFixed(1)} %</td>
                <td className="numero">
                  {c.ocupacionPromedioPct === null ? '—' : `${Number(c.ocupacionPromedioPct).toFixed(1)} %`}
                </td>
                <td className="numero">{c.boletosVendidos.toLocaleString('es-PE')}</td>
              </tr>
            ))}
            {filas.length === 0 && (
              <tr><td colSpan={8}>Sin salidas registradas.</td></tr>
            )}
          </tbody>
        </table>
      </div>
    </>
  )
}
