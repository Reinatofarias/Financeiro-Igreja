import type { NextConfig } from "next";

// Cache Components fica desligado: todas as telas mostram dados financeiros por pessoa e
// nunca devem ser servidas de cache. Cada página é renderizada na requisição.
const securityHeaders = [
  { key: "X-Frame-Options", value: "DENY" },
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  { key: "Permissions-Policy", value: "camera=(), microphone=(), geolocation=()" },
  { key: "Strict-Transport-Security", value: "max-age=63072000; includeSubDomains; preload" },
];

// O site da igreja (pasta site/) publica este sistema em /360 e /financeiro por rewrite. O navegador manda
// o endereço do site como origem, então ele precisa estar liberado para as Server Actions.
// SITE_ORIGINS aceita outros domínios separados por vírgula.
const siteOrigins = ["comunidadeproclamai.com.br", "comunidadeproclamai.vercel.app", ...(process.env.SITE_ORIGINS ?? "").split(",")].map((h) => h.trim()).filter(Boolean);

const nextConfig: NextConfig = {
  // Arquivos próprios fora de /_next, que atrás do site da igreja é do site. O rewrite fica em site/next.config.ts.
  assetPrefix: "/360-static",
  poweredByHeader: false,
  experimental: {
    // Comprovantes vão por Server Action. A Vercel aceita no máximo 4,5 MB por requisição.
    serverActions: { bodySizeLimit: "4mb", allowedOrigins: siteOrigins },
  },
  turbopack: {
    rules: {
      "*.css": {
        loaders: ["@tailwindcss/turbopack"],
        as: "*.css",
      },
    },
  },
  async headers() {
    return [{ source: "/:path*", headers: securityHeaders }];
  },
  // Endereços antigos (favoritos, app instalado, links de e-mail) continuam funcionando.
  async redirects() {
    const acesso = "login|mfa|auth/confirm|inicio|esqueci-senha|redefinir-senha";
    return [
      // Quem abre a raiz deste endereço quer o site da igreja (o site nunca encaminha "/" para cá).
      { source: "/", destination: process.env.VERCEL_ENV === "production" ? "https://comunidadeproclamai.com.br/" : "/financeiro", permanent: false },
      { source: "/360", destination: "/360/painel", permanent: false },
      { source: `/:path(${acesso})`, destination: "/360/:path", permanent: false },
      { source: `/financeiro/:path(${acesso})`, destination: "/360/:path", permanent: false },
      { source: "/financeiro/manifest.webmanifest", destination: "/360/manifest.webmanifest", permanent: false },
      { source: "/:path((?!financeiro(?:[/.]|$)|360(?:[/.]|$)|360-static/|_next/|_vercel/|\\.well-known/).+)", destination: "/financeiro/:path", permanent: false },
    ];
  },
};

export default nextConfig;
