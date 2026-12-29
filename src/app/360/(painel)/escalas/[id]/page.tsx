import { getChurchInfo } from "@/lib/church-server";
import Link from "next/link";
import { notFound } from "next/navigation";
import { z } from "zod";
import { mySectors } from "../../data";
import { listDutyRoles, type Roster } from "../data";
import { AssignForm, CopyButton, DeleteRosterForm, RosterForm, SendLink, SwapButton, UnassignButton } from "../forms";
import { Badge, ButtonLink, Card, Notice, PageHeader } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { longDate, todayIn } from "@/lib/dates";
import { env } from "@/lib/env";
import { whatsappUrl } from "@/lib/phone";
import { groupMessage, personMessage, safeUrl, STATUS_LABEL, type RosterStatus } from "@/lib/roster";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Escala" };

type Assigned = { id: string; role_id: string; person_id: string; token: string; status: RosterStatus; note: string | null; sent_at: string | null; suggested_id: string | null; person: { full_name: string; phone: string | null } | null };
const TONE = { pendente: "neutral", confirmado: "good", recusado: "bad" } as const;

export default async function EscalaPage({ params }: { params: Promise<{ id: string }> }) {
  const me = await requireChurch();
  const voice = await getChurchInfo();
  const { id } = await params;
  if (!me.ready || !z.uuid().safeParse(id).success) notFound();
  const supabase = await createClient();
  const { data: roster } = await supabase.from("rosters").select("id, sector_id, title, on_date, starts_at, notes, songs").eq("id", id).maybeSingle<Roster>();
  const sector = roster && (await mySectors(me)).find((s) => s.id === roster.sector_id);
  if (!roster || !sector) notFound();
  const [allRoles, assignedRes, teamRes, conflictsRes] = await Promise.all([
    listDutyRoles(sector.id),
    supabase.from("roster_people").select("id, role_id, person_id, token, status, note, sent_at, suggested_id, person:people(full_name, phone)").eq("roster_id", id).order("created_at"),
    supabase.from("sector_people").select("person:people(id, full_name, is_active)").eq("sector_id", sector.id),
    supabase.rpc("roster_conflicts", { p_roster: id }),
  ]);
  const assigned = (assignedRes.data ?? []) as unknown as Assigned[];
  const team = ((teamRes.data ?? []) as unknown as { person: { id: string; full_name: string; is_active: boolean } | null }[])
    .flatMap((r) => (r.person?.is_active ? r.person : []))
    .sort((a, b) => a.full_name.localeCompare(b.full_name, "pt-BR"));
  const conflicts = new Map<string, string>();
  for (const c of (conflictsRes.data ?? []) as { person_id: string; reason: string }[]) conflicts.set(c.person_id, [conflicts.get(c.person_id), c.reason].filter(Boolean).join("; "));
  // Função retirada continua aparecendo enquanto houver alguém nela.
  const roles = (allRoles ?? []).filter((r) => r.is_active || assigned.some((a) => a.role_id === r.id));
  const open = roster.on_date >= todayIn(me.org.timezone);
  const head = { sector: sector.name, title: roster.title, date: roster.on_date, time: roster.starts_at.slice(0, 5) };
  const name = (a: Assigned) => a.person?.full_name ?? "Pessoa fora do setor";
  const count = (s: RosterStatus) => assigned.filter((a) => a.status === s).length;
  const group = groupMessage(head, roles.map((r) => ({ name: r.name, people: assigned.filter((a) => a.role_id === r.id && a.status !== "recusado").map(name) })), roster.songs, roster.notes);
  const noPhone = open && assigned.some((a) => !a.person?.phone);
  return (
    <>
      <PageHeader
        title={roster.title}
        description={`${sector.name} · ${longDate(roster.on_date)}, às ${head.time}`}
        actions={
          <>
            {assigned.length > 0 && <CopyButton text={group}>Copiar para o grupo</CopyButton>}
            <ButtonLink variant="secondary" href={`/360/escalas/nova?copiar=${roster.id}`}>Copiar para outra data</ButtonLink>
          </>
        }
      />
      {assigned.length > 0 && (
        <p className="text-sm text-muted">
          <strong className="text-ink">{count("confirmado")}</strong> de <strong className="text-ink">{assigned.length}</strong> confirmados
          {count("recusado") > 0 && <>, <strong className="text-expense">{count("recusado")} não {count("recusado") === 1 ? "pode" : "podem"}</strong></>}
        </p>
      )}
      {noPhone && <Notice>Quem está sem WhatsApp no cadastro não tem o botão Enviar. Abra a pessoa e complete o número.</Notice>}
      <div className="grid grid-cols-1 items-start gap-5 lg:grid-cols-[minmax(0,1fr)_22rem]">
        {roles.length ? (
          <ul className="divide-y divide-line rounded-xl border border-line bg-surface">
            {roles.map((role) => {
              const here = assigned.filter((a) => a.role_id === role.id);
              return (
                <li key={role.id} className="grid gap-3 p-4 sm:grid-cols-[9rem_minmax(0,1fr)]">
                  <h2 className="font-semibold sm:pt-2">{role.name}</h2>
                  <div className="min-w-0 space-y-3">
                    {here.map((a) => {
                      const mine = assigned.filter((x) => x.person_id === a.person_id);
                      const url = `${env.churchUrl()}/escala/${a.token}`;
                      return (
                        <div key={a.id} className="flex flex-wrap items-center gap-x-3 gap-y-1">
                          <div className="min-w-0 flex-1 basis-40">
                            <Link href={`/360/pessoas/${a.person_id}`} className="-my-2 block truncate py-2 font-medium hover:text-brand hover:underline">{name(a)}</Link>
                            <span className="mt-1 flex flex-wrap items-center gap-2 text-xs text-muted">
                              <Badge tone={TONE[a.status]}>{a.status === "pendente" && !a.sent_at ? "Não enviado" : STATUS_LABEL[a.status]}</Badge>
                              {a.note && <span>“{a.note}”</span>}
                              {open && a.status !== "recusado" && conflicts.has(a.person_id) && <span className="text-warn">{conflicts.get(a.person_id)}</span>}
                            </span>
                          </div>
                          {open && (
                            <span className="flex items-center gap-1">
                              {a.status !== "recusado" && a.status !== "confirmado" && a.person?.phone && (
                                <SendLink ids={[a.id]} name={name(a)} sent={!!a.sent_at} href={whatsappUrl(a.person.phone, personMessage(voice, head, name(a), [role.name], url))} />
                              )}
                              <UnassignButton id={a.id} name={`${name(a)} de ${role.name}`} />
                            </span>
                          )}
                          {open && a.status === "recusado" && a.suggested_id && (
                            <div className="flex basis-full flex-wrap items-center gap-x-3 gap-y-2 rounded-lg bg-bg px-3 py-2 text-sm">
                              <p className="min-w-0 flex-1 basis-40">Indicou <strong>{team.find((p) => p.id === a.suggested_id)?.full_name ?? "alguém que saiu do setor"}</strong> para ir no lugar.</p>
                              {team.some((p) => p.id === a.suggested_id) && <SwapButton id={a.id} />}
                            </div>
                          )}
                          {mine.length > 1 && mine[0].id !== a.id && <span className="basis-full text-xs text-muted">Também em outra função neste dia.</span>}
                        </div>
                      );
                    })}
                    {open && role.is_active && (
                      <AssignForm
                        roster={roster.id}
                        role={role.id}
                        roleName={role.name}
                        people={team.filter((p) => !here.some((a) => a.person_id === p.id)).map((p) => ({ id: p.id, name: p.full_name, warning: conflicts.get(p.id) }))}
                      />
                    )}
                    {!open && !here.length && <p className="text-sm text-muted sm:pt-2">Ninguém</p>}
                  </div>
                </li>
              );
            })}
          </ul>
        ) : (
          <Notice tone="info">
            Este setor ainda não tem funções de escala. <Link href={`/360/setores/${sector.slug}#funcoes`} className="font-medium underline">Criar funções</Link>
          </Notice>
        )}
        <div className="space-y-5">
          {(roster.songs.length > 0 || roster.notes) && (
            <Card title={roster.songs.length ? "Músicas" : "Recado"}>
              {roster.songs.length > 0 && (
                <ol className="list-decimal space-y-1.5 pl-5 text-sm">
                  {roster.songs.map((s, i) => (
                    <li key={i}>
                      {safeUrl(s.url) ? <a href={safeUrl(s.url)} target="_blank" rel="noreferrer" className="text-brand underline">{s.title}</a> : s.title}
                      {s.key && <span className="text-muted"> · tom {s.key}</span>}
                    </li>
                  ))}
                </ol>
              )}
              {roster.notes && <p className="mt-3 whitespace-pre-line text-sm text-muted first:mt-0">{roster.notes}</p>}
            </Card>
          )}
          {open && (
            <Card>
              <details>
                <summary className="cursor-pointer text-[15px] font-semibold">Editar escala</summary>
                <div className="mt-4 space-y-3">
                  <RosterForm key={`${roster.on_date}${roster.starts_at}`} roster={roster} date={roster.on_date} songs={sector.base === "adorai" || roster.songs.length > 0} />
                  <DeleteRosterForm id={roster.id} />
                </div>
              </details>
            </Card>
          )}
        </div>
      </div>
    </>
  );
}
