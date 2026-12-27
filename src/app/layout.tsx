import type { Metadata, Viewport } from "next";
import { Inter } from "next/font/google";
import "./globals.css";

const inter = Inter({ subsets: ["latin"], variable: "--font-inter", display: "swap" });

export const metadata: Metadata = {
  title: { default: "Proclamai360", template: "%s · Proclamai360" },
  description: "A gestão da Comunidade Proclamai em um só lugar.",
  robots: { index: false, follow: false },
  appleWebApp: { capable: true, title: "Proclamai360", statusBarStyle: "black-translucent" },
  manifest: "/360/manifest.webmanifest",
  icons: { icon: "/360/brand/icone-192.png", apple: "/360/brand/icone-apple.png" },
};

export const viewport: Viewport = { width: "device-width", initialScale: 1, viewportFit: "cover", themeColor: "#6e0d1d" };

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="pt-BR" className={inter.variable}>
      <body className="min-h-screen antialiased">{children}</body>
    </html>
  );
}
