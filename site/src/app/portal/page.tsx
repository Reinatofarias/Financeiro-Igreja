import type { Metadata } from "next";
import Link from "next/link";
import { Abertura } from "@/components/abertura";
import { BotaoRadio } from "@/components/radio";

export const metadata: Metadata = { title: "Portal", description: "Os acessos da Comunidade Proclamai em um só lugar." };

const ACESSOS = [
  { href: "/leitura", nome: "Leitura bíblica", texto: "A leitura de hoje e o plano do ano, com suas marcações." },
  { href: "/eventos", nome: "Agenda", texto: "Os cultos da semana e os próximos eventos." },
  { href: "/arcas", nome: "Arcas", texto: "Os endereços dos grupos de relacionamento." },
  { href: "/contribuicoes", nome: "Contribuições", texto: "As chaves Pix da igreja e dos projetos, prontas para copiar." },
  { href: "/fale_conosco", nome: "Pedido de oração", texto: "Envie seu pedido para a equipe da igreja." },
];

export default function Portal() {
  return (
    <>
      <Abertura titulo="Portal Proclamai"><p>Os acessos da nossa comunidade em um só lugar.</p><BotaoRadio className="botao claro" /></Abertura>
      <section className="secao">
        <div className="largura portal">
          <div className="portal-equipe">
            <h2>Proclamai Finance</h2>
            <p>O sistema financeiro da igreja: contas, lançamentos, conciliação e relatórios. Acesso só para a equipe autorizada, com e-mail e senha.</p>
            {/* Sistema separado: precisa de carregamento completo, por isso <a> e não <Link>. */}
            <a className="botao claro" href="/financeiro">Entrar no financeiro</a>
          </div>
          <div>
            <h2>Para toda a comunidade</h2>
            <ul>{ACESSOS.map((a) => <li key={a.nome}><Link href={a.href}><strong>{a.nome}</strong><span>{a.texto}</span></Link></li>)}</ul>
          </div>
        </div>
      </section>
    </>
  );
}
