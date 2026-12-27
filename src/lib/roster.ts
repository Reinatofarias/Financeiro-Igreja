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
export function personMessage(r: Header, name: string, roles: string[], url: string): string {
  return `Olá, ${name.split(" ")[0]}! Você está na escala de ${r.sector}.\n\n*${r.title}*\n${longDate(r.date)}, às ${r.time}\nFunção: ${roles.join(", ")}\n\nConfirme por aqui, por favor:\n${url}`;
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
