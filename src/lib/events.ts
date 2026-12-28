/** O que o site mostra de um evento, sem login. Vem pronto do banco (app.public_event). */
export type PublicEvent = {
  slug: string;
  title: string;
  description: string | null;
  location: string | null;
  starts_at: string;
  ends_at: string | null;
  registration: boolean;
  cancelled: boolean;
  started: boolean;
  over: boolean;
  /** Vagas que restam; nulo quando não há limite. */
  left: number | null;
};

const TZ = "America/Recife";
const part = (iso: string, o: Intl.DateTimeFormatOptions, timeZone: string) => new Intl.DateTimeFormat("pt-BR", { timeZone, ...o }).format(new Date(iso));

/** "2027-01-16" e "19:00", como o formulário espera, no fuso da igreja. */
export function localParts(iso: string, timeZone = TZ): { date: string; time: string } {
  const date = new Intl.DateTimeFormat("en-CA", { timeZone, year: "numeric", month: "2-digit", day: "2-digit" }).format(new Date(iso));
  return { date, time: part(iso, { hour: "2-digit", minute: "2-digit" }, timeZone) };
}

/** "sábado, 16 de janeiro, das 19:00 às 22:00" ou, em mais de um dia, "sexta-feira, 15 de janeiro, 19:00, até domingo, 17 de janeiro, 12:00". */
export function whenLabel(start: string, end: string | null, timeZone = TZ): string {
  const day = (iso: string) => part(iso, { weekday: "long", day: "numeric", month: "long" }, timeZone);
  const a = localParts(start, timeZone);
  if (!end) return `${day(start)}, às ${a.time}`;
  const b = localParts(end, timeZone);
  // Passar da meia-noite não vira "dois dias".
  const sameNight = a.date === b.date || new Date(end).getTime() - new Date(start).getTime() < 12 * 3_600_000;
  return sameNight ? `${day(start)}, das ${a.time} às ${b.time}` : `${day(start)}, ${a.time}, até ${day(end)}, ${b.time}`;
}

export const peopleLabel = (n: number) => (n === 1 ? "1 pessoa" : `${n} pessoas`);

/** Mensagem pronta para divulgar o evento. */
export function shareText(e: Pick<PublicEvent, "title" | "starts_at" | "ends_at" | "location" | "registration">, url: string, timeZone = TZ): string {
  return [`*${e.title}*`, `${whenLabel(e.starts_at, e.ends_at, timeZone)}${e.location ? `\n${e.location}` : ""}`, `${e.registration ? "Inscreva-se" : "Saiba mais"}: ${url}`].join("\n\n");
}

/** Para falar com quem se inscreveu; muda quando o evento foi cancelado. */
export function attendeeText(name: string, from: string, title: string, cancelled: boolean): string {
  const hi = `Olá, ${name.trim().split(/\s+/)[0]}! Aqui é ${from.trim().split(/[\s@]/)[0]}, da Comunidade Proclamai.`;
  return cancelled ? `${hi} Passando para avisar que o evento "${title}" foi cancelado.` : `${hi} É sobre a sua inscrição em "${title}".`;
}

/** "123.456.789-01" para CPF. O RG varia por estado e fica como foi escrito; o escondido também. */
export function formatDocument(type: "cpf" | "rg", doc: string): string {
  return type === "cpf" && /^\d{11}$/.test(doc) ? doc.replace(/^(\d{3})(\d{3})(\d{3})(\d{2})$/, "$1.$2.$3-$4") : doc;
}

/** Lista em CSV, para abrir no Excel. Um texto que começa com sinal de conta não vira fórmula. */
export function toCsv(rows: string[][]): string {
  const cell = (v: string) => `"${(/^[=+\-@\t\r]/.test(v) ? `'${v}` : v).replace(/"/g, '""')}"`;
  return `\uFEFF${rows.map((r) => r.map(cell).join(";")).join("\r\n")}`;
}
