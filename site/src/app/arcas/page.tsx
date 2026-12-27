import type { Metadata } from "next";
import Image from "next/image";
import { Abertura } from "@/components/abertura";
import { ViraCarta } from "@/components/vira-carta";
import { ARCAS, linkMapa, linkWhatsapp } from "@/lib/conteudo";

export const metadata: Metadata = { title: "Nossas Arcas", description: "Conheça os grupos de relacionamento da Comunidade Proclamai em Igarassu e no Recife." };

export default function Arcas() {
  return (
    <>
      <Abertura titulo="Nossas Arcas" foto="/fotos/servir.webp" foco="50% 50%"><p>Conheça os grupos de relacionamento da nossa comunidade.</p></Abertura>
      <section className="secao">
        <div className="largura cartas tres">
          {ARCAS.map((a) => (
            <ViraCarta key={a.id} nome={a.nome} cor={a.cor} frente={<Image src={`/arcas/${a.id}.webp`} alt="" width={560} height={560} sizes="240px" />}>
              {a.endereco && <address>{a.endereco}{a.complemento && <><br />{a.complemento}</>}</address>}
              {a.texto && <p>{a.texto}</p>}
              <div className="carta-acoes">
                {a.endereco && <a href={linkMapa(a.endereco)} target="_blank" rel="noopener noreferrer">Ver no mapa</a>}
                <a href={linkWhatsapp(`Olá! Quero saber mais sobre a arca ${a.nome}.`)} target="_blank" rel="noopener noreferrer">Saiba mais</a>
              </div>
            </ViraCarta>
          ))}
        </div>
      </section>
    </>
  );
}
