"use client";

import { useActionState, useRef, useState, useTransition } from "react";
import { deleteMeeting, saveMeeting } from "./actions";
import type { AttendancePerson } from "./data";
import { useMayDelete } from "@/components/church";
import { FormMessage, SubmitButton } from "@/components/form";
import { Badge, buttonStyles, Card, Field, Input, Textarea } from "@/components/ui";

type Meeting = { id: string; topic: string | null; notes: string | null; extra_visitors: number };

export function MeetingForm({ ark, people, meeting, date, today }: { ark: { id: string; slug: string }; people: AttendancePerson[]; meeting?: Meeting; date: string; today: string }) {
  const [state, action] = useActionState(saveMeeting, null);
  const [, start] = useTransition();
  const [present, setPresent] = useState(() => new Set(people.filter((p) => p.present).map((p) => p.id)));
  const [rows, setRows] = useState<number[]>([]);
  const next = useRef(0);
  const all = people.length > 0 && present.size === people.length;
  const toggle = (id: string) =>
    setPresent((old) => {
      const now = new Set(old);
      if (!now.delete(id)) now.add(id);
      return now;
    });
  return (
    <form
      action={action}
      className="space-y-5"
      onSubmit={(e) => {
        e.preventDefault();
        const data = new FormData(e.currentTarget);
        start(() => action(data));
      }}
    >
      <input type="hidden" name="ark" value={ark.id} />
      <input type="hidden" name="slug" value={ark.slug} />
      {meeting && <input type="hidden" name="id" value={meeting.id} />}
      <Card>
        <div className="grid gap-4 sm:grid-cols-2">
          <Field label="Data" htmlFor="m-date"><Input id="m-date" name="date" type="date" required defaultValue={date} max={today} /></Field>
          <Field label="Tema ou leitura (opcional)" htmlFor="m-topic"><Input id="m-topic" name="topic" defaultValue={meeting?.topic ?? ""} maxLength={120} autoComplete="off" /></Field>
        </div>
      </Card>
      <Card
        title={<span aria-live="polite">Quem veio: {present.size} de {people.length}</span>}
        actions={people.length > 1 && (
          <button type="button" className={buttonStyles.ghost} onClick={() => setPresent(new Set(all ? [] : people.map((p) => p.id)))}>
            {all ? "Desmarcar todos" : "Marcar todos"}
          </button>
        )}
      >
        {people.length ? (
          <ul className="grid gap-2 sm:grid-cols-2">
            {people.map((p) => (
              <li key={p.id}>
                <label className="flex min-h-12 cursor-pointer items-center gap-3 rounded-lg border border-line px-3 transition hover:border-brand/40 has-checked:border-brand has-checked:bg-brand-soft">
                  <input type="checkbox" name="present" value={p.id} checked={present.has(p.id)} onChange={() => toggle(p.id)} className="h-5 w-5 shrink-0 accent-brand" />
                  <span className="min-w-0 flex-1 truncate">{p.name}</span>
                  {p.visitor && <Badge>Visitante</Badge>}
                </label>
              </li>
            ))}
          </ul>
        ) : (
          <p className="text-sm text-muted">A arca ainda não tem pessoas. Cadastre-as na página da arca para marcar a presença.</p>
        )}
      </Card>
      <Card title="Visitantes novos">
        <div className="space-y-4">
          {rows.map((n, i) => (
            <div key={n} className="grid items-end gap-3 border-b border-line pb-4 sm:grid-cols-[minmax(0,1fr)_12rem_auto]">
              <Field label={`Nome do visitante ${i + 1}`} htmlFor={`v-name-${n}`}><Input id={`v-name-${n}`} name="visitor_name" required minLength={2} maxLength={120} autoComplete="off" autoFocus /></Field>
              <Field label="WhatsApp (opcional)" htmlFor={`v-phone-${n}`}><Input id={`v-phone-${n}`} name="visitor_phone" type="tel" inputMode="tel" maxLength={20} autoComplete="off" /></Field>
              <button type="button" className={buttonStyles.ghost} aria-label={`Tirar visitante ${i + 1}`} onClick={() => setRows(rows.filter((r) => r !== n))}>Tirar</button>
            </div>
          ))}
          {rows.length > 0 && (
            <label className="flex items-start gap-2 text-sm">
              <input type="checkbox" name="consent" required className="mt-0.5 h-4 w-4" />
              Os visitantes autorizaram guardar o nome e o WhatsApp para o contato da igreja.
            </label>
          )}
          {rows.length < 20 && (
            <button type="button" className={buttonStyles.secondary} onClick={() => setRows([...rows, next.current++])}>
              {rows.length ? "Adicionar outro" : "Adicionar visitante"}
            </button>
          )}
          <div className="sm:max-w-60">
            <Field label="Visitantes sem cadastro" htmlFor="m-extra" hint="Só a quantidade de quem não deixou o nome.">
              <Input id="m-extra" name="extra" type="number" inputMode="numeric" min={0} max={200} defaultValue={meeting?.extra_visitors ?? 0} />
            </Field>
          </div>
        </div>
      </Card>
      <Card>
        <Field label="Anotações (opcional)" htmlFor="m-notes" hint="O que precisa de cuidado. Os pedidos de oração têm lugar próprio na página da arca. Só quem cuida da arca e os administradores leem.">
          <Textarea id="m-notes" name="notes" rows={3} defaultValue={meeting?.notes ?? ""} maxLength={1000} />
        </Field>
      </Card>
      <FormMessage state={state} />
      <SubmitButton>Salvar encontro</SubmitButton>
    </form>
  );
}

export function DeleteMeetingForm({ id, slug }: { id: string; slug: string }) {
  const [state, action] = useActionState(deleteMeeting, null);
  const mayDelete = useMayDelete();
  if (!mayDelete) return null;
  return (
    <form action={action} className="space-y-2">
      <input type="hidden" name="id" value={id} />
      <input type="hidden" name="slug" value={slug} />
      <SubmitButton variant="ghost" confirm="Apagar este encontro e a presença dele? Não dá para desfazer.">Apagar encontro</SubmitButton>
      <FormMessage state={state} />
    </form>
  );
}
