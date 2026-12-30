import type { PushMessage } from "./push.ts";

/** Os avisos que o sistema manda ao celular. A chave é a mesma do banco (notices_off). */
export const NOTICES = [
  { group: "Visitantes", items: [
    { kind: "visitante_novo", label: "Visitante novo", who: "Administradores e Consolidação, na hora do cadastro pelo QR code" },
    { kind: "visitante_responsavel", label: "Visitante para cuidar", who: "Quem foi escolhido para cuidar dele, na hora" },
    { kind: "visitante_prazo", label: "Visitante esperando contato", who: "Quem cuida dele, de manhã, até o contato ser feito" },
  ] },
  { group: "Arcas", items: [
    { kind: "arca_antes", label: "Dia da arca", who: "Líder e auxiliares, para chamar os visitantes e lembrar os pedidos de oração" },
    { kind: "arca_depois", label: "Dia seguinte à arca", who: "Líder e auxiliares, para registrar o encontro e falar com quem visitou" },
    { kind: "arcas_semana", label: "Resumo das arcas", who: "Administradores, pastores e supervisores, na segunda-feira, se faltar encontro registrado" },
  ] },
  { group: "Escalas e setores", items: [
    { kind: "escala_servir", label: "Sua escala está chegando", who: "Quem serve, na véspera, e três dias antes se ainda não respondeu" },
    { kind: "escala_recusa", label: "Alguém não pode servir", who: "Líder e auxiliares do setor, na hora" },
    { kind: "escala_pendente", label: "Escala sem resposta", who: "Líder e auxiliares do setor, dois dias antes" },
    { kind: "encaminhamento", label: "Pessoa encaminhada ao setor", who: "Líder e auxiliares do setor, na hora" },
  ] },
  { group: "Eventos e Ensinai", items: [
    { kind: "evento_vespera", label: "Evento amanhã", who: "O setor que recebe na porta ou, sem setor, administradores e pastores" },
    { kind: "ensinai_inscricao", label: "Aluno novo", who: "Equipe do Ensinai, na hora da inscrição pelo site" },
    { kind: "ensinai_pergunta", label: "Pergunta de aluno", who: "Equipe do Ensinai, na hora em que o aluno escreve" },
  ] },
  { group: "Financeiro", items: [
    { kind: "contas_vencer", label: "Conta a pagar vencendo", who: "Administradores e tesoureiros, hoje e na véspera do vencimento" },
    { kind: "despesa_aprovar", label: "Despesa esperando aprovação", who: "Quem aprova despesas, de manhã" },
  ] },
] as const;

export type NoticeKind = (typeof NOTICES)[number]["items"][number]["kind"];
export const NOTICE_KINDS = NOTICES.flatMap((g) => g.items.map((i) => i.kind)) as NoticeKind[];

export type DailyNotice = { kind: "escala_pendente" | "evento_vespera" | "arcas_semana" | "contas_vencer" | "despesa_aprovar"; ref: string; label: string; total: number; extra: number };

const count = (n: number, one: string, many: string) => `${n} ${n === 1 ? one : many}`;

/** Texto dos avisos da manhã. Só quantidades: aparece com o celular bloqueado. */
export function dailyNoticeText(n: DailyNotice): PushMessage {
  switch (n.kind) {
    case "escala_pendente":
      return { title: `Escala de ${n.label}: falta resposta`, body: `${count(n.total, "pessoa ainda não respondeu", "pessoas ainda não responderam")}. É daqui a 2 dias.`, url: `/360/escalas/${n.ref}` };
    case "evento_vespera":
      return { title: `Amanhã: ${n.label}`, body: n.extra ? `${count(n.total, "pessoa inscrita", "pessoas inscritas")}. Toque para abrir a lista da porta.` : "Toque para ver os detalhes.", url: `/360/eventos/${n.ref}` };
    case "arcas_semana":
      return { title: "Como foram as arcas na semana", body: `${n.total} de ${count(n.extra, "arca não registrou", "arcas não registraram")} encontro nos últimos 7 dias.`, url: "/360/arcas" };
    case "contas_vencer":
      return {
        title: n.total ? "Conta a pagar vencendo" : "Conta a pagar vencida",
        body: [n.total && `${count(n.total, "vence", "vencem")} hoje ou amanhã.`, n.extra && `${count(n.extra, "já venceu", "já venceram")}.`].filter(Boolean).join(" "),
        url: "/financeiro/contas-a-pagar",
      };
    case "despesa_aprovar":
      return { title: "Despesa esperando aprovação", body: `${count(n.total, "despesa precisa", "despesas precisam")} do ok antes de pagar.`, url: "/financeiro/contas-a-pagar" };
  }
}
