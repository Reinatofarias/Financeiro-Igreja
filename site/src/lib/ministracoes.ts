import "server-only";

export type Video = { id: string; titulo: string; pregador?: string; data: string };

const CANAL = "rzPWvhhe4-PGau8YtjHZrQ"; // canal da igreja, sem o "UC" do começo
// O YouTube mantém uma lista pronta para cada tipo de vídeo do canal: longos e transmissões. Os Shorts ficam de fora.
const LISTAS = { mensagens: `UULF${CANAL}`, cultos: `UULV${CANAL}` };

const texto = (s = "") => s.replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&lt;/g, "<").replace(/&gt;/g, ">").replace(/&amp;/g, "&").trim();
const campo = (xml: string, nome: string) => xml.match(new RegExp(`<${nome}>([^<]*)</${nome}>`))?.[1];
const nomeProprio = (s: string) =>
  s.toLocaleLowerCase("pt-BR").replace(/(^|\s)(\p{L})/gu, (_, e, l) => e + l.toLocaleUpperCase("pt-BR")).replace(/ (D[aeo]s?|E) /g, (m) => m.toLowerCase()).replace(/^(Pra?|Dra?)\.? /, "$1. ");

/** A igreja escreve "TÍTULO || PREGADOR". Quando a última parte não é um nome, o título fica inteiro. */
export function separaTitulo(completo: string): Pick<Video, "titulo" | "pregador"> {
  const partes = completo.split(/\s*(?:\|+|\/\/)\s*/).filter(Boolean);
  const nome = partes.at(-1) ?? "";
  if (partes.length < 2 || /\d/.test(nome) || nome.split(" ").length > 5) return { titulo: partes.join(", ") || completo };
  return { titulo: partes.slice(0, -1).join(": "), pregador: nomeProprio(nome) };
}

async function lista(id: string): Promise<Video[]> {
  try {
    const r = await fetch(`https://www.youtube.com/feeds/videos.xml?playlist_id=${id}`, { next: { revalidate: 3600 }, signal: AbortSignal.timeout(8000) });
    if (!r.ok) {
      console.error("ministrações: o YouTube respondeu", r.status);
      return [];
    }
    return (await r.text()).split("<entry>").slice(1).flatMap((e) => {
      const video = campo(e, "yt:videoId"), titulo = campo(e, "title"), data = campo(e, "published");
      return video && titulo && data ? [{ id: video, data, ...separaTitulo(texto(titulo)) }] : [];
    });
  } catch (erro) {
    console.error("ministrações: sem resposta do YouTube", erro instanceof Error ? erro.name : "");
    return [];
  }
}

/** Os 15 vídeos mais novos de cada lista. Vídeo publicado no canal aparece no site em até uma hora. */
export const buscarMensagens = () => lista(LISTAS.mensagens);
export const buscarCultos = () => lista(LISTAS.cultos);
