import type { NextConfig } from "next";

// O Proclamai Finance continua no projeto dele na Vercel (com banco, senhas e tarefa diária).
// O site só encaminha /financeiro para lá, e o endereço no navegador continua sendo o do site.
const financeUrl = (process.env.FINANCE_URL || "https://proclamaifinance.vercel.app").replace(/\/+$/, "");

const nextConfig: NextConfig = {
  poweredByHeader: false,
  turbopack: { root: __dirname },
  async rewrites() {
    return [
      { source: "/financeiro", destination: `${financeUrl}/financeiro` },
      { source: "/financeiro/:path+", destination: `${financeUrl}/financeiro/:path+` },
    ];
  },
  async redirects() {
    return [
      // Endereços do site anterior.
      { source: "/Proclamai", destination: "/", permanent: true },
      { source: "/localizacao", destination: "/visita#onde", permanent: true },
      { source: "/portal", destination: "/360", permanent: false },
      { source: "/agenda", destination: "/eventos", permanent: false },
    ];
  },
  async headers() {
    return [
      {
        source: "/((?!financeiro).*)",
        headers: [
          { key: "X-Content-Type-Options", value: "nosniff" },
          { key: "X-Frame-Options", value: "SAMEORIGIN" },
          { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
          { key: "Permissions-Policy", value: "camera=(), microphone=(), geolocation=()" },
        ],
      },
    ];
  },
};

export default nextConfig;
