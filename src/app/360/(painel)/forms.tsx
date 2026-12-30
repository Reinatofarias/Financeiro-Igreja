"use client";

import Link from "next/link";
import { useActionState, useEffect, useRef, useState, useTransition, type ReactNode } from "react";
import { addToGroup, changeAccess, createAccess, deletePerson, findPeople, removeFromGroup, resetAccess, makeLeader, revokeAccess, savePerson, updateArk, type FoundPerson, type NewAccessState } from "./actions";
import type { Ark, Person } from "./data";
import { FormMessage, SubmitButton } from "@/components/form";
import { buttonStyles, Field, Input, Select } from "@/components/ui";
import { formatPhone, whatsappUrl } from "@/lib/phone";

type Option = { id: string; name: string };

export function PersonForm({ person, isAdmin, sector, ark, back }: { person?: Person; isAdmin: boolean; sector?: string; ark?: string; back?: string }) {
  const [state, action] = useActionState(savePerson, null);
  return (
    <FormKeep action={action} className="space-y-4">
      {person && <input type="hidden" name="id" value={person.id} />}
      {sector && <input type="hidden" name="sector" value={sector} />}
      {ark && <input type="hidden" name="ark" value={ark} />}
      {back && <input type="hidden" name="back" value={back} />}
      <div className="grid gap-4 sm:grid-cols-2">
        <Field label="Nome completo" htmlFor="p-name"><Input id="p-name" name="name" defaultValue={person?.full_name} required minLength={2} maxLength={120} autoComplete="off" /></Field>
        <Field label="WhatsApp" htmlFor="p-phone" hint="Com DDD. É por aqui que as escalas vão chegar."><Input id="p-phone" name="phone" type="tel" inputMode="tel" defaultValue={formatPhone(person?.phone)} maxLength={20} autoComplete="off" /></Field>
        <Field label="E-mail (opcional)" htmlFor="p-email"><Input id="p-email" name="email" type="email" defaultValue={person?.email ?? ""} autoComplete="off" /></Field>
        <Field label="Data de nascimento (opcional)" htmlFor="p-birth"><Input id="p-birth" name="birth" type="date" defaultValue={person?.birth_date ?? ""} /></Field>
        <Field label="Situação na igreja" htmlFor="p-kind">
          <Select id="p-kind" name="kind" defaultValue={person?.kind ?? "membro"}>
            <option value="membro">Membro</option>
            <option value="congregado">Congregado</option>
            <option value="visitante">Visitante</option>
          </Select>
        </Field>
      </div>
      <details className="rounded-lg border border-line p-3" open={!!person?.guardian_name}>
        <summary className="cursor-pointer text-sm font-medium">Responsável (obrigatório para crianças)</summary>
        <div className="mt-3 grid gap-4 sm:grid-cols-2">
          <Field label="Nome do responsável" htmlFor="p-gname"><Input id="p-gname" name="guardian_name" defaultValue={person?.guardian_name ?? ""} maxLength={120} autoComplete="off" /></Field>
          <Field label="WhatsApp do responsável" htmlFor="p-gphone"><Input id="p-gphone" name="guardian_phone" type="tel" defaultValue={formatPhone(person?.guardian_phone)} maxLength={20} autoComplete="off" /></Field>
        </div>
      </details>
      {!person && (
        <label className="flex items-start gap-2 text-sm">
          <input type="checkbox" name="consent" required className="mt-0.5 h-4 w-4" />
          A pessoa (ou o responsável) autorizou guardar estes dados para o contato da igreja.
        </label>
      )}
      {person && isAdmin && (
        <label className="flex items-center gap-2 text-sm">
          <input type="checkbox" name="inactive" defaultChecked={!person.is_active} className="h-4 w-4" />
          Cadastro inativo (não aparece nas buscas)
        </label>
      )}
      <FormMessage state={state} />
      <SubmitButton>{person ? "Salvar" : "Cadastrar"}</SubmitButton>
    </FormKeep>
  );
}

/** Formulário que mantém os campos depois do envio (o React limpa por padrão quando usa action). */
function FormKeep({ action, children, className }: { action: (form: FormData) => void; children: React.ReactNode; className?: string }) {
  const [, start] = useTransition();
  return (
    <form
      className={className}
      action={action}
      onSubmit={(e) => {
        e.preventDefault();
        const data = new FormData(e.currentTarget);
        start(() => action(data));
      }}
    >
      {children}
    </form>
  );
}

export function DeletePersonForm({ id }: { id: string }) {
  const [state, action] = useActionState(deletePerson, null);
  return (
    <form action={action} className="space-y-2">
      <input type="hidden" name="id" value={id} />
      <SubmitButton variant="ghost" confirm="Excluir este cadastro de vez? Não dá para desfazer.">Excluir cadastro</SubmitButton>
      <FormMessage state={state} />
    </form>
  );
}

export function RemoveButton({ person, name, sector, ark }: { person: string; name: string; sector?: string; ark?: string }) {
  const [state, action] = useActionState(removeFromGroup, null);
  return (
    <form action={action}>
      <input type="hidden" name="person" value={person} />
      {sector && <input type="hidden" name="sector" value={sector} />}
      {ark && <input type="hidden" name="ark" value={ark} />}
      <SubmitButton variant="ghost" confirm={`Retirar ${name}? O cadastro da pessoa continua guardado.`}>Retirar</SubmitButton>
      {!state?.ok && <FormMessage state={state} />}
    </form>
  );
}

/** Procura quem já está cadastrado. `children` desenha o botão de cada pessoa encontrada. */
export function PersonSearch({ id, children }: { id: string; children: (person: FoundPerson) => ReactNode }) {
  const [query, setQuery] = useState("");
  const [found, setFound] = useState<{ query: string; people: FoundPerson[] } | null>(null);
  const term = query.trim();
  useEffect(() => {
    if (term.length < 3) return;
    let current = true;
    const timer = setTimeout(async () => {
      const people = await findPeople(term);
      if (current) setFound({ query: term, people });
    }, 300);
    return () => {
      current = false;
      clearTimeout(timer);
    };
  }, [term]);
  const ready = term.length >= 3 && found?.query === term;
  return (
    <>
      <Field label="Procurar pelo nome" htmlFor={id} hint="Digite pelo menos 3 letras."><Input id={id} type="search" value={query} onChange={(e) => setQuery(e.target.value)} autoComplete="off" /></Field>
      <div aria-live="polite">
        {ready && found.people.length === 0 && <p className="text-sm text-muted">Ninguém encontrado com esse nome.</p>}
        {ready && found.people.length > 0 && (
          <ul className="divide-y divide-line rounded-lg border border-line">
            {found.people.map((p) => (
              <li key={p.id} className="flex items-center justify-between gap-3 px-3 py-2 text-sm">
                <span className="min-w-0 truncate">
                  {p.full_name}
                  {p.phone_end && <span className="text-muted"> · final {p.phone_end}</span>}
                </span>
                {children(p)}
              </li>
            ))}
          </ul>
        )}
      </div>
    </>
  );
}

/** Se não achar a pessoa, leva para o cadastro novo já ligado ao grupo. */
export function AddPerson({ sector, ark, newHref }: { sector?: string; ark?: string; newHref: string }) {
  const [state, action, pending] = useActionState(addToGroup, null);
  return (
    <div className="space-y-3">
      <PersonSearch id="ap-q">
        {(p) => (
          <form action={action}>
            <input type="hidden" name="person" value={p.id} />
            {sector && <input type="hidden" name="sector" value={sector} />}
            {ark && <input type="hidden" name="ark" value={ark} />}
            <button className={buttonStyles.secondary} disabled={pending}>Adicionar</button>
          </form>
        )}
      </PersonSearch>
      <FormMessage state={state} />
      <Link href={newHref} className={buttonStyles.secondary}>Cadastrar pessoa nova</Link>
    </div>
  );
}

export function ArkForm({ ark, weekdays }: { ark: Ark; weekdays: string[] }) {
  const [state, action] = useActionState(updateArk, null);
  return (
    <FormKeep action={action} className="space-y-4">
      <input type="hidden" name="id" value={ark.id} />
      <div className="grid gap-4 sm:grid-cols-2">
        <Field label="Dia da semana" htmlFor="a-day">
          <Select id="a-day" name="weekday" defaultValue={ark.weekday ?? ""}>
            <option value="">A definir</option>
            {weekdays.map((d, i) => <option key={d} value={i}>{d}</option>)}
          </Select>
        </Field>
        <Field label="Horário" htmlFor="a-time"><Input id="a-time" name="starts_at" type="time" defaultValue={ark.starts_at?.slice(0, 5) ?? ""} /></Field>
      </div>
      <Field label="Endereço" htmlFor="a-address"><Input id="a-address" name="address" defaultValue={ark.address ?? ""} maxLength={200} /></Field>
      <Field label="Complemento" htmlFor="a-comp"><Input id="a-comp" name="complement" defaultValue={ark.complement ?? ""} maxLength={120} /></Field>
      <FormMessage state={state} />
      <SubmitButton>Salvar</SubmitButton>
    </FormKeep>
  );
}

const LEVELS = [
  { value: "lider_setor", label: "Líder de setor", help: "Vê e organiza só as pessoas do setor dele. Não vê o financeiro." },
  { value: "lider_arca", label: "Líder de arca", help: "Vê e organiza só as pessoas da arca dele. Não vê o financeiro." },
  { value: "pastor_presidente", label: "Pastor(a) presidente", help: "Cuida de todas as unidades. Não cria usuários nem vê o financeiro, a não ser que também seja administrador." },
  { value: "pastor_local", label: "Pastor(a) local", help: "Cuida das pessoas, arcas, setores e visitantes da unidade dele. Não vê as outras unidades." },
  { value: "pastor_auxiliar", label: "Pastor(a) auxiliar", help: "Vê o mesmo que o pastor local da unidade, mas não exclui." },
  { value: "supervisor_arcas", label: "Supervisor de arcas", help: "Acompanha as arcas. Não vê o financeiro." },
  { value: "tesoureiro", label: "Tesoureiro", help: "Cuida de todo o financeiro." },
  { value: "operador", label: "Operador financeiro", help: "Registra lançamentos no financeiro." },
  { value: "aprovador", label: "Aprovador", help: "Aprova pagamentos no financeiro." },
  { value: "auditor", label: "Conselho fiscal", help: "Consulta o financeiro sem alterar nada." },
  { value: "lideranca", label: "Liderança (resumo financeiro)", help: "Vê só os totais do financeiro." },
  { value: "admin", label: "Administrador", help: "Vê e altera tudo, inclusive usuários e financeiro. No próximo acesso, o sistema pede para ativar as duas etapas." },
];
const ADMIN_CONFIRM = "Administrador vê e altera tudo, inclusive usuários e financeiro. Confirmar?";

/** Nível e, quando for liderança, onde e em que função. O prefixo separa os campos quando há mais de um formulário na tela. */
function LevelFields({ prefix, label, level, onLevel, units, unit, sectors, arks, sector, ark, helper }: { prefix: string; label: string; level: string; onLevel: (v: string) => void; units: Option[]; unit?: string; sectors: Option[]; arks: Option[]; sector?: string; ark?: string; helper?: boolean }) {
  return (
    <>
      <Field label={label} htmlFor={`${prefix}-level`} hint={LEVELS.find((l) => l.value === level)?.help}>
        <Select id={`${prefix}-level`} name="level" value={level} onChange={(e) => onLevel(e.target.value)}>
          {LEVELS.map((l) => <option key={l.value} value={l.value}>{l.label}</option>)}
        </Select>
      </Field>
      {(level === "pastor_local" || level === "pastor_auxiliar") && (units.length > 1 ? <GroupSelect prefix={prefix} name="unit" label="De qual unidade" options={units} chosen={unit} /> : <input type="hidden" name="unit" value={units[0]?.id} />)}
      {level === "supervisor_arcas" && units.length > 1 && (
        <Field label="Arcas de qual unidade" htmlFor={`${prefix}-unit`}>
          <Select id={`${prefix}-unit`} name="unit" defaultValue={unit ?? ""}>
            <option value="">Todas as unidades</option>
            {units.map((u) => <option key={u.id} value={u.id}>{u.name}</option>)}
          </Select>
        </Field>
      )}
      {level === "lider_setor" && <GroupSelect prefix={prefix} name="sector" label="Qual setor" options={sectors} chosen={sector} />}
      {level === "lider_arca" && <GroupSelect prefix={prefix} name="ark" label="Qual arca" options={arks} chosen={ark} />}
      {(level === "lider_setor" || level === "lider_arca") && (
        <Field label="Função" htmlFor={`${prefix}-helper`} hint="Um líder por área. Auxiliares são opcionais e veem o mesmo que o líder.">
          <Select id={`${prefix}-helper`} name="helper" defaultValue={helper ? "sim" : "nao"}>
            <option value="nao">Líder</option>
            <option value="sim">Auxiliar</option>
          </Select>
        </Field>
      )}
    </>
  );
}

export function NewAccessForm({ units, sectors, arks, entryUrl, sector, ark, helper }: { units: Option[]; sectors: Option[]; arks: Option[]; entryUrl: string; sector?: string; ark?: string; helper?: boolean }) {
  const [state, action] = useActionState(createAccess, null);
  const [level, setLevel] = useState(ark ? "lider_arca" : "lider_setor");
  const login = state?.login;
  return (
    <div className="space-y-4">
      <FormKeep action={action} className="space-y-4">
        <div className="grid gap-4 sm:grid-cols-2">
          <Field label="Nome completo" htmlFor="u-name"><Input id="u-name" name="name" required minLength={2} maxLength={120} autoComplete="off" /></Field>
          <Field label="E-mail" htmlFor="u-email" hint="É com ele que a pessoa vai entrar."><Input id="u-email" name="email" type="email" required autoComplete="off" /></Field>
          <Field label="WhatsApp (opcional)" htmlFor="u-phone"><Input id="u-phone" name="phone" type="tel" maxLength={20} autoComplete="off" /></Field>
          <LevelFields prefix="u" label="Nível de acesso" level={level} onLevel={setLevel} units={units} sectors={sectors} arks={arks} sector={sector} ark={ark} helper={helper} />
        </div>
        {!login && <FormMessage state={state} />}
        <SubmitButton confirm={level === "admin" ? ADMIN_CONFIRM : undefined}>Criar usuário</SubmitButton>
      </FormKeep>
      {login && <LoginBox key={login.password} login={login} entryUrl={entryUrl} title="Usuário criado" />}
    </div>
  );
}

function GroupSelect({ prefix, name, label, options, chosen = "" }: { prefix: string; name: string; label: string; options: Option[]; chosen?: string }) {
  return (
    <Field label={label} htmlFor={`${prefix}-${name}`}>
      <Select id={`${prefix}-${name}`} name={name} required defaultValue={chosen}>
        <option value="" disabled>Escolha</option>
        {options.map((o) => <option key={o.id} value={o.id}>{o.name}</option>)}
      </Select>
    </Field>
  );
}

/** O acesso atual sai e o novo entra. Sem `grant`, o que muda é o perfil de administração ou do financeiro. */
export function ChangeLevelForm({ id, user, email, grant, name, current, level: now, unit, sector, ark, helper, units, sectors, arks }: { id: string; user?: string; email?: string; grant?: string; name: string; current: string; level: string; unit?: string; sector?: string; ark?: string; helper?: boolean; units: Option[]; sectors: Option[]; arks: Option[] }) {
  const [state, action] = useActionState(changeAccess, null);
  const [open, setOpen] = useState(false);
  const [level, setLevel] = useState(now);
  const leads = (l: string) => ["lider_setor", "lider_arca", "supervisor_arcas"].includes(l) || l.startsWith("pastor_");
  if (!open) return <button type="button" className={buttonStyles.ghost} aria-label={`Mudar o nível de ${name}`} onClick={() => setOpen(true)}>Mudar nível</button>;
  return (
    <form action={action} className="order-last basis-full space-y-4 rounded-lg border border-line p-4">
      {user && <input type="hidden" name="user" value={user} />}
      {email && <input type="hidden" name="email" value={email} />}
      {grant && <input type="hidden" name="grant" value={grant} />}
      <div className="grid gap-4 sm:grid-cols-2">
        <LevelFields prefix={`c-${id}`} label={`Novo nível de ${name}`} level={level} onLevel={setLevel} units={units} unit={unit} sectors={sectors} arks={arks} sector={sector} ark={ark} helper={helper} />
      </div>
      {(leads(level) || leads(now)) && (
        <label className="flex min-h-11 items-center gap-2 text-sm">
          <input type="checkbox" name="keep" className="h-5 w-5 accent-[var(--brand)]" /> Manter também o acesso atual ({current})
        </label>
      )}
      <FormMessage state={state} />
      <div className="flex flex-wrap gap-2">
        <SubmitButton confirm={level === "admin" ? `${name}: ${ADMIN_CONFIRM}` : `Mudar o nível de ${name}?`}>Salvar nível</SubmitButton>
        <button type="button" className={buttonStyles.ghost} onClick={() => setOpen(false)}>Cancelar</button>
      </div>
    </form>
  );
}

export function MakeLeaderForm({ id, name }: { id: string; name: string }) {
  const [state, action] = useActionState(makeLeader, null);
  return (
    <form action={action}>
      <input type="hidden" name="id" value={id} />
      <SubmitButton variant="ghost" confirm={`${name} passa a ser líder, e quem lidera hoje vira auxiliar. Confirmar?`}>Tornar líder</SubmitButton>
      {!state?.ok && <FormMessage state={state} />}
    </form>
  );
}

export function RevokeAccessForm({ id, name }: { id: string; name: string }) {
  const [state, action] = useActionState(revokeAccess, null);
  return (
    <form action={action}>
      <input type="hidden" name="id" value={id} />
      <SubmitButton variant="ghost" confirm={`Retirar este acesso de ${name}?`}>Retirar acesso</SubmitButton>
      {!state?.ok && <FormMessage state={state} />}
    </form>
  );
}

type Login = NonNullable<NonNullable<NewAccessState>["login"]>;

/** Dados do primeiro acesso, para o administrador repassar. A senha provisória aparece uma única vez. */
function LoginBox({ login, entryUrl, title }: { login: Login; entryUrl: string; title: string }) {
  const [copied, setCopied] = useState(false);
  const box = useRef<HTMLDivElement>(null);
  useEffect(() => box.current?.focus(), []);
  const message = `Olá, ${login.name.split(" ")[0]}! Seu acesso ao Proclamai360 está pronto.\n\nEndereço: ${entryUrl}\nE-mail: ${login.email}\nSenha provisória: ${login.password}\n\nNo primeiro acesso o sistema pede para você criar a sua senha.`;
  return (
    <div ref={box} tabIndex={-1} role="status" className="w-full rounded-xl border border-income/30 bg-income/5 p-4 text-sm outline-none">
      <p className="font-medium text-income">{title}. {login.emailed ? `Enviamos um e-mail para ${login.email}.` : `Envie estes dados para ${login.name}:`}</p>
      {login.emailed && <p className="mt-1">{login.name.split(" ")[0]} cria a senha pelo link do e-mail, que vale por 24 horas. Se o e-mail não chegar, envie estes dados:</p>}
      <dl className="mt-2 grid gap-1 sm:grid-cols-[auto_1fr] sm:gap-x-3">
        <dt className="text-muted">Endereço</dt><dd className="break-all font-medium">{entryUrl}</dd>
        <dt className="text-muted">E-mail</dt><dd className="break-all font-medium">{login.email}</dd>
        <dt className="text-muted">Senha provisória</dt><dd className="font-mono text-base font-semibold tracking-wide">{login.password}</dd>
      </dl>
      <div className="mt-3 flex flex-wrap gap-2">
        {login.phone && <a href={whatsappUrl(login.phone, message)} target="_blank" rel="noreferrer" className={buttonStyles.primary}>Enviar pelo WhatsApp</a>}
        <button type="button" className={buttonStyles.secondary} onClick={() => navigator.clipboard.writeText(message).then(() => setCopied(true), () => setCopied(false))}>{copied ? "Copiado" : "Copiar mensagem"}</button>
      </div>
      <p className="mt-2 text-xs text-muted">A senha aparece só agora.</p>
    </div>
  );
}

export function ResetAccessForm({ user, name, entryUrl }: { user: string; name: string; entryUrl: string }) {
  const [state, action] = useActionState(resetAccess, null);
  if (state?.login) return <LoginBox login={state.login} entryUrl={entryUrl} title="Entrada recriada" />;
  return (
    <form action={action}>
      <input type="hidden" name="user" value={user} />
      <SubmitButton variant="ghost" confirm={`Recriar a entrada de ${name}? A senha e o autenticador atuais deixam de valer.`}>Recriar entrada</SubmitButton>
      <FormMessage state={state} />
    </form>
  );
}
