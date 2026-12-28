import { z } from "zod";
import { rosterCalendar } from "@/lib/roster";
import { createClient } from "@/lib/supabase/server";

/** A escala como evento, para a agenda de qualquer celular. */
export async function GET(_: Request, { params }: { params: Promise<{ token: string }> }) {
  const { token } = await params;
  const { data } = z.uuid().safeParse(token).success ? await (await createClient()).rpc("roster_by_token", { p_token: token }) : { data: null };
  if (!data) return new Response("Escala não encontrada.", { status: 404 });
  return new Response(rosterCalendar(data, token, `https://comunidadeproclamai.com.br/360/escala/${token}`, new Date()), {
    headers: { "Content-Type": "text/calendar; charset=utf-8", "Content-Disposition": 'inline; filename="escala.ics"', "Cache-Control": "private, no-store" },
  });
}
