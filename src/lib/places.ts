const AREAS: [string, string][] = [
  ["/financeiro/conciliacao", "Conciliação"], ["/financeiro", "Financeiro"], ["/360/api/cron", "Lembretes da manhã"], ["/360/escala", "Escalas"], ["/360/pessoas", "Pessoas"], ["/360/visitantes", "Visitantes"],
  ["/360/cadastro", "Cadastro do visitante"], ["/360/evento", "Eventos"], ["/360/ingresso", "Ingressos"], ["/360/kids", "Kids"], ["/360/familia", "Kids, página dos pais"], ["/360/telao", "Telão do Kids"],
  ["/360/ensinai", "Ensinai"], ["/360/curso", "Ensinai"], ["/360/aluno", "Ensinai, portal do aluno"], ["/360/setores", "Setores"], ["/360/arcas", "Arcas"], ["/360/usuarios", "Usuários"],
  ["/360/configuracoes", "Configurações"], ["/360/relatorio", "Relatório do mês"], ["/360/buscar", "Busca"], ["/360/painel", "Início"], ["/360/conta", "Minha conta"], ["/360/login", "Entrada"],
];

/** "/360/(painel)/kids/page" vira "/360/kids". */
export const cleanRoute = (route: string) => route.replace(/\/\([^)]*\)/g, "").replace(/\/(page|route)$/, "") || "/";

/** Nome da parte do sistema, do jeito que aparece no menu. */
export const placeLabel = (place: string) => (place === "banco" ? "Ao salvar ou consultar dados" : (AREAS.find(([p]) => place.startsWith(p))?.[1] ?? place));
