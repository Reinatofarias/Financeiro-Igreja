import type { Metadata } from "next";
import { Abertura } from "@/components/abertura";
import { buscarAgenda, type Evento } from "@/lib/agenda";
import { CULTOS, linkMapa, REDES } from "@/lib/conteudo";

export const metadata: Metadata = { title: "Agenda", description: "Cultos e próximos eventos da Comunidade Proclamai em Igarassu, PE." };
export const revalidate = 900;

const fmt = (o: Intl.DateTimeFormatOptions) => new Intl.DateTimeFormat("pt-BR", { timeZone: "America/Recife", ...o });
const hora = (e: Evento) => (e.diaInteiro ? "O dia todo" : fmt({ hour: "2-digit", minute: "2-digit" }).format(e.inicio));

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
      <Abertura titulo="Agenda">
        {proximo ? (
          <div className="proximo"><h2>Próximo evento</h2><strong>{proximo.titulo}</strong><p>{fmt({ weekday: "long", day: "numeric", month: "long" }).format(proximo.inicio)}, {hora(proximo).toLowerCase()}</p></div>
        ) : <p>Toda semana tem culto na Proclamai. Venha como você está.</p>}
      </Abertura>
      <section className="secao">
        <div className="largura agenda">
          <h2>Toda semana</h2>
          <ul className="semana">{CULTOS.map((c) => <li key={c.dia}><span>{c.dia}</span><strong>{c.hora}</strong><span>{c.nome}</span></li>)}</ul>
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
