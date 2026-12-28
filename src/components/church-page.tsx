import type { ReactNode } from "react";
import { ChurchVoice } from "@/components/church";
import { brandStyle } from "@/lib/church";
import { getChurchInfo } from "@/lib/church-server";

/** Páginas que quem vem à igreja abre sem login. São da igreja, então levam o símbolo dela e não a marca do sistema. */
export async function ChurchPage({ children, wide }: { children: ReactNode; wide?: boolean }) {
  const church = await getChurchInfo();
  return (
    <main style={brandStyle(church.color)} className="flex min-h-screen justify-center bg-brand-glow px-4 py-8 sm:items-center">
      <div className={`w-full ${wide ? "max-w-3xl" : "max-w-md"}`}>
        <a href="/" className="mb-6 flex items-center justify-center gap-3 text-white">
          {/* eslint-disable-next-line @next/next/no-img-element -- SVG próprio */}
          <img src={church.logo ?? "/360/brand/simbolo-360-claro.svg"} alt="" height={48} className={`h-12 w-auto ${church.logo ? "rounded-lg bg-white p-1" : ""}`} />
          <span className="text-lg font-semibold">{church.name}</span>
        </a>
        <div className="rounded-2xl bg-surface p-6 shadow-[0_24px_60px_rgb(30_2_6/0.35)] sm:p-8"><ChurchVoice name={church.name} messages={{}}>{children}</ChurchVoice></div>
      </div>
    </main>
  );
}
