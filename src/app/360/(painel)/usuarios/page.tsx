import Link from "next/link";
import { notFound } from "next/navigation";
import { listArks, listSectors } from "../data";
import { ChangeLevelForm, MakeLeaderForm, NewAccessForm, ResetAccessForm, RevokeAccessForm } from "../forms";
import { Badge, Card, PageHeader } from "@/components/ui";
import { levelLabel, requireChurch, type Grant } from "@/lib/auth/church";
import { ROLE_LABEL, type Role } from "@/lib/auth/context";
import { env } from "@/lib/env";
import { createClient } from "@/lib/supabase/server";

export const metadata = { title: "Usuários" };

type GrantRow = Grant & { id: string; user_id: string; is_helper: boolean; person: { full_name: string; email: string | null } | null };

export default async function UsuariosPage({ searchParams }: { searchParams: Promise<{ setor?: string; arca?: string; auxiliar?: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  if (!me.isAdmin) notFound();
  const { setor, arca, auxiliar } = await searchParams;
  const supabase = await createClient({ wholeChurch: true });
  const [sectors, arks, grants, members, profiles, invites] = await Promise.all([
    listSectors(me.org.id, true),
    listArks(me.org.id, true),
    supabase.from("access_grants").select("id, user_id, level, pastor_rank, unit_id, sector_id, ark_id, is_helper, person:people(full_name, email)").eq("organization_id", me.org.id).is("revoked_at", null).order("created_at"),
    supabase.from("memberships").select("id, user_id, role").eq("organization_id", me.org.id).eq("is_active", true).order("created_at"),
    supabase.from("profiles").select("id, full_name, email"),
    supabase.from("invitations").select("id, email, role").eq("organization_id", me.org.id).is("accepted_at", null).is("revoked_at", null).order("created_at"),
  ]);
  const leaders = (grants.data ?? []) as unknown as GrantRow[];
  const finance = (members.data ?? []).map((m) => ({ id: m.id, userId: m.user_id, role: m.role as Role, profile: profiles.data?.find((p) => p.id === m.user_id) }));
  const units = me.units;
  const place = (g: GrantRow) => sectors.find((s) => s.id === g.sector_id)?.name ?? arks.find((a) => a.id === g.ark_id)?.name ?? (units.length > 1 ? units.find((u) => u.id === g.unit_id)?.name : undefined);
  const label = (g: GrantRow) => [g.is_helper ? "Auxiliar" : levelLabel(g), place(g)].filter(Boolean).join(": ");
  return (
    <>
      <PageHeader title="Usuários" description="Quem entra no sistema e o que cada um pode ver. Para promover ou trocar alguém de função, use Mudar nível. Se alguém perder o celular ou a senha, use Recriar entrada." />
      <Card title="Novo usuário"><NewAccessForm units={units} sectors={sectors} arks={arks} entryUrl={env.churchUrl()} sector={sectors.find((s) => s.slug === setor)?.id} ark={arks.find((a) => a.slug === arca)?.id} helper={auxiliar === "1"} /></Card>
      <Card title="Pastores, líderes e auxiliares">
        {leaders.length ? (
          <ul className="divide-y divide-line">
            {leaders.map((g) => (
              <li key={g.id} className="flex flex-wrap items-center gap-x-4 gap-y-1 py-3 first:pt-0 last:pb-0">
                <div className="min-w-0 flex-1 basis-52">
                  <p className="truncate font-medium">{g.person?.full_name}</p>
                  <p className="truncate text-xs text-muted">{g.person?.email}</p>
                </div>
                <Badge tone="info">{label(g)}</Badge>
                {g.user_id !== me.userId && <ChangeLevelForm key={`${g.level}${g.pastor_rank}${g.unit_id}${g.sector_id}${g.ark_id}${g.is_helper}`} id={g.id} user={g.user_id} grant={g.id} name={g.person?.full_name ?? "esta pessoa"} current={label(g)} level={g.pastor_rank ? `pastor_${g.pastor_rank}` : g.level} unit={g.unit_id ?? undefined} units={units} sector={g.sector_id ?? undefined} ark={g.ark_id ?? undefined} helper={g.is_helper} sectors={sectors} arks={arks} />}
                {g.user_id !== me.userId && <ResetAccessForm user={g.user_id} name={g.person?.full_name ?? "esta pessoa"} entryUrl={env.churchUrl()} />}
                {g.is_helper && <MakeLeaderForm id={g.id} name={g.person?.full_name ?? "Esta pessoa"} />}
                <RevokeAccessForm id={g.id} name={g.person?.full_name ?? "esta pessoa"} />
              </li>
            ))}
          </ul>
        ) : (
          <p className="text-sm text-muted">Nenhum líder com acesso ainda.</p>
        )}
      </Card>
      <Card title="Administração e financeiro" actions={<Link href="/financeiro/configuracoes" className="text-sm font-medium text-brand underline">Retirar acesso</Link>}>
        <ul className="divide-y divide-line">
          {finance.map((m) => (
            <li key={m.id} className="flex flex-wrap items-center gap-x-4 gap-y-1 py-3 first:pt-0 last:pb-0">
              <div className="min-w-0 flex-1 basis-52">
                <p className="truncate font-medium">{m.profile?.full_name || m.profile?.email}</p>
                <p className="truncate text-xs text-muted">{m.profile?.email}</p>
              </div>
              <Badge tone={m.role === "admin" ? "info" : "neutral"}>{ROLE_LABEL[m.role]}</Badge>
              {m.userId !== me.userId && <ChangeLevelForm key={m.role} id={m.id} user={m.userId} name={m.profile?.full_name || m.profile?.email || "esta pessoa"} current={ROLE_LABEL[m.role]} level={m.role} units={units} sectors={sectors} arks={arks} />}
              {m.userId !== me.userId && <ResetAccessForm user={m.userId} name={m.profile?.full_name || m.profile?.email || "esta pessoa"} entryUrl={env.churchUrl()} />}
            </li>
          ))}
          {(invites.data ?? []).map((i) => (
            <li key={i.id} className="flex flex-wrap items-center gap-x-4 gap-y-1 py-3 last:pb-0">
              <div className="min-w-0 flex-1 basis-52">
                <p className="truncate font-medium">{i.email}</p>
                <p className="text-xs text-muted">Ainda não entrou pela primeira vez</p>
              </div>
              <Badge>{ROLE_LABEL[i.role as Role]}</Badge>
              <ChangeLevelForm key={i.role} id={i.id} email={i.email} name={i.email} current={ROLE_LABEL[i.role as Role]} level={i.role} units={units} sectors={sectors} arks={arks} />
            </li>
          ))}
        </ul>
      </Card>
    </>
  );
}
