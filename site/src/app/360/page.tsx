import type { Metadata } from "next";
import Image from "next/image";

export const metadata: Metadata = { title: "Proclamai360", description: "A gestão da Comunidade Proclamai em um só lugar.", robots: { index: false } };

export default function Gestao() {
  return (
    <section className="gestao">
      <div className="largura">
        <div>
          <h1>Proclamai<span>360</span></h1>
          <p className="grande">A gestão da Comunidade Proclamai em um só lugar. Acesso para a equipe da igreja, com e-mail e senha.</p>
          {/* Sistema separado: precisa de carregamento completo, por isso <a> e não <Link>. */}
          <a className="botao claro" href="/financeiro">Entrar no financeiro</a>
        </div>
        <Image src="/marca/simbolo-branco.webp" alt="" width={640} height={640} preload sizes="(max-width: 900px) 60vw, 34rem" />
      </div>
    </section>
  );
}
