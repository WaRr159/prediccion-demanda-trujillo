import { useEffect, useState } from 'react'
import { api } from './api.js'

const fechaHora = (v) => (v ? new Date(v).toLocaleString('es-PE', {
  day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit',
}) : '—')
const fecha = (v) => (v ? v.split('-').reverse().join('/') : '—')

/**
 * Antigüedad de los datos (RF-25, RNF-10): cuándo se cargaron, hasta qué fecha
 * son definitivos y cuándo se generó la última predicción. Va en todas las
 * vistas, debajo del título.
 */
export default function EstadoDatos() {
  const [estado, setEstado] = useState(null)

  useEffect(() => {
    let vigente = true
    api.estado().then((e) => vigente && setEstado(e)).catch(() => {})
    return () => { vigente = false }
  }, [])

  if (!estado) return null

  return (
    <div className="estado-datos" aria-label="Actualización de los datos">
      <span><b>Última carga de datos:</b> {fechaHora(estado.ultimaCarga)}
        {estado.estadoUltimaCarga && <span className="apagado"> ({estado.estadoUltimaCarga})</span>}</span>
      <span><b>Ventas definitivas hasta:</b> {fecha(estado.datosDefinitivosHasta)}</span>
      <span><b>Última predicción:</b> {fechaHora(estado.ultimaPrediccion)}
        {estado.modeloEnProduccion && <span className="apagado"> · modelo {estado.modeloEnProduccion}</span>}</span>
    </div>
  )
}
