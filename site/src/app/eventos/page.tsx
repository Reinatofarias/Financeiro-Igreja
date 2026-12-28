import type { Metadata } from "next";
import { Abertura } from "@/components/abertura";
import { ListaDeCultos } from "@/components/lista-de-cultos";
import { buscarAgenda, type Evento } from "@/lib/agenda";
import { linkMapa, REDES } from "@/lib/conteudo";

export const metadata: Metadata = { title: "Agenda", description: "Cultos e próximos eventos da Comunidade Proclamai em Igarassu, PE." };
export const revalidate = 300;

const fmt = (o: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat("pt-BR", { timeZone: "America/Recife", ...o });
const relogio = fmt({ hour: "2-digit", minute: "2-digit" });
function hora(e: Evento) {
  if (e.diaInteiro) return "O dia todo";
  if (!e.fim) return relogio.format(e.inicio);
  if (e.fim.getTime() - e.inicio.getTime() < 12 * 3_600_000) return `${relogio.format(e.inicio)} às ${relogio.format(e.fim)}`;
  return `${relogio.format(e.inicio)}, até ${fmt({ day: "numeric", month: "long" }).format(e.fim)}`;
}

export default async function Eventos() {
  const agenda = await buscarAgenda();
  const eventos = agenda.estado === "ok" ? agenda.eventos : [];
  const [proximo] = eventos;
  const meses = new Map<string, Evento[]>();
  for (const e of eventos) {
    const m = fmt({ month: "long", year: "numeric" }).format(e.inicio);
    meses.set(m, [...(meses.get(m) ?? []), e]);
  }
  return (
    <>
      <Abertura titulo="Agenda" foto="/fotos/adriano.webp" foco="58% 40%">
        {proximo ? (
          <div className="proximo"><h2>Próximo evento</h2><strong>{proximo.titulo}</strong><p>{fmt({ weekday: "long", day: "numeric", month: "long" }).format(proximo.inicio)}, {hora(proximo).toLowerCase()}</p>{proximo.inscricao && <a className="botao claro" href={proximo.inscricao.href}>{proximo.inscricao.texto}</a>}</div>
        ) : <p>Toda semana tem culto na Proclamai. Venha como você está.</p>}
      </Abertura>
      <section className="secao">
        <div className="largura agenda">
          <h2>Toda semana</h2>
          <ListaDeCultos />
          {[...meses].map(([mes, lista]) => (
            <div key={mes} className="mes">
              <h2>{mes}</h2>
              <ul>
                {lista.map((e) => (
                  <li key={e.id}>
                    <time dateTime={e.inicio.toISOString()}><strong>{fmt({ day: "2-digit" }).format(e.inicio)}</strong>{fmt({ weekday: "short" }).format(e.inicio)}</time>
                    <div>
                      <h3>{e.titulo}</h3>
                      <p>{hora(e)}{e.local && <>, <a href={linkMapa(e.local)} target="_blank" rel="noopener noreferrer">{e.local}</a></>}</p>
                      {e.descricao && <p className="descricao">{e.descricao}</p>}
                      {/* A inscrição é do Proclamai360, outro projeto: precisa de carregamento completo. */}
                      {e.inscricao && <a className="botao" href={e.inscricao.href} aria-label={`${e.inscricao.texto}: ${e.titulo}`}>{e.inscricao.texto}</a>}
                    </div>
                  </li>
                ))}
              </ul>
            </div>
          ))}
          {eventos.length === 0 && (
            <p className="vazio">
              {agenda.estado === "ok" ? "Nenhum evento especial programado no momento." : "Os eventos especiais não puderam ser carregados agora."}{" "}
              Acompanhe as novidades no <a href={REDES[0].url} target="_blank" rel="noopener noreferrer">Instagram da igreja</a>.
            </p>
          )}
        </div>
      </section>
    </>
  );
}
