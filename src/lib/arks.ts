import { firstName, say, type Voice } from "./messages.ts";
import { addDays } from "./dates.ts";

/** O dia mais recente em que a arca se reuniu, contando hoje. Sem dia fixo, hoje. */
export function lastMeetingDate(today: string, weekday: number | null): string {
  if (weekday === null) return today;
  return addDays(today, -((new Date(`${today}T00:00:00Z`).getUTCDay() - weekday + 7) % 7));
}

export type AttendanceRow = { meeting_id: string; person_id: string; present: boolean };

/** Faltas seguidas de cada pessoa até o último encontro. `meetings` vem do mais novo para o mais antigo. */
export function absenceStreaks(meetings: string[], rows: AttendanceRow[]): Map<string, number> {
  const byMeeting = new Map<string, AttendanceRow[]>();
  for (const r of rows) byMeeting.set(r.meeting_id, [...(byMeeting.get(r.meeting_id) ?? []), r]);
  const streaks = new Map<string, number>();
  const done = new Set<string>();
  for (const id of meetings) {
    for (const r of byMeeting.get(id) ?? []) {
      if (done.has(r.person_id)) continue;
      if (r.present) done.add(r.person_id);
      else streaks.set(r.person_id, (streaks.get(r.person_id) ?? 0) + 1);
    }
  }
  return streaks;
}

export function visitorMessage(voice: Voice, name: string, ark: string, when: string): string {
  return say(voice, "arca_visitou", { nome: firstName(name), arca: ark, encontro: when && `Nosso encontro é ${when}.` });
}

export function inviteMessage(voice: Voice, name: string, ark: string, when: string, address: string | null): string {
  return say(voice, "arca_convite", { nome: firstName(name), quando: when, arca: ark, onde: address ? `, em ${address}` : "" });
}

/** Hoje é dia de chamar para o encontro? Encontro de manhã chama na véspera, como o lembrete do celular. */
export function inviteDay(today: string, weekday: number | null, startsAt: string | null): "hoje" | "amanhã" | null {
  if (weekday === null) return null;
  const morning = startsAt !== null && startsAt < "12:00";
  return new Date(`${addDays(today, morning ? 1 : 0)}T00:00:00Z`).getUTCDay() === weekday ? (morning ? "amanhã" : "hoje") : null;
}

export type ArkReminder = { kind: "antes" | "depois"; ark_name: string; ark_slug: string; starts_at: string | null; tomorrow: boolean; visitors: number; prayers: number; registered: boolean };

const count = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`;

/** Texto do aviso. Aparece com o celular bloqueado, então leva só quantidades: nunca nomes nem pedidos. */
export function reminderText(r: ArkReminder): { title: string; body: string; url: string } {
  const url = `/360/arcas/${r.ark_slug}`;
  if (r.kind === "antes") {
    const title = `${r.tomorrow ? "Amanhã" : "Hoje"} tem arca ${r.ark_name}${r.starts_at ? `, às ${r.starts_at.slice(0, 5)}` : ""}`;
    const invite = r.visitors ? `Chame ${count(r.visitors, "visitante", "visitantes")} pelo WhatsApp.` : "Lembre as pessoas do encontro.";
    return { title, body: r.prayers ? `${invite} Há ${count(r.prayers, "pedido", "pedidos")} de oração em aberto.` : invite, url };
  }
  if (!r.registered) return { title: `Como foi a arca ${r.ark_name}?`, body: "Registre o encontro e marque quem veio.", url: `${url}/encontros/novo` };
  return { title: `Mande mensagem para quem visitou`, body: `${count(r.visitors, "visitante veio", "visitantes vieram")} à arca ${r.ark_name} ontem. A mensagem já está pronta.`, url };
}

export function missedMessage(voice: Voice, name: string, ark: string): string {
  return say(voice, "arca_falta", { nome: firstName(name), arca: ark });
}

export type NewVisitor = { name: string; phone: string };

/** Linhas de visitante do formulário, sem as que ficaram em branco. */
export function readVisitors(names: FormDataEntryValue[], phones: FormDataEntryValue[]): NewVisitor[] {
  return names.map((n, i) => ({ name: String(n).trim(), phone: String(phones[i] ?? "").trim() })).filter((v) => v.name || v.phone);
}

/** O que chama a atenção em uma arca, para quem acompanha várias. Vazio quando está tudo em dia. */
export function arkAlerts({ today, last, leader, missing, prayers }: { today: string; last?: string; leader: boolean; missing: number; prayers: number }): { text: string; urgent: boolean }[] {
  const days = last ? Math.round((Date.parse(today) - Date.parse(last)) / 86_400_000) : null;
  return [
    !leader && { text: "Sem líder", urgent: true },
    days === null ? { text: "Nenhum encontro registrado", urgent: true } : days > 14 && { text: `Sem encontro registrado há ${days} dias`, urgent: true },
    missing > 0 && { text: missing === 1 ? "1 pessoa faltando" : `${missing} pessoas faltando`, urgent: true },
    prayers > 0 && { text: prayers === 1 ? "1 pedido de oração" : `${prayers} pedidos de oração`, urgent: false },
  ].filter((a) => a !== false);
}
