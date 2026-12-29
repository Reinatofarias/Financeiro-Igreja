"use client";

import { useMayDelete, useVoice } from "@/components/church";
import { startTransition, useActionState, useState } from "react";
import { checkIn, deleteEvent, removeRegistration, resendTickets, saveEvent, setEventStatus } from "./actions";
import type { ChurchEvent, Registration } from "./data";
import { FormMessage, SubmitButton } from "@/components/form";
import { Badge, buttonStyles, cx, Field, Input, Select, Textarea } from "@/components/ui";
import { attendeeText, formatDocument, localParts, peopleLabel, toCsv } from "@/lib/events";
import { formatPhone, whatsappUrl } from "@/lib/phone";

export function EventForm({ event, sectors, date, timeZone, location }: { location?: string; event?: ChurchEvent; sectors: { id: string; name: string }[]; date: string; timeZone: string }) {
  const [state, action, pending] = useActionState(saveEvent, null);
  const [registration, setRegistration] = useState(event?.registration ?? true);
  const start = event && localParts(event.starts_at, timeZone);
  const end = event?.ends_at ? localParts(event.ends_at, timeZone) : undefined;
  return (
    <form className="space-y-4" onSubmit={(e) => { e.preventDefault(); const data = new FormData(e.currentTarget); startTransition(() => action(data)); }}>
      {event && <input type="hidden" name="id" value={event.id} />}
      <Field label="Nome do evento" htmlFor="e-title"><Input id="e-title" name="title" required minLength={2} maxLength={100} defaultValue={event?.title} placeholder="Conferência de Mulheres" /></Field>
      <div className="grid gap-4 sm:grid-cols-2">
        <Field label="Dia" htmlFor="e-date"><Input id="e-date" name="date" type="date" required defaultValue={start?.date ?? date} /></Field>
        <Field label="Começa às" htmlFor="e-time"><Input id="e-time" name="time" type="time" required defaultValue={start?.time ?? "19:00"} /></Field>
        <Field label="Termina às (opcional)" htmlFor="e-end-time"><Input id="e-end-time" name="endTime" type="time" defaultValue={end?.time} /></Field>
        <Field label="Último dia (opcional)" htmlFor="e-end-date" hint="Só para eventos de mais de um dia."><Input id="e-end-date" name="endDate" type="date" defaultValue={end && end.date !== start?.date ? end.date : undefined} /></Field>
      </div>
      <Field label="Local" htmlFor="e-location"><Input id="e-location" name="location" maxLength={160} defaultValue={event ? event.location ?? "" : location} /></Field>
      <Field label="Descrição (opcional)" htmlFor="e-description" hint="Aparece no site e na página de inscrição."><Textarea id="e-description" name="description" rows={4} maxLength={3000} defaultValue={event?.description ?? ""} /></Field>
      <Field label="Setor que recebe na porta (opcional)" htmlFor="e-sector" hint="O líder e os auxiliares do setor veem os inscritos e registram a chegada.">
        <Select id="e-sector" name="sector" defaultValue={event?.sector_id ?? ""}>
          <option value="">Só administradores e pastores</option>
          {sectors.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
        </Select>
      </Field>
      <label className="flex min-h-10 items-center gap-3 text-sm"><input type="checkbox" name="registration" checked={registration} onChange={(e) => setRegistration(e.target.checked)} className="h-5 w-5 accent-[var(--brand)]" />Precisa de inscrição</label>
      {registration && <Field label="Vagas (opcional)" htmlFor="e-capacity" hint="Em branco, não há limite."><Input id="e-capacity" name="capacity" type="number" inputMode="numeric" min={1} max={20000} defaultValue={event?.capacity ?? undefined} className="sm:max-w-40" /></Field>}
      <FormMessage state={state} />
      <button className={buttonStyles.primary} disabled={pending}>{pending ? "Salvando…" : event ? "Salvar" : "Criar evento"}</button>
    </form>
  );
}

/** Publicar, tirar do site, cancelar ou apagar, conforme a situação. */
export function StatusForms({ id, status, people }: { id: string; status: ChurchEvent["status"]; people: number }) {
  const [state, action] = useActionState(setEventStatus, null);
  const [removed, remove] = useActionState(deleteEvent, null);
  const mayDelete = useMayDelete();
  const hasPeople = people > 0;
  const button = (to: ChurchEvent["status"], label: string, variant: keyof typeof buttonStyles, confirm?: string) => (
    <form action={action}><input type="hidden" name="id" value={id} /><input type="hidden" name="status" value={to} /><SubmitButton variant={variant} confirm={confirm}>{label}</SubmitButton></form>
  );
  return (
    <div className="space-y-2">
      <div className="flex flex-wrap gap-2">
        {status === "rascunho" && button("publicado", "Publicar no site", "primary")}
        {status === "cancelado" && button("publicado", "Reabrir evento", "secondary")}
        {status === "publicado" && !hasPeople && button("rascunho", "Tirar do site", "secondary")}
        {status === "publicado" && hasPeople && button("cancelado", "Cancelar evento", "secondary", "Cancelar o evento? Ele sai do site e o ingresso de quem se inscreveu passa a avisar do cancelamento.")}
        {mayDelete && <form action={remove}><input type="hidden" name="id" value={id} /><SubmitButton variant="danger" confirm={hasPeople ? `Apagar o evento e ${people === 1 ? "a inscrição de 1 pessoa" : `as inscrições de ${people} pessoas`}? Os ingressos deixam de valer e não dá para desfazer. Para avisar quem se inscreveu, cancele o evento em vez de apagar.` : "Apagar este evento? Não dá para desfazer."}>Apagar</SubmitButton></form>}
      </div>
      <FormMessage state={state?.ok === false ? state : removed} />
    </div>
  );
}

export function CheckIn({ id, name, arrived, big }: { id: string; name: string; arrived: boolean; big?: boolean }) {
  const [state, action] = useActionState(checkIn, null);
  return (
    <form action={action} className={cx(big && "[&_button]:min-h-12 [&_button]:w-full")}>
      <input type="hidden" name="id" value={id} />
      <input type="hidden" name="arrived" value={arrived ? "nao" : "sim"} />
      {big && arrived && <p className="mb-3"><Badge tone="good">Chegada registrada</Badge></p>}
      <SubmitButton variant={arrived ? "secondary" : "primary"}>{arrived ? "Desfazer" : "Chegou"}<span className="sr-only">: {name}</span></SubmitButton>
      <FormMessage state={state} />
    </form>
  );
}

function RemoveRegistration({ id, name }: { id: string; name: string }) {
  const [state, action] = useActionState(removeRegistration, null);
  const mayDelete = useMayDelete();
  if (!mayDelete) return null;
  return (
    <form action={action}>
      <input type="hidden" name="id" value={id} />
      <SubmitButton variant="ghost" confirm={`Tirar a inscrição de ${name}? Os dados deste evento são apagados.`}>Tirar<span className="sr-only"> {name}</span></SubmitButton>
      <FormMessage state={state} />
    </form>
  );
}

function ResendTickets({ group, name, sent }: { group: string; name: string; sent: boolean }) {
  const [state, action] = useActionState(resendTickets, null);
  return (
    <form action={action}>
      <input type="hidden" name="group" value={group} />
      <SubmitButton variant="ghost">{sent ? "Reenviar e-mail" : "Enviar por e-mail"}<span className="sr-only"> de {name}</span></SubmitButton>
      <FormMessage state={state} />
    </form>
  );
}

/** Baixa a lista completa, com documento. Só aparece para quem organiza. */
export function DownloadList({ registrations, file, timeZone }: { registrations: Registration[]; file: string; timeZone: string }) {
  const save = () => {
    const hour = new Intl.DateTimeFormat("pt-BR", { dateStyle: "short", timeStyle: "short", timeZone });
    const rows = registrations.map((r) => [r.full_name, formatPhone(r.phone), r.city ?? "", r.document_type?.toUpperCase() ?? "", r.document && r.document_type ? formatDocument(r.document_type, r.document) : "", r.email ?? "", String(r.people), r.first_visit ? "Sim" : "Não", r.checked_in_at ? hour.format(new Date(r.checked_in_at)) : ""]);
    const url = URL.createObjectURL(new Blob([toCsv([["Nome", "Telefone", "Cidade", "Documento", "Número", "E-mail", "Pessoas", "Primeira vez", "Chegada"], ...rows])], { type: "text/csv;charset=utf-8" }));
    const a = Object.assign(document.createElement("a"), { href: url, download: `inscritos-${file}.csv` });
    a.click();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  };
  return <button type="button" onClick={save} className={buttonStyles.secondary}>Baixar lista</button>;
}

const plain = (s: string) => s.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();

/** Lista da porta: procura pelo nome ou telefone e marca quem chegou. */
export function DoorList({ registrations, title, from, status, manages }: { registrations: Registration[]; title: string; from: string; status: ChurchEvent["status"]; manages: boolean }) {
  const voice = useVoice();
  const [search, setSearch] = useState("");
  const [waiting, setWaiting] = useState(false);
  const words = plain(search).split(/\s+/).filter(Boolean);
  const shown = registrations.filter((r) => (!waiting || !r.checked_in_at) && words.every((w) => plain(r.full_name).includes(w) || r.phone.includes(w) || !!r.document?.toLowerCase().includes(w)));
  return (
    <div className="space-y-4">
      <div className="flex flex-wrap items-center gap-x-5 gap-y-3">
        <div className="min-w-0 flex-1 basis-60"><Input type="search" aria-label="Procurar inscrito" placeholder="Procurar por nome, telefone ou documento" value={search} onChange={(e) => setSearch(e.target.value)} /></div>
        <label className="flex min-h-10 items-center gap-2 text-sm"><input type="checkbox" checked={waiting} onChange={(e) => setWaiting(e.target.checked)} className="h-5 w-5 accent-[var(--brand)]" />Só quem falta chegar</label>
      </div>
      {shown.length ? (
        <ul className="divide-y divide-line">
          {shown.map((r) => (
            <li key={r.id} className="flex flex-wrap items-center gap-x-3 gap-y-2 py-3">
              <div className="min-w-0 flex-1 basis-48">
                <p className="font-medium">{r.full_name}</p>
                <p className="mt-0.5 flex flex-wrap items-center gap-2 text-xs text-muted">{r.people > 1 && <span>{peopleLabel(r.people)}</span>}{r.city && <span>{r.city}</span>}{r.document && r.document_type && <span>{r.document_type.toUpperCase()} {formatDocument(r.document_type, r.document)}</span>}{r.first_visit && <Badge tone="info">Primeira vez</Badge>}{r.checked_in_at && <Badge tone="good">Chegou</Badge>}</p>
              </div>
              <div className="flex flex-wrap items-center gap-2">
                {manages && <RemoveRegistration id={r.id} name={r.full_name} />}
                {manages && r.email && status === "publicado" && !r.checked_in_at && <ResendTickets group={r.group_id} name={r.full_name} sent={!!r.emailed_at} />}
                <a href={whatsappUrl(r.phone, attendeeText(voice, r.full_name, from, title, status === "cancelado"))} target="_blank" rel="noreferrer" className={buttonStyles.secondary} aria-label={`WhatsApp de ${r.full_name}`}>WhatsApp</a>
                {status === "publicado" && <CheckIn id={r.id} name={r.full_name} arrived={!!r.checked_in_at} />}
              </div>
            </li>
          ))}
        </ul>
      ) : (
        <p className="py-4 text-sm text-muted">{waiting && !words.length ? "Todos já chegaram." : "Ninguém encontrado."}</p>
      )}
    </div>
  );
}
