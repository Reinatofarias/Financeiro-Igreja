import { brandStyle } from "@/lib/church";
import { getChurchInfo } from "@/lib/church-server";
import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { z } from "zod";
import { AutoRefresh } from "@/components/auto-refresh";
import { createAdminClient } from "@/lib/supabase/admin";

export const metadata: Metadata = { title: { absolute: "Telão do Kids" }, robots: { index: false, follow: false }, referrer: "no-referrer" };

/** Fica aberto numa TV ou no projetor. Só números, nunca nomes. */
export default async function TelaoPage({ params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  const { data } = z.uuid().safeParse(token).success ? await createAdminClient().rpc("kid_screen", { p_token: token }) : { data: null };
  if (!data) notFound();
  const church = await getChurchInfo();
  const { numbers } = data as { numbers: number[] };
  return (
    <main style={brandStyle(church.color)} className="flex min-h-screen flex-col items-center justify-center gap-[4vh] bg-brand-glow p-[4vw] text-center text-white">
      <AutoRefresh seconds={5} awake />
      {/* eslint-disable-next-line @next/next/no-img-element -- SVG próprio */}
      <img src={church.logo ?? "/360/brand/simbolo-360-claro.svg"} alt="" className={`h-[12vh] w-auto ${church.logo ? "rounded-[1.5vh] bg-white p-[1vh]" : ""}`} />
      <div role="status" aria-live="assertive" className="space-y-[3vh]">
        {numbers.length ? (
          <>
            <h1 className="text-[4vmax] font-semibold leading-tight">O Kids está chamando</h1>
            <ul className="flex flex-wrap items-center justify-center gap-[3vmax]">
              {numbers.map((n) => <li key={n} className="num min-w-[18vmax] rounded-[2vmax] bg-white px-[3vmax] py-[1vmax] text-[14vmax] font-bold leading-none text-brand">{n}</li>)}
            </ul>
            <p className="text-[2.4vmax] text-white/85">Se é o seu número, vá até a sala do Kids.</p>
          </>
        ) : (
          <>
            <h1 className="text-[5vmax] font-semibold leading-tight">Kids</h1>
            <p className="text-[2.4vmax] text-white/85">Se a sala precisar de você, o seu número aparece aqui.</p>
          </>
        )}
      </div>
    </main>
  );
}
