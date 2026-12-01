/**
 * Elementos de marca: el logo de Cruz del Sur (public/logo-cruzdelsur.webp,
 * tomado de su web pública) y la constelación de la Cruz del Sur que se usa
 * como decoración en el acceso y en el encabezado de cada vista.
 */

export function Logo({ alto = 34, className = '' }) {
  return (
    <img
      src="/logo-cruzdelsur.webp"
      alt="Cruz del Sur"
      style={{ height: alto }}
      className={`logo ${className}`}
    />
  )
}

/** Estrella de cuatro puntas centrada en (x, y). */
function Estrella({ x, y, r, opacidad = 1 }) {
  const c = r * 0.18
  return (
    <path
      transform={`translate(${x} ${y})`}
      opacity={opacidad}
      d={`M0 ${-r} C${c} ${-c} ${c} ${-c} ${r} 0 C${c} ${c} ${c} ${c} 0 ${r}
          C${-c} ${c} ${-c} ${c} ${-r} 0 C${-c} ${-c} ${-c} ${-c} 0 ${-r}Z`}
    />
  )
}

/**
 * La Cruz del Sur: cuatro estrellas principales (Acrux, Mimosa, Gacrux,
 * Delta Crucis) y la pequeña Epsilon, más un polvo de estrellas tenue.
 */
export function Constelacion({ className = '' }) {
  const polvo = [
    [22, 30, 1.6], [70, 12, 1.2], [182, 26, 1.4], [205, 92, 1.1], [12, 120, 1.3],
    [60, 196, 1.2], [168, 210, 1.6], [214, 168, 1.2], [118, 236, 1.1], [38, 72, 1],
  ]
  return (
    <svg viewBox="0 0 230 250" className={`constelacion ${className}`} aria-hidden="true">
      <g fill="currentColor">
        {polvo.map(([x, y, r], i) => <circle key={i} cx={x} cy={y} r={r} opacity={0.45} />)}
        <Estrella x={112} y={34} r={17} />
        <Estrella x={50} y={110} r={14} />
        <Estrella x={172} y={124} r={12} />
        <Estrella x={104} y={208} r={20} />
        <Estrella x={142} y={160} r={7} opacidad={0.85} />
      </g>
    </svg>
  )
}
