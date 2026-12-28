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

const first = (name: string) => name.trim().split(/\s+/)[0];

export function visitorMessage(name: string, ark: string, when: string): string {
  return `Olá, ${first(name)}! Foi muito bom ter você com a gente na arca ${ark}. ${when ? `Nosso encontro é ${when}. ` : ""}Esperamos você de novo!`;
}

export function missedMessage(name: string, ark: string): string {
  return `Olá, ${first(name)}! Sentimos sua falta na arca ${ark}. Está tudo bem com você? Podemos orar por alguma coisa?`;
}

export type NewVisitor = { name: string; phone: string };

/** Linhas de visitante do formulário, sem as que ficaram em branco. */
export function readVisitors(names: FormDataEntryValue[], phones: FormDataEntryValue[]): NewVisitor[] {
  return names.map((n, i) => ({ name: String(n).trim(), phone: String(phones[i] ?? "").trim() })).filter((v) => v.name || v.phone);
}
