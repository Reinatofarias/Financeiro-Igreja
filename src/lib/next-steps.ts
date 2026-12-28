import { inviteDay, lastMeetingDate } from "./arks.ts";
import { addDays, longDate } from "./dates.ts";

export type Step = { text: string; href: string; action: string };
type ArkNow = { name: string; slug: string; weekday: number | null; starts_at: string | null; people: number; visitors: number; last?: string };
type SectorNow = { name: string; slug: string; people: number; waiting: number; roles: number; scheduled: boolean };

/** O que a pessoa deve fazer agora, do mais urgente para o que pode esperar. Vazio quando está tudo em dia. */
export function nextSteps({ today, phone, arks, sectors }: { today: string; phone: boolean; arks: ArkNow[]; sectors: SectorNow[] }): Step[] {
  const now: Step[] = [];
  const setup: Step[] = [];
  for (const s of sectors) {
    const page = `/360/setores/${s.slug}`;
    if (s.waiting) now.push({ text: `${s.waiting === 1 ? "1 pessoa espera" : `${s.waiting} pessoas esperam`} atendimento em ${s.name}`, href: page, action: "Atender" });
    // Quem lidera já conta como uma pessoa do grupo.
    if (s.people <= 1) setup.push({ text: `Coloque a equipe de ${s.name}`, href: page, action: "Adicionar" });
    else if (s.roles && !s.scheduled) now.push({ text: `Monte a próxima escala de ${s.name}`, href: `/360/escalas/nova?setor=${s.slug}`, action: "Montar" });
  }
  for (const a of arks) {
    const page = `/360/arcas/${a.slug}`;
    if (a.weekday === null) setup.push({ text: `Diga o dia e o horário da arca ${a.name}`, href: `${page}#encontro`, action: "Definir" });
    if (a.people <= 1) {
      setup.push({ text: `Coloque as pessoas da arca ${a.name}`, href: `${page}#adicionar`, action: "Adicionar" });
      continue;
    }
    const invite = inviteDay(today, a.weekday, a.starts_at);
    if (invite && a.visitors) now.push({ text: `Chame ${a.visitors === 1 ? "1 visitante" : `${a.visitors} visitantes`} para a arca ${a.name}, que é ${invite}`, href: page, action: "Chamar" });
    // O encontro de hoje ainda pode acontecer, então só o de ontem para trás está atrasado.
    const met = a.weekday === null ? null : lastMeetingDate(addDays(today, -1), a.weekday);
    if (met && (!a.last || a.last < met)) now.push({ text: `Registre o encontro de ${longDate(met)} da arca ${a.name}`, href: `${page}/encontros/novo?dia=${met}`, action: "Registrar" });
  }
  if (!phone) setup.push({ text: "Coloque o seu WhatsApp na sua conta", href: "/360/conta", action: "Colocar" });
  return [...now, ...setup];
}
