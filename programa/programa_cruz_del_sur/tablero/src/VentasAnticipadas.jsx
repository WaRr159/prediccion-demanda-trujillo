import { useEffect, useMemo, useState } from 'react'
import { api } from './api.js'
import Exportar from './Exportar.jsx'

const numero = (valor) => Number(valor ?? 0)
const formato = (valor) => new Intl.NumberFormat('es-PE', { maximumFractionDigits: 1 }).format(valor)

/** Ventas anticipadas comparadas con la prediccion vigente (no son demanda final). */
export default function VentasAnticipadas() {
  const [filas, setFilas] = useState([])
  const [fecha, setFecha] = useState('')
  const [ruta, setRuta] = useState('')
  const [error, setError] = useState(null)
  const [cargando, setCargando] = useState(true)

  useEffect(() => {
    let vigente = true
    api.ventasAnticipadas()
      .then((ventas) => {
        if (!vigente) return
        setFilas(ventas)
        const hoy = new Date()
        const fechaHoy = `${hoy.getFullYear()}-${String(hoy.getMonth() + 1).padStart(2, '0')}-${String(hoy.getDate()).padStart(2, '0')}`
        setFecha(ventas.find((f) => f.fecha >= fechaHoy)?.fecha ?? ventas[0]?.fecha ?? '')
      })
      .catch((e) => vigente && setError(e.message))
      .finally(() => vigente && setCargando(false))
    return () => { vigente = false }
  }, [])

  const fechas = useMemo(() => [...new Set(filas.map((f) => f.fecha))], [filas])
  const rutas = useMemo(() => [...new Set(filas.map((f) => f.ruta))], [filas])
  const visibles = filas.filter((f) => (!fecha || f.fecha === fecha) && (!ruta || f.ruta === ruta))
  const resumen = visibles.reduce((total, f) => ({
    salidas: total.salidas + f.salidasCapturadas,
    boletos: total.boletos + f.boletosAnticipados,
    predichos: total.predichos + numero(f.demandaPredicha),
    celdasSinPrediccion: total.celdasSinPrediccion + (f.demandaPredicha == null ? 1 : 0),
  }), { salidas: 0, boletos: 0, predichos: 0, celdasSinPrediccion: 0 })

  return (
    <>
      <div className="aviso" style={{ marginBottom: 20 }}>
        Se muestran las salidas capturadas de la web pública de Cruz del Sur después del último corte
        de ventas definitivas. Los boletos son los vendidos al momento de la captura: no representan la
        demanda final ni sirven para medir la precisión del modelo. La comparación es por franja, tramo
        y servicio. Los días sin captura (horario completado con la plantilla semanal) no aparecen aquí.
      </div>

      <div className="filtros">
        <div className="campo">
          <label htmlFor="fecha-anticipada">Fecha de salida</label>
          <select
            id="fecha-anticipada"
            value={fecha}
            onChange={(e) => setFecha(e.target.value)}
            disabled={!fechas.length}
          >
            {!fechas.length
              ? <option value="">Sin ventas anticipadas</option>
              : fechas.map((f) => <option key={f} value={f}>{f}</option>)}
          </select>
        </div>
        <div className="campo">
          <label htmlFor="ruta-anticipada">Ruta</label>
          <select id="ruta-anticipada" value={ruta} onChange={(e) => setRuta(e.target.value)}>
            <option value="">Todas las rutas</option>
            {rutas.map((r) => <option key={r} value={r}>{r}</option>)}
          </select>
        </div>
      </div>

      {error && <div className="aviso error" role="alert">{error}</div>}

      <div className="resumen-anticipadas">
        <Indicador titulo="Salidas capturadas" valor={formato(resumen.salidas)} />
        <Indicador titulo="Boletos vendidos por anticipado" valor={formato(resumen.boletos)} />
        <Indicador titulo="Demanda predicha" valor={formato(resumen.predichos)} />
      </div>

      <div className="tarjeta">
        <div className="titulo-con-accion">
          <h2>{fecha ? `Ventas anticipadas del ${fecha}` : 'Ventas anticipadas cargadas'}</h2>
          <Exportar archivo={`ventas_anticipadas_${fecha || 'todas'}`} hojas={[{
            nombre: 'Ventas anticipadas',
            columnas: [
              { titulo: 'Fecha', campo: 'fecha' },
              { titulo: 'Franja', campo: 'franja' },
              { titulo: 'Ruta', campo: 'ruta' },
              { titulo: 'Tramo', campo: 'tramo', ancho: 28 },
              { titulo: 'Servicio', campo: 'servicio' },
              { titulo: 'Salidas', campo: 'salidasCapturadas' },
              { titulo: 'Boletos anticipados', campo: 'boletosAnticipados' },
              { titulo: 'Asientos comercializables', campo: 'asientosComercializables' },
              { titulo: 'Demanda predicha', campo: 'demandaPredicha' },
              { titulo: 'IC inferior', campo: 'icInferior' },
              { titulo: 'IC superior', campo: 'icSuperior' },
              { titulo: 'Boletos / predicción %', campo: porcentaje },
              { titulo: 'Generada', campo: 'generadaEn' },
            ],
            filas: visibles,
          }]} />
        </div>
        <p className="subtitulo">
          {cargando
            ? 'Cargando…'
            : `${visibles.length} franjas · ${resumen.celdasSinPrediccion} sin predicción vigente`}
        </p>

        <table>
          <thead>
            <tr>
              <th>Franja</th>
              <th>Ruta · tramo</th>
              <th>Servicio</th>
              <th className="numero">Salidas</th>
              <th className="numero">Boletos anticipados</th>
              <th className="numero">Predicción</th>
              <th className="numero">Diferencia*</th>
              <th className="numero">Vendido / predicho</th>
            </tr>
          </thead>
          <tbody>
            {visibles.map((f) => {
              const predicha = f.demandaPredicha == null ? null : numero(f.demandaPredicha)
              const vendidos = numero(f.boletosAnticipados)
              return (
                <tr key={`${f.fecha}-${f.franja}-${f.ruta}-${f.tramo}-${f.servicio}`}>
                  <td>{f.franja}</td>
                  <td><b>{f.ruta}</b> · {f.tramo}</td>
                  <td>{f.servicio}</td>
                  <td className="numero">{formato(f.salidasCapturadas)}</td>
                  <td className="numero">{formato(vendidos)}</td>
                  <td className="numero">{predicha == null ? '—' : formato(predicha)}</td>
                  <td className="numero">{predicha == null ? '—' : formato(predicha - vendidos)}</td>
                  <td className="numero">{predicha == null || predicha === 0 ? '—' : `${formato(vendidos / predicha * 100)} %`}</td>
                </tr>
              )
            })}
          </tbody>
        </table>
        {!cargando && visibles.length === 0 && (
          <div className="aviso">No hay ventas anticipadas para esos filtros.</div>
        )}
        <p className="sello">
          * Diferencia = demanda predicha menos boletos vendidos a la fecha de captura. No es el error
          del modelo; el valor final se conoce después del viaje.
        </p>
      </div>
    </>
  )
}

function porcentaje(fila) {
  const predicha = numero(fila.demandaPredicha)
  return predicha > 0 ? numero(fila.boletosAnticipados) / predicha * 100 : null
}

function Indicador({ titulo, valor }) {
  return (
    <div className="indicador-anticipadas">
      <span>{titulo}</span>
      <strong>{valor}</strong>
    </div>
  )
}
