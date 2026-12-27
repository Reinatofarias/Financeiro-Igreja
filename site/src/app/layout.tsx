import type { Metadata, Viewport } from "next";
import { Red_Hat_Display, Red_Hat_Text } from "next/font/google";
import { BarraCelular } from "@/components/barra-celular";
import { Cabecalho } from "@/components/cabecalho";
import { ProximoPasso } from "@/components/proximo-passo";
import { RadioProvider } from "@/components/radio";
import { Rodape } from "@/components/rodape";
import { CULTOS, IGREJA, REDES } from "@/lib/conteudo";
import { SITE_URL } from "@/lib/site";
import "./globals.css";

const titulo = Red_Hat_Display({ subsets: ["latin"], variable: "--fonte-titulo" });
const texto = Red_Hat_Text({ subsets: ["latin"], variable: "--fonte-texto" });

export const metadata: Metadata = {
  metadataBase: new URL(SITE_URL),
  title: { default: "Comunidade Proclamai, igreja em Igarassu, PE", template: "%s | Comunidade Proclamai" },
  description: "A Comunidade Evangélica Proclamai é uma igreja cristã em Igarassu, PE, dedicada à proclamação do Evangelho, cuidado de vidas e formação de discípulos.",
  openGraph: { type: "website", locale: "pt_BR", siteName: "Comunidade Proclamai", images: [{ url: "/compartilhar.jpg", width: 1200, height: 630, alt: "Comunidade Proclamai" }] },
  twitter: { card: "summary_large_image" },
};
export const viewport: Viewport = { themeColor: "#5e070c" };

const dados = {
  "@context": "https://schema.org",
  "@type": "Church",
  name: IGREJA.nomeCompleto,
  url: SITE_URL,
  telephone: `+${IGREJA.whatsapp}`,
  email: IGREJA.email,
  foundingDate: "2016-11-18",
  address: { "@type": "PostalAddress", streetAddress: IGREJA.endereco, addressLocality: "Igarassu", addressRegion: "PE", addressCountry: "BR" },
  sameAs: REDES.filter((r) => r.nome !== "WhatsApp").map((r) => r.url),
  description: CULTOS.map((c) => `${c.nome}: ${c.dia} às ${c.hora}`).join(". "),
};

export default function Layout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="pt-BR" className={`${titulo.variable} ${texto.variable}`}>
      <body>
        <a className="pular" href="#conteudo">Pular para o conteúdo</a>
        <RadioProvider>
          <Cabecalho />
          <main id="conteudo">{children}</main>
          <ProximoPasso />
          <Rodape />
          <BarraCelular />
        </RadioProvider>
        <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: JSON.stringify(dados).replace(/</g, "\\u003c") }} />
      </body>
    </html>
  );
}
