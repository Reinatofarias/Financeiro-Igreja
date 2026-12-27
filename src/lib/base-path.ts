/** Endereço do sistema dentro do site da igreja. O mesmo valor vai em `basePath` no next.config.ts. */
export const BASE_PATH = "/financeiro";

/**
 * Prefixa um caminho interno. Use em `<a>`, `<img>`, `<form action>` e `next/image`:
 * `Link`, `redirect()` e o roteador já recebem o prefixo sozinhos.
 */
export const withBase = (path: string) => (path === "/" ? BASE_PATH : `${BASE_PATH}${path}`);
