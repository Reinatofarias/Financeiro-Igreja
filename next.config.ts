import type { NextConfig } from "next";
import { BASE_PATH } from "./src/lib/base-path";

// Cache Components fica desligado: todas as telas mostram dados financeiros por pessoa e
// nunca devem ser servidas de cache. Cada página é renderizada na requisição.
const securityHeaders = [
  { key: "X-Frame-Options", value: "DENY" },
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  { key: "Permissions-Policy", value: "camera=(), microphone=(), geolocation=()" },
  { key: "Strict-Transport-Security", value: "max-age=63072000; includeSubDomains; preload" },
];

// O site da igreja (pasta site/) publica este sistema em /financeiro por rewrite. O navegador manda
// o endereço do site como origem, então ele precisa estar liberado para as Server Actions.
// SITE_ORIGINS aceita outros domínios separados por vírgula (ex.: comunidadeproclamai.com.br).
const siteOrigins = ["comunidadeproclamai.vercel.app", ...(process.env.SITE_ORIGINS ?? "").split(",")].map((h) => h.trim()).filter(Boolean);

const nextConfig: NextConfig = {
  basePath: BASE_PATH,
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
    return [
      { source: "/", destination: BASE_PATH, basePath: false, permanent: false },
      { source: "/:path((?!financeiro(?:/|$)|_next/|_vercel/|\\.well-known/).+)", destination: `${BASE_PATH}/:path`, basePath: false, permanent: false },
    ];
  },
};

export default nextConfig;
