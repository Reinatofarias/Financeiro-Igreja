// Relatório do mês para os pastores: os números do banco viram frases e comparações.
export const CARE_KEYS = ["visitors", "contacted", "joined", "meetings", "presence", "ark_visitors", "prayers", "answered", "referrals", "attended", "served", "refused", "events", "registered", "arrived", "kids", "kid_days"] as const;
export type CareMonth = Record<(typeof CARE_KEYS)[number], number>;
export type CareReport = {
  now: CareMonth;
  before: CareMonth;
  arks: { name: string; slug: string; color: string; people: number; meetings: number; presence: number; visitors: number }[];
  absent: { id: string; name: string; phone: string | null; ark: string; times: number }[];
  waiting: { name: string; slug: string; total: number }[];
};

/** "3 a mais que em novembro". */
export function versus(now: number, before: number, month: string): string {
  if (now === before) return now ? `Igual a ${month}` : `Nenhum em ${month} também`;
  return `${Math.abs(now - before)} a ${now > before ? "mais" : "menos"} que em ${month}`;
}

export const average = (total: number, meetings: number) => (meetings ? Math.round(total / meetings) : 0);

/** O que merece uma conversa, em ordem de urgência. */
export function highlights(r: CareReport): string[] {
  const { now } = r;
  const alone = now.visitors - now.contacted;
  const silent = r.arks.filter((a) => !a.meetings);
  const waiting = r.waiting.reduce((s, w) => s + w.total, 0);
  return [
    alone > 0 && (alone === 1 ? "1 visitante ainda não recebeu contato." : `${alone} visitantes ainda não receberam contato.`),
    r.absent.length > 0 && (r.absent.length === 1 ? "1 pessoa não foi a nenhum encontro da arca." : `${r.absent.length} pessoas não foram a nenhum encontro da arca.`),
    silent.length > 0 && `Sem encontro registrado: ${silent.map((a) => a.name).join(", ")}.`,
    waiting > 0 && (waiting === 1 ? "1 pessoa espera atendimento em um setor." : `${waiting} pessoas esperam atendimento nos setores.`),
  ].filter((x): x is string => !!x);
}
