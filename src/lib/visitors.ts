import type { PushMessage } from "./push.ts";

export type Step = "boas_vindas" | "conversa" | "arca" | "integrado" | "encerrado";
export const OPEN_STEPS = ["boas_vindas", "conversa", "arca"] as const;
export type OpenStep = (typeof OPEN_STEPS)[number];

/** O que fazer em cada passo da trilha, o botão que conclui e para onde vai. O prazo fica no banco. */
export const TRAIL: Record<OpenStep, { label: string; todo: string; done: string; next: Step }> = {
  boas_vindas: { label: "Boas-vindas", todo: "Mandar a mensagem de boas-vindas", done: "Já dei as boas-vindas", next: "conversa" },
  conversa: { label: "Conversa", todo: "Conversar e convidar para uma arca", done: "Já conversei", next: "arca" },
  arca: { label: "Arca", todo: "Acompanhar até a pessoa fazer parte de uma arca", done: "Já faz parte da igreja", next: "integrado" },
};
export const STEP_LABEL: Record<Step, string> = { boas_vindas: TRAIL.boas_vindas.label, conversa: TRAIL.conversa.label, arca: TRAIL.arca.label, integrado: "Faz parte da igreja", encerrado: "Não quis seguir" };
export const SOURCE_LABEL = { qr: "Cadastro pelo QR code", arca: "Visitou uma arca", cadastro: "Cadastro da igreja", evento: "Veio em um evento" } as const;
export const HOW_LABEL = { convite: "Convite de alguém", redes: "Redes sociais", passando: "Passei em frente", evento: "Um evento", outro: "Outro jeito" } as const;

export const isOpen = (step: Step): step is OpenStep => step in TRAIL;

/** Mensagem pronta do WhatsApp para o passo em que a pessoa está. */
export function stepMessage(step: OpenStep, name: string, from: string): string {
  const hi = `Olá, ${name.trim().split(/\s+/)[0]}!`;
  const me = from.trim().split(/[\s@]/)[0];
  if (step === "boas_vindas") return `${hi} Aqui é ${me}, da Comunidade Proclamai. Foi muito bom ter você com a gente! Como foi a sua visita?`;
  if (step === "conversa") return `${hi} Aqui é ${me}, da Comunidade Proclamai. Durante a semana nos reunimos nas arcas, grupos pequenos nas casas. Quer que eu te conte qual fica mais perto de você?`;
  return `${hi} Aqui é ${me}, da Comunidade Proclamai. Como você está? Conseguiu ir a uma das nossas arcas?`;
}

/** Texto do aviso da manhã. Só quantidades: aparece com o celular bloqueado. */
export function visitorReminderText({ mine, unassigned }: { mine: number; unassigned: number }): PushMessage {
  const people = (n: number) => `${n} ${n === 1 ? "visitante" : "visitantes"}`;
  const body = [mine && `${people(mine)} com você.`, unassigned && `${people(unassigned)} sem ninguém cuidando.`].filter(Boolean).join(" ");
  return { title: "Hora de falar com quem visitou", body, url: "/360/visitantes" };
}
