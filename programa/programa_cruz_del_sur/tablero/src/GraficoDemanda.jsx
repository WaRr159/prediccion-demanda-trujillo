import {
  ComposedChart, Area, Line, XAxis, YAxis,
  CartesianGrid, Tooltip, ResponsiveContainer,
} from 'recharts'

/**
 * Demanda predicha por franja horaria para un tramo concreto.
 *
 * Una sola serie, así que no lleva leyenda: el título de la tarjeta la nombra.
 * La banda sombreada es el intervalo de confianza (RF-15); se dibuja debajo de
 * la línea con un paso claro del mismo tono, para que no compita con ella.
 *
 * El eje vertical NO empieza forzado en cero ni se recorta: lo fija Recharts
 * a partir de los datos, y como el intervalo se dibuja completo, la escala
 * siempre contiene la banda entera.
 */
export default function GraficoDemanda({ filas }) {
  const datos = filas.map((f) => ({
    franja: f.franja,
    predicha: Number(f.demandaPredicha),
    // Recharts dibuja un área entre dos valores si la clave es un par.
    intervalo: [Number(f.icInferior), Number(f.icSuperior)],
    ocupacion: Number(f.ocupacionEstimadaPct),
  }))

  if (datos.length === 0) {
    return <div className="aviso">No hay predicciones para esta combinación.</div>
  }

  return (
    <div style={{ width: '100%', height: 320 }}>
      <ResponsiveContainer>
        <ComposedChart data={datos} margin={{ top: 8, right: 12, bottom: 4, left: 0 }}>
          <CartesianGrid vertical={false} />

          <XAxis
            dataKey="franja"
            tickLine={false}
            interval="preserveStartEnd"
            minTickGap={16}
          />
          <YAxis
            tickLine={false}
            axisLine={false}
            width={44}
            label={{
              value: 'pasajeros',
              angle: -90,
              position: 'insideLeft',
              style: { fill: 'var(--tinta-apagada)', fontSize: 12 },
            }}
          />

          <Tooltip
            cursor={{ stroke: 'var(--eje)', strokeWidth: 1 }}
            content={<Sugerencia />}
          />

          <Area
            dataKey="intervalo"
            stroke="none"
            fill="var(--banda)"
            fillOpacity={0.55}
            isAnimationActive={false}
          />
          <Line
            dataKey="predicha"
            stroke="var(--serie-1)"
            strokeWidth={2}
            dot={{ r: 3, strokeWidth: 0, fill: 'var(--serie-1)' }}
            activeDot={{ r: 5, stroke: 'var(--superficie)', strokeWidth: 2 }}
            isAnimationActive={false}
          />
        </ComposedChart>
      </ResponsiveContainer>
    </div>
  )
}

function Sugerencia({ active, payload, label }) {
  if (!active || !payload?.length) return null
  const d = payload[0].payload
  return (
    <div className="sugerencia">
      <div className="titulo">{label}</div>
      <div className="fila">{d.predicha.toFixed(1)} pasajeros</div>
      <div className="fila">
        intervalo {d.intervalo[0].toFixed(1)} – {d.intervalo[1].toFixed(1)}
      </div>
      <div className="fila">ocupación estimada {d.ocupacion.toFixed(1)} %</div>
    </div>
  )
}
