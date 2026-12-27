"use client";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { GESTAO, VISITA } from "@/lib/conteudo";

// Páginas que já trazem os horários ou que não são para visitantes.
const SEM_CONVITE = ["/", "/eventos", VISITA.href, GESTAO.href];

export function ProximoPasso() {
  if (SEM_CONVITE.includes(usePathname())) return null;
  return (
    <section className="passo">
      <div className="largura">
        <h2>Venha estar com a gente</h2>
        <Link className="botao claro" href={VISITA.href}>{VISITA.nome}</Link>
      </div>
    </section>
  );
}
