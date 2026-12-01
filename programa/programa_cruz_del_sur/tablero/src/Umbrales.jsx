import { useEffect, useState } from 'react'
import { api } from './api.js'
import Exportar from './Exportar.jsx'

/** Qué significa cada parámetro, en palabras del usuario. Sale de la hoja «Reglas de negocio». */
const DESCRIPCION = {
  'RN-06|umbral_baja_demanda_pct': ['Baja demanda', 'Alerta si la ocupación proyectada queda por debajo de este % de la capacidad.', '%'],
  'RN-07|umbral_alta_demanda_pct': ['Alta demanda', 'Alerta si la demanda proyectada alcanza este % del promedio histórico de la franja.', '%'],
  'RN-08|umbral_censura_pct': ['Demanda censurada', 'Una salida con ocupación igual o mayor se marca como censurada; también dispara la alerta de disponibilidad en servicios de paso. Fijo en el tablero: la marca se guarda al cargar los datos, cambiarlo exige recargar.', '%'],
  'MON|umbral_deriva': ['Deriva del modelo', 'Señal de degradación si el error observado supera este múltiplo del error de validación.', '×'],
  'RN-10|horizonte_maximo_dias': ['Horizonte de predicción', 'Días hacia adelante. Fijo: también lo impone una restricción de la base.', 'días'],
  'RN-12|meses_historial_minimo': ['Historial mínimo', 'Meses de historial para que una ruta entre al modelo. Fijo: cambia el alcance del modelo.', 'meses'],
  'DAT|fecha_corte_definitiva_aammdd': ['Ventas definitivas hasta', 'Lo actualiza el proceso de carga (AAMMDD). Lo posterior son ventas anticipadas.', ''],
}

/**
 * Configuración de umbrales (RF-22): gerencia de operaciones y responsable de
 * datos e IA. Un cambio no sobrescribe: cierra la vigencia del valor anterior y
 * abre la del nuevo, así queda trazado con qué umbral se generó cada alerta.
 */
export default function Umbrales() {
  const [filas, setFilas] = useState([])
  const [error, setError] = useState(null)
  const [aviso, setAviso] = useState(null)
  const [editando, setEditando] = useState(null)
  const [valor, setValor] = useState('')
  const [recarga, setRecarga] = useState(0)

  useEffect(() => {
    let vigente = true
    api.umbrales()
      .then((r) => vigente && setFilas(r))
      .catch((e) => vigente && setError(e.message))
    return () => { vigente = false }
  }, [recarga])

  const vigentes = filas.filter((f) => !f.umbral.vigenteHasta)
  const historial = filas.map((f) => f.umbral)

  async function guardar(u) {
    setError(null)
    setAviso(null)
    try {
      const r = await api.cambiarUmbral(u.codRegla, u.nombreParametro, valor)
      setAviso(r.mensaje)
      setEditando(null)
      setRecarga((n) => n + 1)
    } catch (e) {
      setError(e.message)
    }
  }

  return (
    <>
      {error && <div className="aviso error" role="alert" style={{ marginBottom: 16 }}>{error}</div>}
      {aviso && <div className="aviso" role="status" style={{ marginBottom: 16 }}>{aviso}</div>}

      <div className="tarjeta">
        <h2>Umbrales vigentes</h2>
        <p className="subtitulo">
          Un cambio se aplica a las alertas que se generen desde ese momento; las ya emitidas conservan
          el umbral con el que se evaluaron.
        </p>
        <table>
          <thead>
            <tr>
              <th>Regla</th>
              <th>Parámetro</th>
              <th className="numero">Valor</th>
              <th>Vigente desde</th>
              <th></th>
            </tr>
          </thead>
          <tbody>
            {vigentes.map(({ umbral: u, editable }) => {
              const [titulo, explicacion, unidad] = DESCRIPCION[`${u.codRegla}|${u.nombreParametro}`]
                ?? [u.nombreParametro, '', '']
              const abierto = editando === u.id
              return (
                <tr key={u.id} style={{ cursor: 'default' }}>
                  <td><span className="marca">{u.codRegla}</span></td>
                  <td>
                    <b>{titulo}</b>
                    <div className="apagado">{explicacion}</div>
                  </td>
                  <td className="numero">
                    {abierto
                      ? <input type="number" step="any" value={valor} style={{ width: 110 }}
                               aria-label={`Nuevo valor de ${titulo}`}
                               onChange={(e) => setValor(e.target.value)} />
                      : <>{Number(u.valor)} {unidad}</>}
                  </td>
                  <td>{new Date(u.vigenteDesde).toLocaleString('es-PE')}</td>
                  <td>
                    {!editable ? <span className="apagado">fijo</span>
                      : abierto
                        ? <span style={{ display: 'flex', gap: 6 }}>
                            <button className="principal" onClick={() => guardar(u)}>Guardar</button>
                            <button className="plano" onClick={() => setEditando(null)}>Cancelar</button>
                          </span>
                        : <button className="plano" onClick={() => { setEditando(u.id); setValor(String(Number(u.valor))); setAviso(null); setError(null) }}>
                            Cambiar
                          </button>}
                  </td>
                </tr>
              )
            })}
          </tbody>
        </table>
      </div>

      <div className="tarjeta">
        <div className="titulo-con-accion">
          <h2>Historial de cambios</h2>
          <Exportar archivo="umbrales" hojas={[{
            nombre: 'Historial de umbrales',
            columnas: [
              { titulo: 'Regla', campo: 'codRegla' },
              { titulo: 'Parámetro', campo: 'nombreParametro', ancho: 32 },
              { titulo: 'Valor', campo: 'valor' },
              { titulo: 'Vigente desde', campo: 'vigenteDesde', ancho: 22 },
              { titulo: 'Vigente hasta', campo: 'vigenteHasta', ancho: 22 },
            ],
            filas: historial,
          }]} />
        </div>
        <p className="subtitulo">Ningún valor se borra: cada cambio cierra la vigencia del anterior.</p>
        <table>
          <thead>
            <tr><th>Regla</th><th>Parámetro</th><th className="numero">Valor</th><th>Desde</th><th>Hasta</th></tr>
          </thead>
          <tbody>
            {historial.map((u) => (
              <tr key={u.id} style={{ cursor: 'default' }}>
                <td>{u.codRegla}</td>
                <td>{u.nombreParametro}</td>
                <td className="numero">{Number(u.valor)}</td>
                <td>{new Date(u.vigenteDesde).toLocaleString('es-PE')}</td>
                <td>{u.vigenteHasta ? new Date(u.vigenteHasta).toLocaleString('es-PE') : <b>vigente</b>}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </>
  )
}
