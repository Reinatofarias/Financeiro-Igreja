"use client";

import { useOptimistic, useState, useTransition } from "react";
import { setNotice } from "./actions";

/** Liga e desliga um aviso na hora, sem botão de salvar. */
export function NoticeSwitch({ kind, label, who, on }: { kind: string; label: string; who: string; on: boolean }) {
  const [shown, show] = useOptimistic(on);
  const [busy, start] = useTransition();
  const [error, setError] = useState("");
  return (
    <div>
      <button
        type="button"
        role="switch"
        aria-checked={shown}
        disabled={busy}
        className="group flex min-h-14 w-full items-center gap-4 py-2 text-left"
        onClick={() =>
          start(async () => {
            show(!on);
            const r = await setNotice(kind, !on);
            setError(r && !r.ok ? r.message : "");
          })
        }
      >
        <span className="min-w-0 flex-1">
          <span className="block font-medium">{label}</span>
          <span className="block text-xs text-muted">{who}</span>
        </span>
        <span aria-hidden className="relative h-7 w-12 shrink-0 rounded-full bg-muted/40 transition-colors group-aria-checked:bg-brand">
          <span className="absolute left-0.5 top-0.5 h-6 w-6 rounded-full bg-white shadow transition-transform group-aria-checked:translate-x-5" />
        </span>
      </button>
      {error && <p role="alert" className="pb-2 text-sm text-expense">{error}</p>}
    </div>
  );
}
