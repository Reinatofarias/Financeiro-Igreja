import "server-only";
import { SISTEMA } from "./sistema";

export type Evento = { id: string; titulo: string; inicio: Date; diaInteiro: boolean; local?: string; descricao?: string; fim?: Date; inscricao?: { href: string; texto: string } };
export type Agenda = { estado: "ok"; eventos: Evento[] } | { estado: "sem-configuracao" } | { estado: "erro" };

type ItemGoogle = { id: string; summary?: string; location?: string; description?: string; start?: { dateTime?: string; date?: string } };

const semHtml = (s?: string) => s?.replace(/<br\s*\/?>/gi, "\n").replace(/<[^>]+>/g, "").replace(/&nbsp;/g, " ").replace(/&amp;/g, "&").trim() || undefined;

type EventoDoSistema = { slug: string; title: string; description: string | null; location: string | null; starts_at: string; ends_at: string | null; registration: boolean; left: number | null };

/** Eventos publicados no Proclamai360, com o link de inscrição, atualizados a cada 5 minutos. */
async function doSistema(): Promise<Agenda> {
  try {
    const r = await fetch(`${SISTEMA}/360/api/eventos`, { next: { revalidate: 300 }, signal: AbortSignal.timeout(8000) });
    if (!r.ok) throw new Error(String(r.status));
    return {
      estado: "ok",
      eventos: ((await r.json()) as EventoDoSistema[]).map((e) => ({
        id: e.slug,
        titulo: e.title,
        inicio: new Date(e.starts_at),
        fim: e.ends_at ? new Date(e.ends_at) : undefined,
        diaInteiro: false,
        local: e.location ?? undefined,
        descricao: e.description ?? undefined,
        inscricao: { href: `/360/evento/${e.slug}`, texto: !e.registration ? "Ver o evento" : e.left === 0 ? "Vagas esgotadas" : "Inscreva-se" },
      })),
    };
  } catch (e) {
    console.error("agenda: o Proclamai360 não respondeu", (e as Error).message);
    return { estado: "erro" };
  }
}

/** A agenda do site: os eventos do Proclamai360 e, se estiver ligado, os do Google Agenda, em ordem de data. */
export async function buscarAgenda(): Promise<Agenda> {
  const fontes = await Promise.all([doSistema(), doGoogle()]);
  const ok = fontes.filter((f) => f.estado === "ok");
  if (!ok.length) return { estado: "erro" };
  return { estado: "ok", eventos: ok.flatMap((f) => f.eventos).sort((a, b) => a.inicio.getTime() - b.inicio.getTime()) };
}

/** Próximos 60 dias do Google Agenda da igreja, atualizado a cada 15 minutos. A chave não vai para o navegador. */
async function doGoogle(): Promise<Agenda> {
  const id = process.env.GOOGLE_CALENDAR_ID;
  const key = process.env.GOOGLE_API_KEY;
  if (!id || !key) return { estado: "sem-configuracao" };

  // Arredonda para a hora cheia para o endereço se repetir e o cache funcionar.
  const agora = Math.floor(Date.now() / 3_600_000) * 3_600_000;
  const q = new URLSearchParams({
    key,
    timeMin: new Date(agora).toISOString(),
    timeMax: new Date(agora + 60 * 86_400_000).toISOString(),
    singleEvents: "true",
    orderBy: "startTime",
    maxResults: "100",
  });
  try {
    const r = await fetch(`https://www.googleapis.com/calendar/v3/calendars/${encodeURIComponent(id)}/events?${q}`, { next: { revalidate: 900 } });
    if (!r.ok) {
      console.error("agenda: o Google respondeu", r.status);
      return { estado: "erro" };
    }
    const { items = [] } = (await r.json()) as { items?: ItemGoogle[] };
    return {
      estado: "ok",
      eventos: items.flatMap((e) => {
        const quando = e.start?.dateTime ?? (e.start?.date ? `${e.start.date}T00:00:00-03:00` : null);
        if (!quando) return [];
        return [{ id: e.id, titulo: e.summary ?? "Evento", inicio: new Date(quando), diaInteiro: !e.start?.dateTime, local: e.location, descricao: semHtml(e.description) }];
      }),
    };
  } catch {
    console.error("agenda: sem resposta do Google");
    return { estado: "erro" };
  }
}
