import Image from "next/image";
import Link from "next/link";
import { CULTOS, GESTAO, IGREJA, MENU, MENU_IGREJA, MENU_PARTICIPE, REDES, VISITA } from "@/lib/conteudo";
import { Icone } from "./icones";

export function Rodape() {
  return (
    <footer className="rodape">
      <div className="largura rodape-grade">
        <div className="rodape-marca">
          <Image src="/marca/logo-branco.webp" alt="Comunidade Proclamai" width={1200} height={455} sizes="220px" />
          <p>{IGREJA.rodape}</p>
          <div className="redes">
            {REDES.map((r) => <a key={r.nome} href={r.url} target="_blank" rel="noopener noreferrer" aria-label={r.nome}><Icone nome={r.icone} tam={22} /></a>)}
          </div>
        </div>
        <div>
          <h2>Cultos</h2>
          {CULTOS.map((c) => <p key={c.dia}><strong>{c.dia === "Domingo" ? "Domingos" : "Sextas"} às {c.hora}</strong><br />{c.nome}</p>)}
        </div>
        <div>
          <h2>Onde estamos</h2>
          <p>{IGREJA.endereco}<br />{IGREJA.bairro}</p>
          <p><a href={`tel:+${IGREJA.whatsapp}`}>{IGREJA.telefone}</a><br /><a href={`mailto:${IGREJA.email}`}>{IGREJA.email}</a></p>
        </div>
        <nav aria-label="Rodapé">
          <h2>Páginas</h2>
          <ul>{[VISITA, ...MENU_IGREJA, ...MENU_PARTICIPE, ...MENU, GESTAO].map((m) => <li key={m.href}><Link href={m.href}>{m.nome}</Link></li>)}</ul>
        </nav>
      </div>
      <p className="largura rodape-fim">© {new Date().getFullYear()} {IGREJA.nomeCompleto}. Todos os direitos reservados.</p>
    </footer>
  );
}
