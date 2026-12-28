import { CHURCH_NAME } from "./church.ts";

/** "2 anos", "8 meses", a partir de datas ISO. */
export function ageLabel(birth: string, today: string): string {
  const [by, bm, bd] = birth.split("-").map(Number);
  const [y, m, d] = today.split("-").map(Number);
  const months = (y - by) * 12 + (m - bm) - (d < bd ? 1 : 0);
  if (months < 1) return "recém-nascido";
  if (months < 24) return months === 1 ? "1 mês" : months < 12 ? `${months} meses` : months === 12 ? "1 ano" : `1 ano e ${months - 12} ${months === 13 ? "mês" : "meses"}`;
  return `${Math.floor(months / 12)} anos`;
}

const first = (name: string) => name.trim().split(/\s+/)[0];

/** Vai para o responsável logo depois da entrada. */
export function codeMessage(guardian: string, kid: string, code: string, number: number, link: string): string {
  return `Olá, ${first(guardian)}! ${first(kid)} já está no Kids da ${CHURCH_NAME}, com o número *${number}*. O código para buscar hoje é *${code}*. Mostre só para a equipe, na hora da saída.\n\nAcompanhe por aqui e ative os avisos no celular: ${link}`;
}

export function callMessage(guardian: string, kid: string): string {
  return `Olá, ${first(guardian)}! Aqui é do Kids da ${CHURCH_NAME}. Você pode vir até a sala? É sobre ${first(kid)}.`;
}

export function familyLinkMessage(guardian: string, link: string): string {
  return `Olá, ${first(guardian)}! Por este link você acompanha as crianças no Kids da ${CHURCH_NAME} e recebe os avisos no celular. Ele é da sua família, então mande só para quem cuida delas: ${link}`;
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
