"use client";

import { startTransition, useActionState, useRef, useState } from "react";
import { saveMessage } from "../actions";
import { useVoice } from "@/components/church";
import { FormMessage } from "@/components/form";
import { buttonStyles, Textarea } from "@/components/ui";
import { EXAMPLES, fill, messageInfo, messageProblem, type MessageKey } from "@/lib/messages";

export function MessageForm({ id, saved }: { id: MessageKey; saved: string | null }) {
  const [state, action, pending] = useActionState(saveMessage, null);
  const { name } = useVoice();
  const { label, vars, text: standard } = messageInfo(id);
  const [text, setText] = useState(saved ?? standard);
  const box = useRef<HTMLTextAreaElement>(null);
  const problem = text.trim() ? messageProblem(id, text) : null;
  const insert = (v: string) => {
    const [a, b] = [box.current?.selectionStart ?? text.length, box.current?.selectionEnd ?? text.length];
    setText(`${text.slice(0, a)}{${v}}${text.slice(b)}`);
    box.current?.focus();
  };
  return (
    <details className="group">
      <summary className="flex min-h-14 cursor-pointer list-none items-center gap-3 py-2 [&::-webkit-details-marker]:hidden">
        <span className="min-w-0 flex-1">
          <span className="block font-medium">{label}</span>
          <span className="block text-xs text-muted">{saved ? "Texto da igreja" : "Texto padrão"}</span>
        </span>
        <span className="text-sm font-medium text-brand group-open:hidden">Alterar</span>
        <span className="hidden text-sm font-medium text-brand group-open:inline">Fechar</span>
      </summary>
      <form onSubmit={(e) => { e.preventDefault(); const data = new FormData(e.currentTarget); startTransition(() => action(data)); }} className="space-y-3 pb-5 pt-1">
        <input type="hidden" name="key" value={id} />
        <Textarea ref={box} name="text" aria-label={`Texto: ${label}`} rows={5} maxLength={1000} value={text} onChange={(e) => setText(e.target.value)} />
        <div>
          <p className="text-xs text-muted">O sistema troca estas palavras. Toque para colocar no texto:</p>
          <div className="mt-1 flex flex-wrap gap-2">{vars.map((v) => <button key={v} type="button" onClick={() => insert(v)} className="min-h-10 rounded-lg border border-line px-3 text-sm hover:border-brand/40">{`{${v}}`}</button>)}</div>
        </div>
        <div className="rounded-lg bg-bg p-3">
          <p className="text-xs text-muted">Como chega, com nomes de exemplo</p>
          <p className="mt-1 whitespace-pre-line text-sm wrap-anywhere">{fill(text.trim() || standard, { ...EXAMPLES, igreja: name })}</p>
        </div>
        {problem ? <p role="alert" className="text-sm text-expense">{problem}</p> : <FormMessage state={state} />}
        <div className="flex flex-wrap gap-2">
          <button className={buttonStyles.primary} disabled={pending || !!problem}>{pending ? "Salvando…" : "Salvar"}</button>
          {text !== standard && <button type="button" className={buttonStyles.ghost} onClick={() => setText(standard)}>Voltar ao texto padrão</button>}
        </div>
      </form>
    </details>
  );
}
