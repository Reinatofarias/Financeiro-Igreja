import { firstName, say, type Voice } from "./messages.ts";
import { longDate } from "./dates.ts";

export type Song = { title: string; key?: string; url?: string };
export type RosterStatus = "pendente" | "confirmado" | "recusado";
export const STATUS_LABEL: Record<RosterStatus, string> = { pendente: "Sem resposta", confirmado: "Confirmado", recusado: "Não pode" };

/** Uma música por linha: "Nome | tom | link". O tom e o link são opcionais e podem vir em qualquer ordem. */
export function parseSongs(text: string): Song[] {
  return text
    .split("\n")
    .map((line) => {
      const [title = "", ...rest] = line.split("|").map((s) => s.trim());
      const url = rest.find((s) => /^https?:\/\/\S+$/i.test(s))?.slice(0, 300);
      const key = rest.find((s) => s && !/^https?:/i.test(s))?.slice(0, 12);
      return { title: title.slice(0, 120), ...(key && { key }), ...(url && { url }) };
    })
    .filter((s) => s.title)
    .slice(0, 30);
}

export const formatSongs = (songs: Song[]) => songs.map((s) => [s.title, s.key, s.url].filter(Boolean).join(" | ")).join("\n");

/** O link da música vem do banco: só abre endereço da web. */
export const safeUrl = (url: unknown) => (typeof url === "string" && /^https?:\/\//i.test(url) ? url : undefined);

type Header = { sector: string; title: string; date: string; time: string };

/** Mensagem de WhatsApp para uma pessoa, com o link de resposta. */
export function personMessage(voice: Voice, r: Header, name: string, roles: string[], url: string): string {
  return say(voice, "escala", { nome: firstName(name), setor: r.sector, titulo: r.title, dia: `${longDate(r.date)}, às ${r.time}`, funcao: roles.join(", "), link: url });
}

/** Escala inteira, para o grupo do setor. */
export function groupMessage(r: Header, roles: { name: string; people: string[] }[], songs: Song[], notes: string | null): string {
  return [
    `*Escala ${r.sector}*\n${r.title}\n${longDate(r.date)}, às ${r.time}`,
    roles.filter((x) => x.people.length).map((x) => `*${x.name}:* ${x.people.join(", ")}`).join("\n"),
    songs.length ? `*Músicas*\n${songs.map((s, i) => `${i + 1}. ${s.title}${s.key ? ` (${s.key})` : ""}${s.url ? `\n${s.url}` : ""}`).join("\n")}` : "",
    notes ?? "",
  ]
    .filter(Boolean)
    .join("\n\n");
}

export type RosterReminder = { kind: "responder" | "vespera"; token: string; sector: string; roles: string; starts_at: string; pending: boolean };
type Notice = { title: string; body: string; url: string };

export function rosterReminderText(r: RosterReminder): Notice {
  const url = `/360/escala/${r.token}`;
  const when = `${r.kind === "vespera" ? "Amanhã" : "Daqui a 3 dias"}, às ${r.starts_at.slice(0, 5)}`;
  return {
    title: r.pending ? `Você pode servir em ${r.sector}?` : `Sua escala em ${r.sector} é amanhã`,
    body: `${when}: ${r.roles}.${r.pending ? " Toque para responder." : ""}`,
    url,
  };
}

/** Para quem cuida do setor, na hora em que alguém responde que não pode. */
export function refusalText(r: { roster_id: string; sector: string; role: string; on_date: string }): Notice {
  return { title: `Escala de ${r.sector}: alguém não pode`, body: `${longDate(r.on_date)}: ${r.role}. Toque para escolher outra pessoa.`, url: `/360/escalas/${r.roster_id}` };
}

/** Para quem cuida do setor, quando a pessoa já indicou quem pode ir no lugar. */
export function swapText(r: { roster_id: string; sector: string; role: string; on_date: string }): Notice {
  return { title: `Escala de ${r.sector}: troca para aprovar`, body: `${longDate(r.on_date)}: ${r.role}. Já indicaram quem pode ir no lugar.`, url: `/360/escalas/${r.roster_id}` };
}

const escapeIcs = (s: string) => s.replace(/[\\;,]/g, "\\$&").replace(/\r?\n/g, "\\n");

/** Linhas de até 75 bytes, como pede o formato, sem cortar letra com acento. */
function fold(line: string): string {
  const out: string[] = [];
  let part = "";
  for (const c of line) {
    if (new TextEncoder().encode(part + c).length > 73) { out.push(part); part = ""; }
    part += c;
  }
  return [...out, part].join("\r\n ");
}

/** A escala para a agenda do celular, no horário local, com lembrete na véspera e duas horas antes. */
export function rosterCalendar(r: { sector: string; title: string; date: string; time: string; role: string }, id: string, url: string, now: Date): string {
  const start = `${r.date}T${r.time}:00`;
  const stamp = (iso: string) => iso.slice(0, 19).replace(/[-:]/g, "");
  const end = new Date(new Date(`${start}Z`).getTime() + 2 * 3600_000).toISOString();
  const alarm = (before: string) => ["BEGIN:VALARM", "ACTION:DISPLAY", `DESCRIPTION:${escapeIcs(`Escala de ${r.sector}`)}`, `TRIGGER:-${before}`, "END:VALARM"];
  return [
    "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Proclamai360//PT", "BEGIN:VEVENT",
    `UID:escala-${id}@comunidadeproclamai.com.br`, `DTSTAMP:${stamp(now.toISOString())}Z`, `DTSTART:${stamp(start)}`, `DTEND:${stamp(end)}`,
    `SUMMARY:${escapeIcs(`${r.role} em ${r.sector}`)}`, `DESCRIPTION:${escapeIcs(`${r.title}\n${url}`)}`,
    ...alarm("P1D"), ...alarm("PT2H"), "END:VEVENT", "END:VCALENDAR",
  ].map(fold).join("\r\n") + "\r\n";
}
