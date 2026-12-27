/** Logo do setor como silhueta, para acompanhar a cor de onde aparece. */
export const SetorLogo = ({ id }: { id: string }) => <span className="setor-logo" style={{ "--logo": `url(/setores/${id}.webp)` } as React.CSSProperties} aria-hidden />;
