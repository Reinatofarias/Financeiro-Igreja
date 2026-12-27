import "server-only";

export type Evento = { id: string; titulo: string; inicio: Date; diaInteiro: boolean; local?: string; descricao?: string };
export type Agenda = { estado: "ok"; eventos: Evento[] } | { estado: "sem-configuracao" } | { estado: "erro" };

type ItemGoogle = { id: string; summary?: string; location?: string; description?: string; start?: { dateTime?: string; date?: string } };

const semHtml = (s?: string) => s?.replace(/<br\s*\/?>/gi, "\n").replace(/<[^>]+>/g, "").replace(/&nbsp;/g, " ").replace(/&amp;/g, "&").trim() || undefined;

/** Próximos 60 dias do Google Agenda da igreja, atualizado a cada 15 minutos. A chave não vai para o navegador. */
export async function buscarAgenda(): Promise<Agenda> {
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
