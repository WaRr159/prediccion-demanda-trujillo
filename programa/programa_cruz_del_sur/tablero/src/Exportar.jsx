import { useState } from 'react'

/**
 * Botón de exportación a hoja de cálculo (RF-27).
 *
 * Exporta exactamente lo que la pantalla tiene cargado, una hoja por tabla.
 * exceljs se carga recién al pulsar el botón: así no pesa en la carga inicial
 * del tablero.
 *
 * hojas: [{ nombre, columnas: [{ titulo, campo, ancho? }], filas: [...] }]
 * Un campo puede ser el nombre de una propiedad o una función (fila) => valor.
 */
export default function Exportar({ archivo, hojas, texto = 'Exportar a Excel' }) {
  const [trabajando, setTrabajando] = useState(false)
  const [error, setError] = useState(null)
  const vacio = hojas.every((h) => h.filas.length === 0)

  async function exportar() {
    setTrabajando(true)
    setError(null)
    try {
      const { default: ExcelJS } = await import('exceljs')
      const libro = new ExcelJS.Workbook()
      libro.creator = 'Predicción de Demanda — Cruz del Sur'
      libro.created = new Date()

      for (const hoja of hojas) {
        // Excel no admite estos caracteres en el nombre de una hoja (máx. 31).
        const ws = libro.addWorksheet(hoja.nombre.replace(/[\\/?*[\]:]/g, ' ').slice(0, 31))
        ws.columns = hoja.columnas.map((c, i) => ({
          header: c.titulo,
          key: `c${i}`,
          width: c.ancho ?? Math.max(12, c.titulo.length + 2),
        }))
        ws.getRow(1).font = { bold: true }
        ws.views = [{ state: 'frozen', ySplit: 1 }]
        for (const fila of hoja.filas) {
          ws.addRow(Object.fromEntries(hoja.columnas.map((c, i) => [`c${i}`, valor(fila, c.campo)])))
        }
      }

      const datos = await libro.xlsx.writeBuffer()
      const blob = new Blob([datos], {
        type: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      })
      const enlace = document.createElement('a')
      enlace.href = URL.createObjectURL(blob)
      enlace.download = `${archivo}_${new Date().toISOString().slice(0, 10)}.xlsx`
      enlace.click()
      URL.revokeObjectURL(enlace.href)
    } catch (e) {
      setError('No se pudo generar el archivo: ' + e.message)
    } finally {
      setTrabajando(false)
    }
  }

  return (
    <span className="exportar">
      <button className="plano" onClick={exportar} disabled={trabajando || vacio}
              title={vacio ? 'No hay datos para exportar' : 'Descargar como hoja de cálculo (.xlsx)'}>
        {trabajando ? 'Generando…' : texto}
      </button>
      {error && <span className="apagado"> {error}</span>}
    </span>
  )
}

function valor(fila, campo) {
  const v = typeof campo === 'function' ? campo(fila) : fila[campo]
  if (v === null || v === undefined) return null
  // Los decimales llegan como texto desde la API (BigDecimal): se pasan a número
  // para que Excel pueda sumarlos y ordenarlos.
  if (typeof v === 'string' && /^-?\d+(\.\d+)?$/.test(v)) return Number(v)
  if (typeof v === 'boolean') return v ? 'sí' : 'no'
  return v
}
