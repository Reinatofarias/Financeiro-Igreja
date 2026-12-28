"use client";

import { useVoice } from "@/components/church";
import Link from "next/link";
import { useActionState, useState } from "react";
import { moveReferral, referPerson } from "./actions";
import type { Referral } from "./data";
import { DeleteItem } from "@/components/delete-item";
import { FormMessage, SubmitButton } from "@/components/form";
import { Badge, buttonStyles, Card, Field, Select, Textarea } from "@/components/ui";
import { formatDateBR, todayIn } from "@/lib/dates";
import { whatsappUrl } from "@/lib/phone";
import { isConfidential, REFERRAL_LABEL, referralMessage, whenToRefer } from "@/lib/sectors";

type Names = Record<string, string>;
const day = (timezone: string, ts: string) => formatDateBR(todayIn(timezone, new Date(ts))).slice(0, 5);

/** Na página do setor: quem foi encaminhado e ainda precisa de atendimento. */
export function SectorReferrals({ referrals, names, me, timezone }: { referrals: Referral[]; names: Names; me: string; timezone: string }) {
  return (
    <Card title={`Pessoas encaminhadas: ${referrals.length}`}>
      <ul className="-my-3 divide-y divide-line">
        {referrals.map((r) => <SectorItem key={r.id} referral={r} names={names} me={me} timezone={timezone} />)}
      </ul>
    </Card>
  );
}

function SectorItem({ referral: r, names, me, timezone }: { referral: Referral; names: Names; me: string; timezone: string }) {
  const voice = useVoice();
  const [state, action, pending] = useActionState(moveReferral, null);
  const by = (id: string | null) => (id && names[id] ? ` por ${names[id]}` : "");
  return (
    <li className="py-3">
      <div className="flex flex-wrap items-center gap-2">
        <Link href={`/360/pessoas/${r.person_id}`} className="font-medium hover:text-brand hover:underline">{r.person?.full_name ?? "Pessoa"}</Link>
        <Badge tone={r.status === "aberto" ? "warn" : "info"}>{REFERRAL_LABEL[r.status]}</Badge>
      </div>
      <p className="mt-0.5 text-xs text-muted">
        Encaminhada em {day(timezone, r.created_at)}{by(r.created_by)}{r.taken_at && `. Atendida em ${day(timezone, r.taken_at)}${by(r.taken_by)}`}{!r.person?.phone && ". Sem WhatsApp no cadastro"}
      </p>
      {r.note && <p className="mt-1 whitespace-pre-line text-sm wrap-anywhere">{r.note}</p>}
      <form action={action} className="mt-2 flex flex-wrap items-center gap-2">
        <input type="hidden" name="id" value={r.id} />
        {r.person?.phone && <a href={whatsappUrl(r.person.phone, referralMessage(voice, r.person.full_name, me))} target="_blank" rel="noreferrer" className={buttonStyles.secondary}>Mandar mensagem</a>}
        {r.status === "aberto" && <button name="status" value="atendendo" disabled={pending} className={buttonStyles.secondary}>Já atendi</button>}
        <button name="status" value="concluido" disabled={pending} className={buttonStyles.ghost} onClick={(e) => { if (!window.confirm("Concluir? A pessoa sai desta lista.")) e.preventDefault(); }}>Concluir</button>
      </form>
      <DeleteItem type="encaminhamento" id={r.id} name="encaminhamento" confirm="Excluir este encaminhamento? Use quando foi feito por engano. Não dá para desfazer." />
      <FormMessage state={state} />
    </li>
  );
}

/** Na página da pessoa: pedir ajuda a um setor e acompanhar a resposta. */
export function ReferPerson({ person, sectors, referrals, me, timezone }: { person: string; sectors: { id: string; slug: string; name: string }[]; referrals: Referral[]; me: string; timezone: string }) {
  const [state, action] = useActionState(referPerson, null);
  const [chosen, setChosen] = useState("");
  const sector = sectors.find((s) => s.id === chosen);
  return (
    <Card title="Encaminhar para um setor">
      <form action={action} onReset={() => setChosen("")} className="space-y-4">
        <input type="hidden" name="person" value={person} />
        <Field label="Setor" htmlFor="ref-sector" hint={sector ? whenToRefer(sector.slug) : "O líder do setor passa a ver esta pessoa até concluir o atendimento."}>
          <Select id="ref-sector" name="sector" required value={chosen} onChange={(e) => setChosen(e.target.value)}>
            <option value="">Escolha</option>
            {sectors.map((s) => <option key={s.id} value={s.id}>{s.name}</option>)}
          </Select>
        </Field>
        {sector && isConfidential(sector.slug) ? (
          <p className="text-sm text-muted">Aqui o sistema guarda só a data e quem atendeu. Converse sobre o assunto direto com quem vai atender.</p>
        ) : (
          <Field label="Recado para o setor (opcional)" htmlFor="ref-note"><Textarea id="ref-note" name="note" rows={2} maxLength={400} /></Field>
        )}
        <SubmitButton>Encaminhar</SubmitButton>
        <FormMessage state={state} />
      </form>
      {referrals.length > 0 && (
        <ul className="mt-5 divide-y divide-line border-t border-line">
          {referrals.map((r) => <PersonItem key={r.id} referral={r} sector={sectors.find((s) => s.id === r.sector_id)?.name ?? "Setor"} mine={r.created_by === me} timezone={timezone} />)}
        </ul>
      )}
    </Card>
  );
}

function PersonItem({ referral: r, sector, mine, timezone }: { referral: Referral; sector: string; mine: boolean; timezone: string }) {
  const [state, action, pending] = useActionState(moveReferral, null);
  return (
    <li className="py-3 text-sm">
      <div className="flex flex-wrap items-center gap-2">
        <span className="font-medium">{sector}</span>
        <Badge tone={r.status === "aberto" ? "warn" : r.status === "atendendo" ? "info" : "neutral"}>{REFERRAL_LABEL[r.status]}</Badge>
        <span className="text-xs text-muted">{day(timezone, r.created_at)}</span>
        {mine && r.status === "aberto" && (
          <form action={action} className="ml-auto">
            <input type="hidden" name="id" value={r.id} />
            <button name="status" value="cancelado" disabled={pending} className={buttonStyles.ghost}>Cancelar</button>
          </form>
        )}
      </div>
      <FormMessage state={state} />
    </li>
  );
}
