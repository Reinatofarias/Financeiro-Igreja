"use client";

import { startTransition, useActionState, useEffect, useState } from "react";
import { saveBrand, saveChurch } from "../actions";
import { FormMessage, SubmitButton } from "@/components/form";
import { buttonStyles, Field, Input, Select } from "@/components/ui";
import { brandStyle, readableUnderWhite, type Church } from "@/lib/church";
import { formatPhone } from "@/lib/phone";
import { TIMEZONES } from "@/lib/timezones";

const DEFAULT_COLOR = "#6e0d1d";
type Org = { name: string; legal_name: string | null; document: string | null; timezone: string };

export function ChurchForm({ org, church }: { org: Org; church: Church }) {
  const [state, action] = useActionState(saveChurch, null);
  const known = TIMEZONES.some((t) => t.id === org.timezone);
  return (
    <form onSubmit={(e) => { e.preventDefault(); const data = new FormData(e.currentTarget); startTransition(() => action(data)); }} className="space-y-4">
      <Field label="Nome da igreja" htmlFor="ch-name" hint="Aparece nas páginas, nos e-mails e nas mensagens."><Input id="ch-name" name="name" required minLength={2} maxLength={160} defaultValue={org.name} /></Field>
      <div className="grid gap-4 sm:grid-cols-2">
        <Field label="WhatsApp da igreja (opcional)" htmlFor="ch-phone"><Input id="ch-phone" name="phone" type="tel" inputMode="tel" maxLength={20} defaultValue={formatPhone(church.phone)} placeholder="(81) 90000-0000" /></Field>
        <Field label="Fuso horário" htmlFor="ch-tz">
          <Select id="ch-tz" name="timezone" defaultValue={known ? org.timezone : ""} required>
            {!known && <option value="">Escolha</option>}
            {TIMEZONES.map((t) => <option key={t.id} value={t.id}>{t.label}</option>)}
          </Select>
        </Field>
      </div>
      <Field label="Endereço (opcional)" htmlFor="ch-address" hint="Já vem preenchido no local dos eventos novos."><Input id="ch-address" name="address" maxLength={200} defaultValue={church.address ?? ""} placeholder="Rua, número, bairro e cidade" /></Field>
      <div className="grid gap-4 sm:grid-cols-2">
        <Field label="Razão social (opcional)" htmlFor="ch-legal"><Input id="ch-legal" name="legal_name" maxLength={200} defaultValue={org.legal_name ?? ""} /></Field>
        <Field label="CNPJ (opcional)" htmlFor="ch-doc"><Input id="ch-doc" name="document" inputMode="numeric" maxLength={20} defaultValue={org.document ?? ""} /></Field>
      </div>
      <FormMessage state={state} />
      <SubmitButton>Salvar dados</SubmitButton>
    </form>
  );
}

export function BrandForm({ church }: { church: Church }) {
  const [state, action, pending] = useActionState(saveBrand, null);
  const [color, setColor] = useState(church.color);
  const [picked, setPicked] = useState<string | null>(null);
  const [removed, setRemoved] = useState(false);
  useEffect(() => () => { if (picked) URL.revokeObjectURL(picked); }, [picked]);
  const logo = picked ?? (removed ? null : church.logo);
  const light = color !== null && !readableUnderWhite(color);
  return (
    <form onSubmit={(e) => { e.preventDefault(); const data = new FormData(e.currentTarget); startTransition(() => action(data)); }} className="space-y-4">
      <div style={brandStyle(color)} className="bg-brand-glow flex items-center gap-3 rounded-xl p-5 text-white" aria-label="Como fica">
        {/* eslint-disable-next-line @next/next/no-img-element -- prévia do arquivo escolhido */}
        <img src={logo ?? "/360/brand/simbolo-360-claro.svg"} alt="" className={`h-12 max-w-32 w-auto object-contain ${logo ? "rounded-lg bg-white p-1" : ""}`} />
        <span className="font-semibold">{church.name}</span>
      </div>
      <Field label="Logo" htmlFor="b-logo" hint="PNG, JPG ou WebP, com menos de 900 KB. Aparece sobre um fundo branco.">
        <Input id="b-logo" name="logo" type="file" accept="image/png,image/jpeg,image/webp" onChange={(e) => { const f = e.target.files?.[0]; setPicked(f ? URL.createObjectURL(f) : null); }} />
      </Field>
      {church.logo && !picked && <label className="flex min-h-10 items-center gap-3 text-sm"><input type="checkbox" name="default_logo" checked={removed} onChange={(e) => setRemoved(e.target.checked)} className="h-5 w-5 accent-[var(--brand)]" />Voltar ao símbolo padrão</label>}
      <Field label="Cor principal" htmlFor="b-color" hint="Escolha um tom escuro: os botões têm texto branco.">
        <Input id="b-color" name="color" type="color" value={color ?? DEFAULT_COLOR} onChange={(e) => setColor(e.target.value)} className="h-12 max-w-32 p-1" />
      </Field>
      {color === null && <input type="hidden" name="default_color" value="on" />}
      {light && <p role="alert" className="text-sm text-expense">Esta cor é clara demais para o texto branco. Escolha um tom mais escuro.</p>}
      <FormMessage state={state} />
      <div className="flex flex-wrap gap-2">
        <button className={buttonStyles.primary} disabled={pending || light}>{pending ? "Salvando…" : "Salvar logo e cor"}</button>
        {color !== null && <button type="button" className={buttonStyles.ghost} onClick={() => setColor(null)}>Usar a cor padrão</button>}
      </div>
    </form>
  );
}
