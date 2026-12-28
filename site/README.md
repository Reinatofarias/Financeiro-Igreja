# Site da Comunidade Proclamai

Site institucional em Next.js. Refaz o [site-modelo do pastor](https://comunidadeproclamai.netlify.app/) com o mesmo conteúdo e os mesmos endereços de página.

## Onde mudar cada coisa

- **Textos, horários, pastores, setores, arcas, projetos, Pix e links**: `src/lib/conteudo.ts`.
- **Temas do ano (Despertamento 2027)**: `src/lib/despertamento.ts` (etapas, meses e semanas). O nome no menu fica em `src/lib/conteudo.ts`.
- **Leitura bíblica diária**: `src/lib/plano.ts` (uma linha por dia; a data sai da posição). `PLANO_ANOS` diz em que anos a lista vale; as marcações de cada pessoa recomeçam a cada ano.
- **Fotos e logos**: `public/`.
- **Cores e visual**: `src/app/globals.css`.

## Variáveis na Vercel

Veja [`.env.example`](.env.example). Sem `GOOGLE_CALENDAR_ID` e `GOOGLE_API_KEY` a página Agenda mostra só os cultos fixos.

`FINANCE_URL` diz onde o Proclamai Finance está publicado. Os domínios `comunidadeproclamai.com.br` e `comunidadeproclamai.vercel.app` já são aceitos lá. Se entrar outro, inclua em `SITE_ORIGINS` no projeto do Finance; sem isso o login pelo site é recusado.

## Desenvolvimento

```bash
cd site
npm install
npm run dev        # http://localhost:3001
npm run lint && npm run typecheck && npm test
```
