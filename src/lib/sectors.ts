export type ReferralStatus = "aberto" | "atendendo" | "concluido" | "cancelado";
export const REFERRAL_LABEL: Record<ReferralStatus, string> = { aberto: "Esperando", atendendo: "Em atendimento", concluido: "Concluído", cancelado: "Cancelado" };

/** Quando encaminhar alguém para cada setor. Aparece para quem escolhe o setor. */
const WHEN: Record<string, string> = {
  semeai: "Para quem quer participar das ações de evangelismo.",
  consolidacao: "Para visitantes e novos membros que precisam conhecer melhor a igreja.",
  libertai: "Para aconselhamento, cura e libertação.",
  midia: "Para quem quer servir na comunicação e nas transmissões.",
  teens: "Para adolescentes e jovens.",
  proclamarte: "Para quem quer servir com dança ou teatro.",
  diaconato: "Para quem quer servir na recepção e na organização, ou precisa de apoio.",
  ensinai: "Para quem quer estudar a Bíblia ou fazer a Rota Proclamai.",
  adorai: "Para quem quer servir no louvor.",
  clamai: "Para quem precisa de oração ou quer interceder.",
  amai: "Para casais e famílias.",
  kids: "Para famílias com crianças.",
};
export const whenToRefer = (slug: string) => WHEN[slug] ?? "";

/** No Libertai o assunto é íntimo: o sistema guarda só a data e quem atendeu. */
export const isConfidential = (slug: string) => slug === "libertai";

/** Primeira mensagem do setor para quem foi encaminhado. Não diz o assunto, porque outra pessoa pode ler o celular. */
export function referralMessage(name: string, from: string): string {
  return `Olá, ${name.trim().split(/\s+/)[0]}! Aqui é ${from.trim().split(/[\s@]/)[0]}, da Comunidade Proclamai. Tudo bem? Quando fica bom para a gente conversar?`;
}
