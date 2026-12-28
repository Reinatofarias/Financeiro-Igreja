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
export function codeMessage(guardian: string, kid: string, code: string): string {
  return `Olá, ${first(guardian)}! ${first(kid)} já está no Kids da Comunidade Proclamai. O código para buscar hoje é *${code}*. Mostre só para a equipe, na hora da saída.`;
}

export function callMessage(guardian: string, kid: string): string {
  return `Olá, ${first(guardian)}! Aqui é do Kids da Comunidade Proclamai. Você pode vir até a sala? É sobre ${first(kid)}.`;
}
