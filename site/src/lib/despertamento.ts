/** Plano anual de temáticas da igreja. Cada mês tem um tema e quatro semanas. */
export const TEMA_ANO = 2027;
/** O mesmo plano, para baixar e compartilhar. Se um tema mudar aqui, o PDF precisa ser refeito. */
export const TEMA_PDF = "/Despertamento-2027-Comunidade-Proclamai.pdf";
export const TEMA_INTRO = "Um ano de despertar espiritual: ouvir a voz de Deus, reconhecer nossa identidade em Cristo, viver pela Palavra, manifestar o Espírito e cumprir o propósito do Senhor.";
export const TEMA_PROPOSTA = "A proposta é que o despertamento não seja apenas um assunto pregado durante o ano, mas uma jornada de transformação: despertar para ouvir, conhecer, viver e cumprir a vontade de Deus.";

/** Cada etapa cobre três meses, na ordem do ano. */
export const ETAPAS = [
  { nome: "Ouvir", periodo: "Janeiro a março", texto: "Despertar para Deus, para a realidade espiritual e para a liberdade em Cristo." },
  { nome: "Conhecer", periodo: "Abril a junho", texto: "Despertar para a identidade, a Palavra e a ação do Espírito." },
  { nome: "Viver", periodo: "Julho a setembro", texto: "Despertar para a santidade, a comunhão e o serviço." },
  { nome: "Cumprir", periodo: "Outubro a dezembro", texto: "Despertar para a missão, a perseverança e a consagração." },
];

/** De janeiro a dezembro. O tema completa a frase "Despertar para...". */
export const TEMAS: { tema: string; semanas: [string, string, string, string] }[] = [
  { tema: "a voz de Deus", semanas: ["O despertar começa quando Deus fala.", "Aprendendo a reconhecer a voz do Senhor.", "Quando ouvir exige uma resposta.", "Uma geração sensível à direção de Deus."] },
  { tema: "a realidade espiritual", semanas: ["Além do que os olhos podem ver.", "Discernindo as batalhas espirituais.", "Vigilância: não durma espiritualmente.", "Uma vida consciente da presença de Deus."] },
  { tema: "a liberdade em Cristo", semanas: ["Reconhecendo as prisões da alma.", "A verdade que liberta.", "Rompendo com os padrões do passado.", "Vivendo a liberdade que Cristo conquistou."] },
  { tema: "nossa identidade em Cristo", semanas: ["Descobrindo quem somos em Cristo.", "Filhos, não escravos.", "Uma nova criatura, uma nova mentalidade.", "Vivendo de acordo com nossa identidade."] },
  { tema: "a Palavra e a sabedoria", semanas: ["A Palavra que ilumina o caminho.", "Uma mente transformada pela verdade.", "Sabedoria para as escolhas da vida.", "Praticantes da Palavra, não apenas ouvintes."] },
  { tema: "a ação do Espírito Santo", semanas: ["O Espírito que vivifica.", "Cheios do Espírito, guiados por Ele.", "Dons espirituais para edificação da Igreja.", "O fruto que revela uma vida transformada."] },
  { tema: "a santidade e a obediência", semanas: ["O chamado para uma vida separada.", "Obediência mesmo quando custa.", "Santidade nas pequenas escolhas.", "Integridade diante de Deus e dos homens."] },
  { tema: "a comunhão e a unidade", semanas: ["Chamados para caminhar juntos.", "O poder da unidade no Corpo de Cristo.", "Perdão, reconciliação e maturidade.", "Uma Igreja que ama, acolhe e permanece unida."] },
  { tema: "o serviço e a formação de líderes", semanas: ["O chamado para servir.", "Liderança segundo o coração de Deus.", "Formando pessoas, não apenas ocupando funções.", "Multiplicando discípulos e desenvolvendo chamados."] },
  { tema: "a missão e o propósito", semanas: ["A Igreja existe para cumprir uma missão.", "Despertando para o chamado de alcançar vidas.", "Cada cristão, um agente do Reino.", "Vivendo com propósito onde Deus nos plantou."] },
  { tema: "a perseverança e a fidelidade", semanas: ["Permanecendo firmes em tempos difíceis.", "A fidelidade que não depende das circunstâncias.", "Não retroceder diante das adversidades.", "Até o fim: uma caminhada de perseverança."] },
  { tema: "uma vida de consagração e continuidade", semanas: ["Uma vida inteiramente entregue a Deus.", "Consagração que vai além das palavras.", "Mantendo a chama acesa.", "Um despertamento que não termina aqui."] },
];

/**
 * Posição de hoje no ano temático, de 0 (janeiro, semana 1) a 47 (dezembro, semana 4), no horário de Pernambuco.
 * As semanas viram nos dias 1, 8, 15 e 22, então o primeiro domingo do mês cai sempre na semana 1; a quarta vai até o fim do mês.
 * Antes do ano começar devolve -1; depois que ele termina, 48.
 */
export function semanaDoAno(agora: Date): number {
  const [ano, mes, dia] = new Intl.DateTimeFormat("en-CA", { timeZone: "America/Recife" }).format(agora).split("-").map(Number);
  if (ano !== TEMA_ANO) return ano < TEMA_ANO ? -1 : TEMAS.length * 4;
  return (mes - 1) * 4 + Math.min(3, Math.floor((dia - 1) / 7));
}
