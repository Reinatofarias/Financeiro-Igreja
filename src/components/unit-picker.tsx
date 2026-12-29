"use client";

import { usePathname, useRouter } from "next/navigation";
import { useTransition } from "react";
import { buttonStyles, Card } from "@/components/ui";
import { chooseUnit } from "@/lib/unit-actions";

export type Unit = { id: string; name: string };

/** Escolha da unidade no alto da tela. Só aparece para quem vê mais de uma. */
export function UnitSwitch({ units, unit, className = "" }: { units: Unit[]; unit: string | null; className?: string }) {
  const [pending, start] = useTransition();
  const router = useRouter();
  const path = usePathname();
  return (
    <select
      aria-label="Unidade da igreja"
      value={unit ?? ""}
      disabled={pending}
      onChange={(e) => {
        const id = e.target.value;
        start(async () => {
          await chooseUnit(id);
          // Quem está na página de uma pessoa ou arca volta para a lista: ela pode ser de outra unidade.
          if (path.split("/").length > 3 && !path.startsWith("/360/configuracoes")) router.push(path.split("/").slice(0, 3).join("/"));
        });
      }}
      className={`min-h-11 min-w-0 truncate rounded-lg border-0 bg-black/15 px-3 text-sm font-medium text-white disabled:opacity-60 [&>option]:text-ink ${className}`}
    >
      <option value="">Igreja toda</option>
      {units.map((u) => <option key={u.id} value={u.id}>{u.name}</option>)}
    </select>
  );
}

/** No lugar de um formulário, quando falta dizer em qual unidade o cadastro entra. */
export function ChooseUnit({ units, title = "Em qual unidade?" }: { units: Unit[]; title?: string }) {
  const [pending, start] = useTransition();
  return (
    <Card title={title}>
      <div className="flex flex-wrap gap-2">
        {units.map((u) => <button key={u.id} type="button" disabled={pending} className={buttonStyles.secondary} onClick={() => start(() => chooseUnit(u.id))}>{u.name}</button>)}
      </div>
      <p className="mt-3 text-sm text-muted">O sistema passa a mostrar esta unidade. Você troca quando quiser no alto da tela.</p>
    </Card>
  );
}
