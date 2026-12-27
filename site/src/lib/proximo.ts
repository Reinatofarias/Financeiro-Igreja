type Culto = { dia: string; hora: string; nome: string; semana: number; inicio: number };

const DIA = 86_400_000;
const DURACAO = 2; // Horas em que o culto ainda conta como "agora" depois de começar.

/** O próximo culto a partir de `agora`, no horário de Pernambuco (UTC-3, sem horário de verão). */
export function proximoCulto<C extends Culto>(cultos: readonly C[], agora: Date): { culto: C; quando: string } {
  const local = new Date(agora.getTime() - 3 * 3_600_000);
  const hora = local.getUTCHours() + local.getUTCMinutes() / 60;
  const [primeiro] = cultos
    .map((culto) => {
      let dias = (culto.semana - local.getUTCDay() + 7) % 7;
      if (dias === 0 && hora >= culto.inicio + DURACAO) dias = 7;
      return { culto, dias };
    })
    .sort((a, b) => a.dias - b.dias);
  const { culto, dias } = primeiro;
  if (dias === 0) return { culto, quando: hora >= culto.inicio ? "Começou agora há pouco" : "É hoje" };
  if (dias === 1) return { culto, quando: "É amanhã" };
  const data = new Date(local.getTime() + dias * DIA);
  const dd = String(data.getUTCDate()).padStart(2, "0");
  const mm = String(data.getUTCMonth() + 1).padStart(2, "0");
  return { culto, quando: `Próximo: ${dd}/${mm}` };
}
