"use client";
import Image from "next/image";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { GESTAO, MENU, MENU_IGREJA, MENU_PARTICIPE, VISITA } from "@/lib/conteudo";
import { Icone } from "./icones";

const GRUPOS = [
  { nome: "A Igreja", itens: MENU_IGREJA },
  { nome: "Participe", itens: MENU_PARTICIPE },
];

export function Cabecalho() {
  const caminho = usePathname();
  const [rolou, setRolou] = useState(false);
  const [aberto, setAberto] = useState(false);
  const [grupo, setGrupo] = useState<string | null>(null);
  const menu = useRef<HTMLElement>(null);

  useEffect(() => {
    const f = () => setRolou(window.scrollY > 80);
    f();
    window.addEventListener("scroll", f, { passive: true });
    return () => window.removeEventListener("scroll", f);
  }, []);

  useEffect(() => {
    document.body.style.overflow = aberto ? "hidden" : "";
    const tecla = (e: KeyboardEvent) => { if (e.key === "Escape") { setAberto(false); setGrupo(null); } };
    const fora = (e: PointerEvent) => { if (!menu.current?.contains(e.target as Node)) setGrupo(null); };
    window.addEventListener("keydown", tecla);
    window.addEventListener("pointerdown", fora);
    return () => { document.body.style.overflow = ""; window.removeEventListener("keydown", tecla); window.removeEventListener("pointerdown", fora); };
  }, [aberto]);

  const fechar = () => { setAberto(false); setGrupo(null); };
  const atual = (href: string) => (caminho === href ? "page" : undefined);

  return (
      <header className="cabecalho" data-rolou={rolou} data-aberto={aberto}>
        <div className="largura">
          <Link href="/" className="marca" onClick={fechar} aria-label="Comunidade Proclamai, página inicial">
            <Image src="/marca/logo-branco.webp" alt="" width={1200} height={455} preload sizes="160px" />
          </Link>
          <button type="button" className="abre-menu" aria-expanded={aberto} aria-controls="menu" onClick={() => setAberto(!aberto)}>
            <Icone nome={aberto ? "fechar" : "menu"} tam={26} />
            <span className="so-leitor">{aberto ? "Fechar menu" : "Abrir menu"}</span>
          </button>
          <nav id="menu" ref={menu} aria-label="Principal">
            <ul>
              {GRUPOS.map((g) => (
              <li key={g.nome} className="tem-sub" data-aberto={grupo === g.nome}>
                <button type="button" aria-expanded={grupo === g.nome} onClick={() => setGrupo(grupo === g.nome ? null : g.nome)}>{g.nome} <Icone nome="seta" tam={14} /></button>
                <ul>
                  {g.itens.map((m) => <li key={m.href}><Link href={m.href} aria-current={atual(m.href)} onClick={fechar}>{m.nome}</Link></li>)}
                </ul>
              </li>
              ))}
              {MENU.map((m) => <li key={m.href}><Link href={m.href} aria-current={atual(m.href)} onClick={fechar}>{m.nome}</Link></li>)}
              <li><Link href={VISITA.href} className="botao-visita" aria-current={atual(VISITA.href)} onClick={fechar}>{VISITA.nome}</Link></li>
              <li><Link href={GESTAO.href} className="botao-entrar" aria-current={atual(GESTAO.href)} onClick={fechar}><Icone nome="entrar" tam={17} /> Entrar</Link></li>
            </ul>
          </nav>
        </div>
      </header>
  );
}
