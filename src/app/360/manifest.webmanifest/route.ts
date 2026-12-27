import type { MetadataRoute } from "next";

// Permite instalar o Proclamai360 na tela inicial do celular. O escopo é o site todo para que
// /360 e /financeiro abram dentro do mesmo aplicativo.
export const dynamic = "force-static";

export function GET() {
  const manifest: MetadataRoute.Manifest = {
    id: "/360",
    name: "Proclamai360",
    short_name: "Proclamai360",
    description: "A gestão da Comunidade Proclamai em um só lugar.",
    start_url: "/360/painel",
    scope: "/",
    display: "standalone",
    background_color: "#5e070c",
    theme_color: "#6e0d1d",
    lang: "pt-BR",
    icons: [
      { src: "/360/brand/icone-192.png", sizes: "192x192", type: "image/png", purpose: "any" },
      { src: "/360/brand/icone-512.png", sizes: "512x512", type: "image/png", purpose: "any" },
      { src: "/360/brand/icone-mascara-512.png", sizes: "512x512", type: "image/png", purpose: "maskable" },
    ],
  };
  return Response.json(manifest, { headers: { "Content-Type": "application/manifest+json" } });
}
