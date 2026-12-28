import type { NextConfig } from "next";

// O sistema (Proclamai360 e financeiro) fica em outro projeto na Vercel, com banco, senhas e tarefa diária.
// O site mostra a apresentação em /360 e encaminha o resto para lá; o endereço no navegador continua sendo o do site.
const financeUrl = (process.env.FINANCE_URL || "https://proclamaifinance.vercel.app").replace(/\/+$/, "");

const nextConfig: NextConfig = {
  poweredByHeader: false,
  turbopack: { root: __dirname },
  images: { remotePatterns: [new URL("https://i.ytimg.com/vi/**")] }, // capas das ministrações
  async rewrites() {
    return [
      { source: "/financeiro", destination: `${financeUrl}/financeiro` },
      { source: "/financeiro/:path+", destination: `${financeUrl}/financeiro/:path+` },
      { source: "/360/:path+", destination: `${financeUrl}/360/:path+` },
      { source: "/360-static/:path+", destination: `${financeUrl}/360-static/:path+` },
    ];
  },
  async redirects() {
    return [
      // Endereços do site anterior.
      { source: "/Proclamai", destination: "/", permanent: true },
      { source: "/localizacao", destination: "/visita#onde", permanent: true },
      // Endereço curto do QR code de cadastro do visitante.
      { source: "/visitante", destination: "/360/cadastro", permanent: false },
      { source: "/portal", destination: "/360", permanent: false },
      { source: "/agenda", destination: "/eventos", permanent: false },
    ];
  },
  async headers() {
    return [
      {
        source: "/((?!financeiro|360/|360-static/).*)",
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
