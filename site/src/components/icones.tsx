const P: Record<string, React.ReactNode> = {
  entrar: <><circle cx="12" cy="8" r="4" /><path d="M4.5 20.5c1-4 4-6 7.5-6s6.5 2 7.5 6" /></>,
  instagram: <><rect x="3" y="3" width="18" height="18" rx="5" /><circle cx="12" cy="12" r="4.2" /><circle cx="17.3" cy="6.7" r=".6" fill="currentColor" /></>,
  youtube: <><rect x="2" y="5" width="20" height="14" rx="4" /><path d="m10 9 5 3-5 3V9Z" fill="currentColor" /></>,
  spotify: <><circle cx="12" cy="12" r="9.5" /><path d="M7 9.6c3.600-1 7.300-.6 10.200 1M7.600 12.700c3-.8 5.900-.4 8.300.9M8.200 15.600c2.300-.6 4.500-.3 6.400.7" /></>,
  facebook: <path d="M14 21v-7h3l.5-3.5H14V8.3c0-1 .4-1.8 1.9-1.8h1.7V3.3S16.2 3 14.9 3C12.2 3 10.5 4.7 10.5 7.700v2.800h-3V14h3v7" />,
  whatsapp: <><path d="M3.5 20.5 4.8 16A8.5 8.5 0 1 1 8 19.200l-4.5 1.300Z" /><path d="M9 8.300c-.3 2.7 3.7 6.9 6.7 6.7.8-.1 1.3-.9 1.3-1.700l-2-1-1 1c-1.2-.5-2-1.4-2.6-2.600l1-1-1-2c-.9 0-2.3-.1-2.4.6Z" /></>,
  menu: <path d="M3 7h18M3 12h18M3 17h18" />,
  fechar: <path d="m5 5 14 14M19 5 5 19" />,
  seta: <path d="m6 9 6 6 6-6" />,
  livro: <path d="M12 6.5C10 5 7 4.5 3.5 5v13c3.5-.5 6.5 0 8.5 1.5 2-1.5 5-2 8.5-1.5V5C17 4.5 14 5 12 6.5Zm0 0v13" />,
  tocar: <path d="M8 5v14l11-7L8 5Z" fill="currentColor" />,
  pausar: <path d="M8 5v14M16 5v14" strokeWidth={4} />,
  baixar: <path d="M12 4v11m-5-4.500 5 5 5-5M5 20h14" />,
  copiar: <><rect x="8" y="8" width="12" height="12" rx="2.5" /><path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2" /></>,
  certo: <path d="m5 12.5 4.5 4.500L19 7.5" />,
  local: <><path d="M12 21s7-6.2 7-11.500A7 7 0 0 0 5 9.500C5 14.8 12 21 12 21Z" /><circle cx="12" cy="9.5" r="2.5" /></>,
  virar: <path d="M4 12a8 8 0 0 1 14-5.300L20 9M20 4v5h-5M20 12a8 8 0 0 1-14 5.300L4 15M4 20v-5h5" />,
  calendario: <><rect x="3.5" y="5" width="17" height="15.5" rx="3" /><path d="M3.5 10h17M8 2.5V7M16 2.5V7" /></>,
  busca: <><circle cx="11" cy="11" r="6.5" /><path d="m20 20-4.3-4.3" /></>,
};
export function Icone({ nome, tam = 20 }: { nome: string; tam?: number }) {
  return (
    <svg viewBox="0 0 24 24" width={tam} height={tam} fill="none" stroke="currentColor" strokeWidth={1.8} strokeLinecap="round" strokeLinejoin="round" aria-hidden>
      {P[nome]}
    </svg>
  );
}
