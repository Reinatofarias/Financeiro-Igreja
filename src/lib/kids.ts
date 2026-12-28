import { firstName, say, type Voice } from "./messages.ts";

/** "2 anos", "8 meses", a partir de datas ISO. */
export function ageLabel(birth: string, today: string): string {
  const [by, bm, bd] = birth.split("-").map(Number);
  const [y, m, d] = today.split("-").map(Number);
  const months = (y - by) * 12 + (m - bm) - (d < bd ? 1 : 0);
  if (months < 1) return "recém-nascido";
  if (months < 24) return months === 1 ? "1 mês" : months < 12 ? `${months} meses` : months === 12 ? "1 ano" : `1 ano e ${months - 12} ${months === 13 ? "mês" : "meses"}`;
  return `${Math.floor(months / 12)} anos`;
}

/** Vai para o responsável logo depois da entrada. */
export function codeMessage(voice: Voice, guardian: string, kid: string, code: string, number: number, link: string): string {
  return say(voice, "kids_entrada", { nome: firstName(guardian), crianca: firstName(kid), codigo: code, numero: String(number), link });
}

export function callMessage(voice: Voice, guardian: string, kid: string): string {
  return say(voice, "kids_chamar", { nome: firstName(guardian), crianca: firstName(kid) });
}

export function familyLinkMessage(voice: Voice, guardian: string, link: string): string {
  return say(voice, "kids_link", { nome: firstName(guardian), link });
}

export type FamilyMoment = "entrada" | "saida" | "chamada";
/** O aviso no celular. Sem o nome da criança, porque aparece com a tela bloqueada. */
export function familyNotice(moment: FamilyMoment, number: number | null, family: string): { title: string; body: string; url: string } {
  const who = number ? ` do número ${number}` : "";
  const text = {
    entrada: { title: "Entrada no Kids", body: `Entrada${who} registrada. Toque para ver o código de retirada.` },
    saida: { title: "Saída do Kids", body: `Saída${who} registrada.` },
    chamada: { title: "O Kids está chamando", body: `Venha até a sala${number ? `. É sobre o número ${number}` : ""}.` },
  };
  return { ...text[moment], url: `/360/familia/${family}` };
}
