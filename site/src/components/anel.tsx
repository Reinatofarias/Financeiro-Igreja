// Os 15 pontos em volta do símbolo da igreja. É o elemento que se repete no site.
export function Anel({ className = "", aceso }: { className?: string; aceso?: number }) {
  return (
    <svg viewBox="-100 -100 200 200" className={`anel ${className}`} aria-hidden>
      {Array.from({ length: 15 }, (_, i) => {
        const a = (i / 15) * 2 * Math.PI - Math.PI / 2;
        return <circle key={i} cx={(94 * Math.cos(a)).toFixed(2)} cy={(94 * Math.sin(a)).toFixed(2)} r="3.6" style={{ "--i": i } as React.CSSProperties} data-aceso={aceso === undefined ? undefined : i <= aceso} />;
      })}
    </svg>
  );
}
