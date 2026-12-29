"use client";

import { useMayDelete, useVoice } from "@/components/church";
import Link from "next/link";
import { startTransition, useActionState, useState, useTransition } from "react";
import { renderSVG } from "uqr";
import { callFamily, checkInKid, checkOutKid, deleteKid, saveKid, type Entry } from "./actions";
import type { Checkin, Kid } from "./data";
import { FormMessage, SubmitButton } from "@/components/form";
import { Badge, buttonStyles, Card, Field, Input, Textarea } from "@/components/ui";
import { ageLabel, callMessage, codeMessage, familyLinkMessage } from "@/lib/kids";
import { formatPhone, whatsappUrl } from "@/lib/phone";

const box = "mt-0.5 h-5 w-5 shrink-0 accent-[var(--brand)]";

export function KidForm({ kid, today }: { kid?: Kid; today: string }) {
  const [state, action, pending] = useActionState(saveKid, null);
  return (
    <form className="space-y-4" onSubmit={(e) => { e.preventDefault(); const data = new FormData(e.currentTarget); startTransition(() => action(data)); }}>
      {kid && <input type="hidden" name="id" value={kid.id} />}
      <div className="grid gap-4 sm:grid-cols-2">
        <Field label="Nome da criança" htmlFor="k-name"><Input id="k-name" name="name" required minLength={2} maxLength={120} autoComplete="off" defaultValue={kid?.full_name} /></Field>
        <Field label="Data de nascimento" htmlFor="k-birth"><Input id="k-birth" name="birth" type="date" required max={today} defaultValue={kid?.birth_date} /></Field>
        <Field label="Nome do responsável" htmlFor="k-guardian"><Input id="k-guardian" name="guardian" required minLength={2} maxLength={120} autoComplete="off" defaultValue={kid?.guardian_name} /></Field>
        <Field label="WhatsApp do responsável" htmlFor="k-phone" hint="Com DDD. O código de retirada vai para ele."><Input id="k-phone" name="phone" type="tel" inputMode="tel" required maxLength={20} autoComplete="off" defaultValue={formatPhone(kid?.guardian_phone)} /></Field>
      </div>
      <Field label="Alergias, remédios e cuidados (opcional)" htmlFor="k-care" hint="Só a equipe do Kids e os pastores leem."><Textarea id="k-care" name="care" rows={2} maxLength={400} defaultValue={kid?.care ?? ""} /></Field>
      <Field label="Quem mais pode buscar (opcional)" htmlFor="k-pickup"><Input id="k-pickup" name="pickup" maxLength={200} autoComplete="off" defaultValue={kid?.pickup ?? ""} placeholder="Avó Rosa, tio João" /></Field>
      <label className="flex min-h-10 items-start gap-3 text-sm"><input type="checkbox" name="photo" defaultChecked={kid?.photo_ok} className={box} /><span>O responsável autorizou fotos da criança.</span></label>
      {!kid && <label className="flex min-h-10 items-start gap-3 text-sm"><input type="checkbox" name="consent" required className={box} /><span>O responsável autorizou guardar estes dados, inclusive os de saúde, para o cuidado da criança no Kids.</span></label>}
      <FormMessage state={state} />
      <button className={buttonStyles.primary} disabled={pending}>{pending ? "Salvando…" : kid ? "Salvar" : "Cadastrar"}</button>
    </form>
  );
}

export function DeleteKid({ id, name }: { id: string; name: string }) {
  const [state, action] = useActionState(deleteKid, null);
  const mayDelete = useMayDelete();
  if (!mayDelete) return null;
  return (
    <form action={action} className="space-y-2">
      <input type="hidden" name="id" value={id} />
      <SubmitButton variant="danger" confirm={`Apagar o cadastro de ${name}? As entradas e saídas também são apagadas, e não dá para desfazer.`}>Apagar cadastro</SubmitButton>
      <FormMessage state={state} />
    </form>
  );
}

function Care({ kid }: { kid: Kid }) {
  if (!kid.care && kid.photo_ok) return null;
  return (
    <div className="mt-1.5 flex flex-wrap gap-1.5">
      {kid.care && <p className="rounded-lg bg-expense/10 px-2.5 py-1 text-sm font-medium text-expense"><span className="sr-only">Cuidados: </span>{kid.care}</p>}
      {!kid.photo_ok && <Badge>Sem fotos</Badge>}
    </div>
  );
}

function CheckOut({ id, kid }: { id: string; kid: Kid }) {
  const [state, action, pending] = useActionState(checkOutKid, null);
  const [without, setWithout] = useState(false);
  return (
    <form className="w-full space-y-3 rounded-lg bg-bg p-3" onSubmit={(e) => { e.preventDefault(); const data = new FormData(e.currentTarget); startTransition(() => action(data)); }}>
      <input type="hidden" name="id" value={id} />
      {without ? (
        <Field label="Quem está levando?" htmlFor={`o-${id}`} hint={`Confira um documento${kid.pickup ? `. Podem buscar: ${kid.guardian_name}, ${kid.pickup}` : ` e se é ${kid.guardian_name}`}.`}>
          <Input id={`o-${id}`} name="note" required minLength={5} maxLength={160} autoComplete="off" autoFocus placeholder="Nome e documento conferido" />
        </Field>
      ) : (
        <Field label="Código de retirada" htmlFor={`c-${id}`}><Input id={`c-${id}`} name="code" required inputMode="numeric" pattern="\d{4}" maxLength={4} autoComplete="off" autoFocus className="max-w-32 text-center text-lg tracking-[0.3em]" /></Field>
      )}
      <FormMessage state={state} />
      <div className="flex flex-wrap gap-2">
        <button className={buttonStyles.primary} disabled={pending}>{pending ? "Conferindo…" : "Liberar"}</button>
        <button type="button" className={buttonStyles.ghost} onClick={() => setWithout(!without)}>{without ? "Tenho o código" : "Está sem o código"}</button>
      </div>
    </form>
  );
}

/** Chama no telão e no celular. O WhatsApp continua à mão para quem não ativou os avisos. */
function Call({ id, kid, number }: { id: string; kid: Kid; number: number | null }) {
  const voice = useVoice();
  const [busy, start] = useTransition();
  const [result, setResult] = useState<{ ok: boolean; text: string } | null>(null);
  const call = () => start(async () => {
    const r = await callFamily(id);
    setResult("error" in r ? { ok: false, text: r.error } : { ok: true, text: `${number ? `Número ${number} no telão` : "Chamado"}${r.sent ? " e aviso no celular do responsável." : ". O responsável não ativou os avisos: chame também pelo WhatsApp."}` });
  });
  return (
    <>
      <button type="button" className={buttonStyles.secondary} disabled={busy} onClick={call}>{busy ? "Chamando…" : "Chamar"}<span className="sr-only"> o responsável de {kid.full_name}</span></button>
      <a href={whatsappUrl(kid.guardian_phone, callMessage(voice, kid.guardian_name, kid.full_name))} target="_blank" rel="noreferrer" className={buttonStyles.secondary} aria-label={`WhatsApp do responsável de ${kid.full_name}`}>WhatsApp</a>
      {result && <p role={result.ok ? "status" : "alert"} className={`w-full text-sm ${result.ok ? "text-income" : "text-expense"}`}>{result.text}</p>}
    </>
  );
}

/** O link da família: por WhatsApp ou pela câmera do celular do responsável. */
export function FamilyLink({ kid, link, notified }: { kid: Kid; link: string; notified: boolean }) {
  const voice = useVoice();
  return (
    <div className="space-y-3">
      <p className="text-sm text-muted">{notified ? "A família já recebe os avisos no celular." : "Por aqui os pais acompanham a entrada e a saída e ativam os avisos no celular."}</p>
      <div className="w-40 rounded-lg bg-white p-2" role="img" aria-label="QR code do link da família" dangerouslySetInnerHTML={{ __html: renderSVG(link, { border: 1 }) }} />
      <a href={whatsappUrl(kid.guardian_phone, familyLinkMessage(voice, kid.guardian_name, link))} target="_blank" rel="noreferrer" className={buttonStyles.secondary}>Mandar pelo WhatsApp</a>
    </div>
  );
}

const plain = (s: string) => s.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();
const LIMIT = 25;

/** A mesa do Kids: quem está na sala, com a saída, e a busca para registrar a entrada. */
export function KidsDesk({ kids, checkins, today, initial, timeZone }: { kids: Kid[]; checkins: Checkin[]; today: string; initial: string; timeZone: string }) {
  const voice = useVoice();
  const [search, setSearch] = useState(initial);
  const [entered, setEntered] = useState<(Entry & { kid: Kid }) | null>(null);
  const [error, setError] = useState("");
  const [leaving, setLeaving] = useState<string | null>(null);
  const [busy, start] = useTransition();
  const byId = new Map(kids.map((k) => [k.id, k]));
  const inside = checkins.filter((c) => !c.out_at).flatMap((c) => { const kid = byId.get(c.kid_id); return kid ? [{ ...c, kid }] : []; });
  const there = new Set(inside.map((c) => c.kid_id));
  const words = plain(search).split(/\s+/).filter(Boolean);
  const found = kids.filter((k) => !there.has(k.id) && words.every((w) => plain(`${k.full_name} ${k.guardian_name}`).includes(w) || k.guardian_phone.includes(w)));
  const hour = (iso: string) => new Intl.DateTimeFormat("pt-BR", { hour: "2-digit", minute: "2-digit", timeZone }).format(new Date(iso));
  const enter = (kid: Kid) => start(async () => {
    const r = await checkInKid(kid.id);
    setError("error" in r ? r.error : "");
    if ("code" in r) { setEntered({ kid, ...r }); setSearch(""); window.scrollTo({ top: 0, behavior: "smooth" }); }
  });
  return (
    <div className="space-y-5">
      {entered && (
        <section role="status" className="rounded-xl border border-brand/30 bg-brand-soft p-5">
          <p className="font-medium">{entered.kid.full_name} entrou.</p>
          <div className="my-3 flex flex-wrap items-center gap-x-8 gap-y-4">
            <div><p className="text-sm text-muted">Número</p><p className="num text-4xl font-semibold text-brand">{entered.number}</p></div>
            <div><p className="text-sm text-muted">Código para buscar</p><p className="num text-4xl font-semibold tracking-[0.2em] text-brand">{entered.code}</p></div>
            <div className="flex items-center gap-3">
              <div className="w-28 rounded-lg bg-white p-1.5" role="img" aria-label="QR code do link da família" dangerouslySetInnerHTML={{ __html: renderSVG(entered.link, { border: 1 }) }} />
              <p className="max-w-40 text-sm text-muted">O responsável aponta a câmera e acompanha pelo celular.</p>
            </div>
          </div>
          <p className="mb-4 text-sm text-muted">Mostre ou envie agora: por segurança, o código não aparece de novo aqui.</p>
          <div className="flex flex-wrap gap-2">
            <a href={whatsappUrl(entered.kid.guardian_phone, codeMessage(voice, entered.kid.guardian_name, entered.kid.full_name, entered.code, entered.number, entered.link))} target="_blank" rel="noreferrer" className={buttonStyles.primary}>Enviar para {entered.kid.guardian_name.split(" ")[0]}</a>
            <button type="button" className={buttonStyles.secondary} onClick={() => setEntered(null)}>Fechar</button>
          </div>
        </section>
      )}
      <Card title={inside.length === 1 ? "1 criança na sala" : `${inside.length} crianças na sala`}>
        {inside.length ? (
          <ul className="-my-3 divide-y divide-line">
            {inside.map(({ id, kid, in_at, number }) => (
              <li key={id} className="flex flex-wrap items-center gap-x-3 gap-y-3 py-3">
                {number && <span className="num grid h-11 min-w-11 place-items-center rounded-lg bg-brand-soft px-2 text-lg font-semibold text-brand"><span className="sr-only">Número </span>{number}</span>}
                <div className="min-w-0 flex-1 basis-44">
                  <Link href={`/360/kids/${kid.id}`} className="font-medium hover:text-brand hover:underline">{kid.full_name}</Link>
                  <p className="text-sm text-muted">{ageLabel(kid.birth_date, today)}, entrou às {hour(in_at)}</p>
                  <Care kid={kid} />
                </div>
                <div className="flex flex-wrap gap-2">
                  <Call id={id} kid={kid} number={number} />
                  <button type="button" className={buttonStyles.primary} aria-expanded={leaving === id} onClick={() => setLeaving(leaving === id ? null : id)}>Saída<span className="sr-only"> de {kid.full_name}</span></button>
                </div>
                {leaving === id && <CheckOut id={id} kid={kid} />}
              </li>
            ))}
          </ul>
        ) : <p className="text-sm text-muted">Procure a criança abaixo e toque em Entrada.</p>}
      </Card>
      <Card title="Registrar entrada">
        <Input type="search" aria-label="Procurar criança" placeholder="Nome da criança ou do responsável" value={search} onChange={(e) => setSearch(e.target.value)} />
        {error && <p role="alert" className="mt-3 text-sm text-expense">{error}</p>}
        <ul className="mt-2 divide-y divide-line">
          {found.slice(0, LIMIT).map((k) => (
            <li key={k.id} className="flex flex-wrap items-center gap-3 py-3">
              <div className="min-w-0 flex-1 basis-48">
                <Link href={`/360/kids/${k.id}`} className="font-medium hover:text-brand hover:underline">{k.full_name}</Link>
                <p className="text-sm text-muted">{ageLabel(k.birth_date, today)}, com {k.guardian_name}</p>
                <Care kid={k} />
              </div>
              <button type="button" className={buttonStyles.primary} disabled={busy} onClick={() => enter(k)}>Entrada<span className="sr-only"> de {k.full_name}</span></button>
            </li>
          ))}
        </ul>
        {found.length > LIMIT && <p className="pt-2 text-sm text-muted">E mais {found.length - LIMIT}. Escreva o nome para achar.</p>}
        {!found.length && <p className="pt-3 text-sm text-muted">{words.length ? "Ninguém com esse nome fora da sala. É a primeira vez? Cadastre a criança." : kids.length ? "Todas as crianças cadastradas já entraram." : "Nenhuma criança cadastrada ainda."}</p>}
      </Card>
    </div>
  );
}
