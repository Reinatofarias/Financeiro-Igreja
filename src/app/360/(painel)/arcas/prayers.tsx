"use client";

import { useActionState, useState } from "react";
import { addPrayer, updatePrayer } from "./actions";
import type { Prayer } from "./data";
import { useMayDelete } from "@/components/church";
import { FormMessage, SubmitButton } from "@/components/form";
import { buttonStyles, Card, Field, Select, Textarea } from "@/components/ui";
import { formatDateBR, todayIn } from "@/lib/dates";

export function Prayers({ ark, people, prayers, timezone }: { ark: string; people: { id: string; name: string }[]; prayers: Prayer[]; timezone: string }) {
  const [adding, setAdding] = useState(false);
  const open = prayers.filter((p) => !p.answered_at);
  const answered = prayers.filter((p) => p.answered_at);
  return (
    <Card
      title={open.length ? `Pedidos de oração: ${open.length} em aberto` : "Pedidos de oração"}
      actions={!adding && <button type="button" className={buttonStyles.secondary} onClick={() => setAdding(true)}>Novo pedido</button>}
    >
      <div className="space-y-4">
        {adding && <PrayerForm ark={ark} people={people} close={() => setAdding(false)} />}
        {open.length > 0 ? (
          <ul className="-my-1 divide-y divide-line">{open.map((p) => <PrayerItem key={p.id} prayer={p} timezone={timezone} />)}</ul>
        ) : (
          !adding && <p className="text-sm text-muted">Nenhum pedido em aberto. Anote aqui o que as pessoas pedirem no encontro.</p>
        )}
        {answered.length > 0 && (
          <details className="border-t border-line pt-3">
            <summary className="cursor-pointer text-sm font-medium text-muted">Respondidos ({answered.length})</summary>
            <ul className="mt-2 divide-y divide-line">{answered.map((p) => <PrayerItem key={p.id} prayer={p} timezone={timezone} />)}</ul>
          </details>
        )}
      </div>
    </Card>
  );
}

function PrayerForm({ ark, people, close }: { ark: string; people: { id: string; name: string }[]; close: () => void }) {
  const [state, action] = useActionState(addPrayer, null);
  return (
    // Depois de salvar, o React limpa os campos e a pessoa pode anotar o próximo pedido.
    <form action={action} className="space-y-4 rounded-lg border border-line p-4">
      <input type="hidden" name="ark" value={ark} />
      <Field label="De quem é o pedido" htmlFor="pr-person">
        <Select id="pr-person" name="person" defaultValue="">
          <option value="">Da arca inteira</option>
          {people.map((p) => <option key={p.id} value={p.id}>{p.name}</option>)}
        </Select>
      </Field>
      <Field label="Pedido" htmlFor="pr-text" hint="Só quem cuida desta arca e os pastores leem.">
        <Textarea id="pr-text" name="request" rows={3} required minLength={3} maxLength={600} />
      </Field>
      <div className="flex flex-wrap items-center gap-2">
        <SubmitButton>Guardar pedido</SubmitButton>
        <button type="button" className={buttonStyles.ghost} onClick={close}>Fechar</button>
      </div>
      <FormMessage state={state} />
    </form>
  );
}

function PrayerItem({ prayer: p, timezone }: { prayer: Prayer; timezone: string }) {
  const [state, action, pending] = useActionState(updatePrayer, null);
  const mayDelete = useMayDelete();
  const day = (ts: string) => formatDateBR(todayIn(timezone, new Date(ts))).slice(0, 5);
  const prayedToday = p.last_prayed_at !== null && todayIn(timezone, new Date(p.last_prayed_at)) === todayIn(timezone);
  const step = (value: string, label: string, style: keyof typeof buttonStyles = "ghost") => (
    <button name="step" value={value} disabled={pending} className={buttonStyles[style]}>{label}</button>
  );
  return (
    <li className="py-3">
      <p className="font-medium">{p.person?.full_name ?? "Arca inteira"}</p>
      <p className="mt-0.5 whitespace-pre-line text-sm wrap-anywhere">{p.request}</p>
      <p className="mt-1 text-xs text-muted">
        Pedido em {day(p.created_at)}
        {p.answered_at ? `, respondido em ${day(p.answered_at)}` : p.last_prayed_at ? `, última oração ${prayedToday ? "hoje" : `em ${day(p.last_prayed_at)}`}` : ""}
      </p>
      <form action={action} className="mt-2 flex flex-wrap items-center gap-2">
        <input type="hidden" name="id" value={p.id} />
        {p.answered_at ? step("reabrir", "Reabrir") : (
          <>
            {!prayedToday && step("orei", "Orei por isso", "secondary")}
            {step("respondido", "Foi respondido")}
          </>
        )}
        {mayDelete && <button name="step" value="apagar" disabled={pending} className={buttonStyles.ghost} onClick={(e) => { if (!window.confirm("Apagar este pedido? Não dá para desfazer.")) e.preventDefault(); }}>Apagar</button>}
      </form>
      <FormMessage state={state} />
    </li>
  );
}
