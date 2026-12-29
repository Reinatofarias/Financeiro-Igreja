"use client";

import { useActionState, useState } from "react";
import { answer, setUnavailable, suggest } from "./actions";
import { FormMessage, SubmitButton } from "@/components/form";
import { buttonStyles, Field, Input, Select } from "@/components/ui";
import { longDate } from "@/lib/dates";
import type { RosterStatus } from "@/lib/roster";

export function AnswerForm({ token, status }: { token: string; status: RosterStatus }) {
  const [state, action, pending] = useActionState(answer, null);
  const [mode, setMode] = useState<"ver" | "sim" | "nao">("ver");
  const shown = status === "pendente" ? "pendente" : status;
  if (shown !== "pendente" && mode === "ver") {
    return (
      <div role="status" className={`rounded-xl border p-4 ${shown === "confirmado" ? "border-green-200 bg-green-50 text-income" : "border-line bg-bg"}`}>
        <p className="font-semibold">{shown === "confirmado" ? "Presença confirmada. Obrigado!" : "Resposta enviada: você não pode neste dia."}</p>
        <button type="button" onClick={() => setMode(shown === "confirmado" ? "nao" : "sim")} className="mt-1 min-h-10 text-sm font-medium text-brand underline">Mudar minha resposta</button>
      </div>
    );
  }
  return (
    <form action={(f) => { setMode("ver"); action(f); }} className="space-y-3">
      <input type="hidden" name="token" value={token} />
      {mode === "nao" ? (
        <>
          <Field label="Quer dizer o motivo? (opcional)" htmlFor="note"><Input id="note" name="note" maxLength={200} autoFocus /></Field>
          <div className="grid grid-cols-2 gap-3">
            <button type="button" className={buttonStyles.secondary} onClick={() => setMode("ver")}>Voltar</button>
            <button name="can" value="nao" className={buttonStyles.primary} disabled={pending}>Enviar resposta</button>
          </div>
        </>
      ) : (
        <div className="grid grid-cols-2 gap-3">
          <button name="can" value="sim" className={`${buttonStyles.primary} min-h-12 text-base`} disabled={pending}>Confirmo</button>
          <button type="button" className={`${buttonStyles.secondary} min-h-12 text-base`} disabled={pending} onClick={() => setMode("nao")}>Não posso</button>
        </div>
      )}
      <FormMessage state={state} />
    </form>
  );
}

export function UnavailableForm({ token, dates, today }: { token: string; dates: string[]; today: string }) {
  const [state, action] = useActionState(setUnavailable, null);
  return (
    <div className="space-y-3">
      {dates.length > 0 && (
        <ul className="space-y-1">
          {dates.map((d) => (
            <li key={d} className="flex items-center justify-between gap-3 text-sm">
              <span className="first-letter:uppercase">{longDate(d)}</span>
              <form action={action}>
                <input type="hidden" name="token" value={token} />
                <input type="hidden" name="date" value={d} />
                <input type="hidden" name="on" value="nao" />
                <button className="min-h-10 px-2 text-sm font-medium text-brand" aria-label={`Posso servir em ${longDate(d)}`}>Desfazer</button>
              </form>
            </li>
          ))}
        </ul>
      )}
      <form action={action} className="flex items-end gap-2">
        <input type="hidden" name="token" value={token} />
        <input type="hidden" name="on" value="sim" />
        <div className="min-w-0 flex-1"><Field label="Não posso no dia" htmlFor="date"><Input id="date" name="date" type="date" min={today} required /></Field></div>
        <SubmitButton variant="secondary">Avisar</SubmitButton>
      </form>
      <FormMessage state={state} />
    </div>
  );
}

export type Swap = { suggested: string | null; people: { id: string; name: string }[] };

export function SwapForm({ token, swap }: { token: string; swap: Swap }) {
  const [state, action] = useActionState(suggest, null);
  const [again, setAgain] = useState(false);
  if (swap.suggested && !again) {
    return (
      <div role="status" className="rounded-xl border border-line bg-bg p-4 text-sm">
        <p>Você indicou <strong>{swap.suggested}</strong>. O líder vai confirmar a troca.</p>
        <button type="button" onClick={() => setAgain(true)} className="mt-1 min-h-10 font-medium text-brand underline">Indicar outra pessoa</button>
      </div>
    );
  }
  if (!swap.people.length) return null;
  return (
    <form action={(f) => { setAgain(false); action(f); }} className="space-y-3 rounded-xl border border-line p-4">
      <input type="hidden" name="token" value={token} />
      <Field label="Quem pode ir no seu lugar? (opcional)" htmlFor="person" hint="Combine com a pessoa antes. O líder aprova a troca.">
        <Select id="person" name="person" required defaultValue="">
          <option value="" disabled>Escolha alguém do setor</option>
          {swap.people.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
        </Select>
      </Field>
      <SubmitButton variant="secondary">Indicar</SubmitButton>
      <FormMessage state={state} />
    </form>
  );
}
