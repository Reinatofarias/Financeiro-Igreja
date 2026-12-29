"use client";

import { useActionState, useRef, useState, useTransition } from "react";
import { approveSwap, addDutyRole, assignPerson, createRoster, deleteRoster, markSent, removeDutyRole, unassignPerson, updateRoster } from "./actions";
import type { Roster } from "./data";
import { useMayDelete } from "@/components/church";
import { FormMessage, SubmitButton } from "@/components/form";
import { buttonStyles, Field, Input, Select, Textarea } from "@/components/ui";
import { formatSongs } from "@/lib/roster";

type Option = { id: string; name: string };

/** Cultos fixos da igreja: escolher um já preenche o horário. */
const SERVICES = [
  { title: "Culto de Celebração", time: "17:00" },
  { title: "Culto de Oração", time: "18:00" },
];

export function RosterForm({ roster, copy, sectors, sector, date, songs }: { roster?: Roster; copy?: Roster; sectors?: Option[]; sector?: string; date: string; songs: boolean }) {
  const [state, action] = useActionState(roster ? updateRoster : createRoster, null);
  const [, start] = useTransition();
  const base = roster ?? copy;
  const time = useRef<HTMLInputElement>(null);
  return (
    <form
      action={action}
      className="space-y-4"
      onSubmit={(e) => {
        e.preventDefault();
        const data = new FormData(e.currentTarget);
        start(() => action(data));
      }}
    >
      {roster && <input type="hidden" name="id" value={roster.id} />}
      {copy && <input type="hidden" name="copy" value={copy.id} />}
      {sectors?.length === 1 && <input type="hidden" name="sector" value={sectors[0].id} />}
      <div className="grid gap-4 sm:grid-cols-2">
        {sectors && sectors.length > 1 && (
          <Field label="Setor" htmlFor="r-sector">
            <Select id="r-sector" name="sector" required defaultValue={sector ?? ""}>
              <option value="" disabled>Escolha</option>
              {sectors.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
            </Select>
          </Field>
        )}
        <Field label="Culto ou evento" htmlFor="r-title">
          <Input
            id="r-title"
            name="title"
            list="r-services"
            defaultValue={base?.title ?? SERVICES[0].title}
            required
            minLength={2}
            maxLength={80}
            autoComplete="off"
            onChange={(e) => {
              const s = SERVICES.find((x) => x.title === e.target.value);
              if (s && time.current) time.current.value = s.time;
            }}
          />
          <datalist id="r-services">{SERVICES.map((s) => <option key={s.title} value={s.title} />)}</datalist>
        </Field>
        <Field label="Data" htmlFor="r-date" hint={roster ? "Mudar a data ou o horário pede uma nova confirmação a todos." : undefined}>
          <Input id="r-date" name="date" type="date" required defaultValue={date} />
        </Field>
        <Field label="Horário" htmlFor="r-time"><Input ref={time} id="r-time" name="time" type="time" required defaultValue={base?.starts_at.slice(0, 5) ?? SERVICES[0].time} /></Field>
      </div>
      {songs && (
        <Field label="Músicas (opcional)" htmlFor="r-songs" hint="Uma por linha: nome | tom | link">
          <Textarea id="r-songs" name="songs" rows={4} defaultValue={roster ? formatSongs(roster.songs) : ""} placeholder={"Grande é o Senhor | G | https://youtu.be/…"} />
        </Field>
      )}
      <Field label="Recado para a equipe (opcional)" htmlFor="r-notes"><Textarea id="r-notes" name="notes" rows={2} maxLength={1000} defaultValue={roster?.notes ?? ""} placeholder="Ensaio às 15h, roupa clara" /></Field>
      <FormMessage state={state} />
      <SubmitButton>{roster ? "Salvar" : copy ? "Copiar escala" : "Criar escala"}</SubmitButton>
    </form>
  );
}

export function DeleteRosterForm({ id }: { id: string }) {
  const [state, action] = useActionState(deleteRoster, null);
  const mayDelete = useMayDelete();
  if (!mayDelete) return null;
  return (
    <form action={action}>
      <input type="hidden" name="id" value={id} />
      <SubmitButton variant="ghost" confirm="Apagar esta escala? Os links já enviados deixam de funcionar.">Apagar escala</SubmitButton>
      <FormMessage state={state} />
    </form>
  );
}

/** Escolheu a pessoa, já entra na função. */
export function AssignForm({ roster, role, roleName, people }: { roster: string; role: string; roleName: string; people: (Option & { warning?: string })[] }) {
  const [state, action, pending] = useActionState(assignPerson, null);
  const [, start] = useTransition();
  return (
    <div>
      <Select
        aria-label={`Escalar para ${roleName}`}
        value=""
        disabled={pending || !people.length}
        onChange={(e) => {
          const data = new FormData();
          data.set("roster", roster);
          data.set("role", role);
          data.set("person", e.target.value);
          start(() => action(data));
        }}
      >
        <option value="">{pending ? "Salvando…" : people.length ? "Escalar alguém" : "Todos do setor já estão aqui"}</option>
        {people.map((p) => <option key={p.id} value={p.id}>{p.warning ? `${p.name} (${p.warning})` : p.name}</option>)}
      </Select>
      <FormMessage state={state} />
    </div>
  );
}

export function UnassignButton({ id, name }: { id: string; name: string }) {
  const [state, action, pending] = useActionState(unassignPerson, null);
  return (
    <form action={action}>
      <input type="hidden" name="id" value={id} />
      <button className="grid h-10 w-10 place-items-center rounded-lg text-lg text-muted hover:bg-bg hover:text-expense" disabled={pending} aria-label={`Retirar ${name}`}>×</button>
      <FormMessage state={state} />
    </form>
  );
}

export function SwapButton({ id }: { id: string }) {
  const [state, action] = useActionState(approveSwap, null);
  return <form action={action}><input type="hidden" name="id" value={id} /><SubmitButton>Aprovar troca</SubmitButton><FormMessage state={state} /></form>;
}

export function SendLink({ href, ids, sent, name }: { href: string; ids: string[]; sent: boolean; name: string }) {
  const [, start] = useTransition();
  return (
    <a href={href} target="_blank" rel="noreferrer" aria-label={`${sent ? "Reenviar" : "Enviar"} para ${name}`} className={sent ? buttonStyles.secondary : buttonStyles.primary} onClick={() => start(() => markSent(ids))}>
      {sent ? "Reenviar" : "Enviar"}
    </a>
  );
}

export function CopyButton({ text, children }: { text: string; children: string }) {
  const [copied, setCopied] = useState(false);
  return (
    <button type="button" className={buttonStyles.secondary} onClick={() => navigator.clipboard.writeText(text).then(() => setCopied(true), () => setCopied(false))}>
      <span aria-live="polite">{copied ? "Copiado" : children}</span>
    </button>
  );
}

export function DutyRoles({ sector, roles }: { sector: string; roles: Option[] }) {
  const [state, add] = useActionState(addDutyRole, null);
  const [removed, remove, pending] = useActionState(removeDutyRole, null);
  return (
    <div className="space-y-3">
      {roles.length > 0 && (
        <ul className="flex flex-wrap gap-2">
          {roles.map((r) => (
            <li key={r.id} className="flex items-center rounded-full border border-line bg-bg pl-3 text-sm">
              {r.name}
              <form action={remove}>
                <input type="hidden" name="id" value={r.id} />
                <button className="grid h-9 w-9 place-items-center rounded-full text-muted hover:text-expense" disabled={pending} aria-label={`Retirar a função ${r.name}`}>×</button>
              </form>
            </li>
          ))}
        </ul>
      )}
      <FormMessage state={removed} />
      <form action={add} className="flex items-end gap-2">
        <input type="hidden" name="sector" value={sector} />
        <div className="flex-1"><Field label="Nova função" htmlFor="dr-name"><Input id="dr-name" name="name" required minLength={2} maxLength={40} autoComplete="off" /></Field></div>
        <SubmitButton variant="secondary">Adicionar</SubmitButton>
      </form>
      <FormMessage state={state} />
    </div>
  );
}
