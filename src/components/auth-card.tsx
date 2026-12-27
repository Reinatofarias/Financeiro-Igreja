import type { ReactNode } from "react";

export function AuthCard({ title, subtitle, children }: { title: string; subtitle?: ReactNode; children: ReactNode }) {
  return (
    <main className="flex min-h-screen items-center justify-center bg-[radial-gradient(ellipse_90%_80%_at_75%_20%,#a0181f,#7a0c12_45%,#45070f)] px-4 py-10">
      <div className="w-full max-w-md">
        {/* Volta para o site da igreja, que é outro projeto: precisa de carregamento completo. */}
        <a href="/360" className="mx-auto mb-8 block w-72 max-w-full">
          {/* eslint-disable-next-line @next/next/no-img-element -- SVG próprio, sem o que otimizar */}
          <img src="/360/brand/proclamai360-claro.svg" alt="Proclamai360" width={1216} height={236} className="h-auto w-full" />
        </a>
        <div className="rounded-2xl bg-surface p-6 shadow-[0_24px_60px_rgb(30_2_6/0.35)] sm:p-8">
          <h1 className="text-xl font-semibold tracking-tight">{title}</h1>
          {subtitle && <div className="mt-1 text-sm text-muted">{subtitle}</div>}
          <div className="mt-6">{children}</div>
        </div>
      </div>
    </main>
  );
}
