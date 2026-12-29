"use client";

import { useVoice } from "@/components/church";
import { startTransition, useActionState } from "react";
import { register } from "./actions";
import { FormMessage } from "@/components/form";
import { buttonStyles, Field, Input, Select, Textarea } from "@/components/ui";
import { HOW_LABEL } from "@/lib/visitors";

export function VisitorForm({ units }: { units: { id: string; name: string }[] }) {
  const voice = useVoice();
  const [state, action, pending] = useActionState(register, null);
  if (state?.ok) {
    return (
      <div role="status" className="space-y-4">
        <h1 className="text-2xl font-semibold tracking-tight">Pronto, recebemos o seu cadastro!</h1>
        <p className="text-sm text-muted">Alguém da nossa equipe vai falar com você pelo WhatsApp. Que bom ter você com a gente.</p>
        <a href="/visita" className={buttonStyles.secondary}>Ver os dias de culto</a>
      </div>
    );
  }
  return (
    // Sem o preventDefault, o React limparia os campos quando faltasse algo.
    <form onSubmit={(e) => { e.preventDefault(); const data = new FormData(e.currentTarget); startTransition(() => action(data)); }} className="space-y-4">
      <div className="pb-2">
        <h1 className="text-2xl font-semibold tracking-tight">Que bom ter você aqui!</h1>
        <p className="mt-1 text-sm text-muted">Conte um pouco sobre você. Leva menos de um minuto.</p>
      </div>
      <Field label="Seu nome" htmlFor="c-name"><Input id="c-name" name="name" required minLength={2} maxLength={120} autoComplete="name" /></Field>
      <Field label="WhatsApp, com DDD" htmlFor="c-phone"><Input id="c-phone" name="phone" type="tel" inputMode="tel" required maxLength={20} autoComplete="tel-national" placeholder="(81) 90000-0000" /></Field>
      {units.length > 1 && (
        <Field label="Onde você está visitando?" htmlFor="c-unit">
          <Select id="c-unit" name="unit" required defaultValue="">
            <option value="" disabled>Escolha</option>
            {units.map((u) => <option key={u.id} value={u.id}>{u.name}</option>)}
          </Select>
        </Field>
      )}
      <Field label="Bairro (opcional)" htmlFor="c-area"><Input id="c-area" name="neighborhood" maxLength={80} /></Field>
      <Field label="Como conheceu a igreja? (opcional)" htmlFor="c-how">
        <Select id="c-how" name="how" defaultValue="">
          <option value="">Escolha</option>
          {Object.entries(HOW_LABEL).map(([k, v]) => <option key={k} value={k}>{v}</option>)}
        </Select>
      </Field>
      <Field label="Quer que a gente ore por algo? (opcional)" htmlFor="c-prayer" hint="Só quem vai cuidar de você e os líderes do acolhimento leem."><Textarea id="c-prayer" name="prayer" rows={2} maxLength={600} /></Field>
      <label className="flex min-h-10 items-start gap-3 text-sm"><input type="checkbox" name="ark" className="mt-0.5 h-5 w-5 shrink-0 accent-[var(--brand)]" /><span>Quero conhecer uma arca, os grupos que se reúnem nas casas.</span></label>
      <label className="flex min-h-10 items-start gap-3 text-sm"><input type="checkbox" name="consent" required className="mt-0.5 h-5 w-5 shrink-0 accent-[var(--brand)]" /><span>Autorizo a {voice.name} a guardar estes dados para me receber e falar comigo pelo WhatsApp. Posso pedir para apagar quando quiser.</span></label>
      <div className="hidden" aria-hidden><label>Não preencha<input name="site" tabIndex={-1} autoComplete="off" /></label></div>
      <button className={`${buttonStyles.primary} min-h-12 w-full text-base`} disabled={pending}>{pending ? "Enviando…" : "Enviar"}</button>
      <FormMessage state={state} />
      <p className="text-xs text-muted">Para cadastrar uma criança, fale com a equipe do Kids.</p>
    </form>
  );
}
