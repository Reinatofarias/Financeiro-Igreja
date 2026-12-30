/** O que uma mensagem pronta precisa saber da igreja. */
export type Voice = { name: string; messages: Record<string, string> };

type Template = { label: string; vars: string[]; text: string; must?: string };

/** Mensagens prontas do WhatsApp. O administrador muda o texto em Configurações; o que está aqui é o padrão. */
export const MESSAGES = {
  visitante_boas_vindas: { label: "Boas-vindas a quem visitou", vars: ["nome", "quem", "igreja"], text: "Olá, {nome}! Aqui é {quem}, da {igreja}. Foi muito bom ter você com a gente! Como foi a sua visita?" },
  visitante_conversa: { label: "Convite para uma arca", vars: ["nome", "quem", "igreja"], text: "Olá, {nome}! Aqui é {quem}, da {igreja}. Durante a semana nos reunimos nas arcas, grupos pequenos nas casas. Quer que eu te conte qual fica mais perto de você?" },
  visitante_arca: { label: "Saber se a pessoa foi à arca", vars: ["nome", "quem", "igreja"], text: "Olá, {nome}! Aqui é {quem}, da {igreja}. Como você está? Conseguiu ir a uma das nossas arcas?" },
  setor_contato: { label: "Primeiro contato do setor", vars: ["nome", "quem", "igreja"], text: "Olá, {nome}! Aqui é {quem}, da {igreja}. Tudo bem? Quando fica bom para a gente conversar?" },
  arca_convite: { label: "Chamar para o encontro", vars: ["nome", "quando", "arca", "onde"], text: "Olá, {nome}! {quando} tem encontro da arca {arca}{onde}. Vai ser muito bom ter você com a gente. Você vem?" },
  arca_visitou: { label: "Para quem visitou a arca", vars: ["nome", "arca", "encontro"], text: "Olá, {nome}! Foi muito bom ter você com a gente na arca {arca}. {encontro} Esperamos você de novo!" },
  arca_falta: { label: "Para quem está faltando", vars: ["nome", "arca"], text: "Olá, {nome}! Sentimos sua falta na arca {arca}. Está tudo bem com você? Podemos orar por alguma coisa?" },
  escala: { label: "Convite para servir na escala", vars: ["nome", "setor", "titulo", "dia", "funcao", "link"], must: "link", text: "Olá, {nome}! Você está na escala de {setor}.\n\n*{titulo}*\n{dia}\nFunção: {funcao}\n\nConfirme por aqui, por favor:\n{link}" },
  evento_inscrito: { label: "Falar com quem se inscreveu", vars: ["nome", "quem", "igreja", "evento"], text: "Olá, {nome}! Aqui é {quem}, da {igreja}. É sobre a sua inscrição em \"{evento}\"." },
  evento_cancelado: { label: "Avisar que o evento foi cancelado", vars: ["nome", "quem", "igreja", "evento"], text: "Olá, {nome}! Aqui é {quem}, da {igreja}. Passando para avisar que o evento \"{evento}\" foi cancelado." },
  kids_entrada: { label: "Entrada da criança, com o código", vars: ["nome", "crianca", "igreja", "numero", "codigo", "link"], must: "codigo", text: "Olá, {nome}! {crianca} já está no Kids da {igreja}, com o número *{numero}*. O código para buscar hoje é *{codigo}*. Mostre só para a equipe, na hora da saída.\n\nAcompanhe por aqui e ative os avisos no celular: {link}" },
  kids_chamar: { label: "Chamar o responsável", vars: ["nome", "crianca", "igreja"], text: "Olá, {nome}! Aqui é do Kids da {igreja}. Você pode vir até a sala? É sobre {crianca}." },
  kids_link: { label: "Link da família", vars: ["nome", "igreja", "link"], must: "link", text: "Olá, {nome}! Por este link você acompanha as crianças no Kids da {igreja} e recebe os avisos no celular. Ele é da sua família, então mande só para quem cuida delas: {link}" },
  ensinai_link: { label: "Link do aluno", vars: ["nome", "igreja", "curso", "link"], must: "link", text: "Olá, {nome}! Aqui é do Ensinai, da {igreja}. Este é o seu link para assistir às aulas de \"{curso}\" e ver as suas notas: {link}\n\nEle é só seu. Guarde esta mensagem." },
  ensinai_resposta: { label: "Resposta do professor", vars: ["nome", "igreja", "aula", "link"], must: "link", text: "Olá, {nome}! Aqui é do Ensinai, da {igreja}. O professor respondeu a sua mensagem na aula \"{aula}\": {link}" },
} satisfies Record<string, Template>;
export type MessageKey = keyof typeof MESSAGES;
export const messageInfo = (key: MessageKey): Template => MESSAGES[key];

export const MESSAGE_GROUPS: { group: string; keys: MessageKey[] }[] = [
  { group: "Visitantes", keys: ["visitante_boas_vindas", "visitante_conversa", "visitante_arca"] },
  { group: "Arcas", keys: ["arca_convite", "arca_visitou", "arca_falta"] },
  { group: "Setores e escalas", keys: ["setor_contato", "escala"] },
  { group: "Eventos", keys: ["evento_inscrito", "evento_cancelado"] },
  { group: "Kids", keys: ["kids_entrada", "kids_chamar", "kids_link"] },
  { group: "Ensinai", keys: ["ensinai_link", "ensinai_resposta"] },
];

/** Exemplo de cada palavra entre chaves, para mostrar como a mensagem chega. */
export const EXAMPLES: Record<string, string> = {
  nome: "Ana", quem: "Lia", quando: "Hoje, às 19:30,", arca: "Monte Sinai", onde: ", em Rua das Flores, 10", encontro: "Nosso encontro é quinta-feira às 19:30.",
  setor: "Adorai", titulo: "Culto de domingo", dia: "domingo, 3 de janeiro, às 17:00", funcao: "Vocal", evento: "Conferência", crianca: "Davi", numero: "7", codigo: "0482",
  curso: "Primeiros passos", aula: "Aula 1", link: "https://exemplo.com/link",
};

/** Troca as palavras entre chaves. A que não existe fica como está, para dar para ver o erro. */
export const fill = (text: string, vars: Record<string, string>) =>
  text.replace(/\{([a-z]+)\}/g, (all, k: string) => (Object.hasOwn(vars, k) ? vars[k] : all)).replace(/ {2,}/g, " ").trim();

export const say = (voice: Voice, key: MessageKey, vars: Record<string, string>) => fill(voice.messages[key]?.trim() || MESSAGES[key].text, { igreja: voice.name, ...vars });

/** O que está errado no texto, ou nulo. */
export function messageProblem(key: MessageKey, text: string): string | null {
  const { vars, must } = messageInfo(key);
  if (text.length > 1000) return "Resuma em até 1000 letras.";
  const unknown = [...text.matchAll(/\{([^}]*)\}/g)].map((m) => m[1]).find((v) => !vars.includes(v));
  if (unknown !== undefined) return `{${unknown}} não existe nesta mensagem. Use só as palavras da lista.`;
  if (must && !text.includes(`{${must}}`)) return `Esta mensagem precisa ter {${must}}.`;
  return null;
}

/** Só o primeiro nome. O de quem escreve pode vir como e-mail. */
export const firstName = (name: string) => name.trim().split(/[\s@]+/)[0];
