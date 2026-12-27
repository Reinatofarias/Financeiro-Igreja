"use client";
import Image from "next/image";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { MENU, MENU_IGREJA, PROJETOS } from "@/lib/conteudo";
import { Icone } from "./icones";
import { BotaoRadio } from "./radio";

export function Cabecalho() {
  const caminho = usePathname();
  const [rolou, setRolou] = useState(false);
  const [aberto, setAberto] = useState(false);
  const [igreja, setIgreja] = useState(false);
  const sub = useRef<HTMLLIElement>(null);

  useEffect(() => {
    const f = () => setRolou(window.scrollY > 80);
    f();
    window.addEventListener("scroll", f, { passive: true });
    return () => window.removeEventListener("scroll", f);
  }, []);

  useEffect(() => {
    document.body.style.overflow = aberto ? "hidden" : "";
    const tecla = (e: KeyboardEvent) => { if (e.key === "Escape") { setAberto(false); setIgreja(false); } };
    const fora = (e: PointerEvent) => { if (!sub.current?.contains(e.target as Node)) setIgreja(false); };
    window.addEventListener("keydown", tecla);
    window.addEventListener("pointerdown", fora);
    return () => { document.body.style.overflow = ""; window.removeEventListener("keydown", tecla); window.removeEventListener("pointerdown", fora); };
  }, [aberto]);

  const fechar = () => { setAberto(false); setIgreja(false); };
  const atual = (href: string) => (caminho === href ? "page" : undefined);

  return (
    <>
      <div className="faixa">
        <div className="largura">
          <BotaoRadio className="faixa-radio" />
          <div className="faixa-projetos">
            <span>Nossos projetos</span>
            {PROJETOS.map((p) => <a key={p.id} href={p.url} target="_blank" rel="noopener noreferrer">{p.nome}</a>)}
          </div>
        </div>
      </div>
      <header className="cabecalho" data-rolou={rolou} data-aberto={aberto}>
        <div className="largura">
          <Link href="/" className="marca" onClick={fechar} aria-label="Comunidade Proclamai, página inicial">
            <Image src="/marca/logo-branco.webp" alt="" width={1200} height={455} preload sizes="160px" />
          </Link>
          <button type="button" className="abre-menu" aria-expanded={aberto} aria-controls="menu" onClick={() => setAberto(!aberto)}>
            <Icone nome={aberto ? "fechar" : "menu"} tam={26} />
            <span className="so-leitor">{aberto ? "Fechar menu" : "Abrir menu"}</span>
          </button>
          <nav id="menu" aria-label="Principal">
            <ul>
              <li ref={sub} className="tem-sub" data-aberto={igreja}>
                <button type="button" aria-expanded={igreja} onClick={() => setIgreja(!igreja)}>A Igreja <Icone nome="seta" tam={14} /></button>
                <ul>
                  {MENU_IGREJA.map((m) => <li key={m.href}><Link href={m.href} aria-current={atual(m.href)} onClick={fechar}>{m.nome}</Link></li>)}
                </ul>
              </li>
              {MENU.map((m) => <li key={m.href}><Link href={m.href} aria-current={atual(m.href)} onClick={fechar}>{m.nome}</Link></li>)}
              <li><Link href="/portal" className="botao-portal" aria-current={atual("/portal")} onClick={fechar}>Portal</Link></li>
            </ul>
          </nav>
        </div>
      </header>
    </>
  );
}
