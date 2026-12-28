import type { ReactNode } from "react";

/** Páginas que quem vem à igreja abre sem login. São da igreja, então levam o símbolo dela e não a marca do sistema. */
export function ChurchPage({ children, wide }: { children: ReactNode; wide?: boolean }) {
  return (
    <main className="flex min-h-screen justify-center bg-[radial-gradient(ellipse_90%_80%_at_75%_20%,#a0181f,#7a0c12_45%,#45070f)] px-4 py-8 sm:items-center">
      <div className={`w-full ${wide ? "max-w-3xl" : "max-w-md"}`}>
        <a href="/" className="mb-6 flex items-center justify-center gap-3 text-white">
          {/* eslint-disable-next-line @next/next/no-img-element -- SVG próprio */}
          <img src="/360/brand/simbolo-360-claro.svg" alt="" width={48} height={48} />
          <span className="text-lg font-semibold">Comunidade Proclamai</span>
        </a>
        <div className="rounded-2xl bg-surface p-6 shadow-[0_24px_60px_rgb(30_2_6/0.35)] sm:p-8">{children}</div>
      </div>
    </main>
  );
}
