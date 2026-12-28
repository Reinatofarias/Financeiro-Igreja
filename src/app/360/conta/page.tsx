import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { AuthCard } from "@/components/auth-card";
import { InstallApp } from "@/components/install-tip";
import { Reminders } from "@/components/reminders";
import { buttonStyles } from "@/components/ui";
import { getChurch, LEVEL_LABEL, type GrantLevel } from "@/lib/auth/church";
import { getClaims, ROLE_LABEL } from "@/lib/auth/context";
import { createClient } from "@/lib/supabase/server";
import { MyData, type MyPerson } from "./my-data";
import { TwoSteps } from "./two-steps";

export const metadata: Metadata = { title: "Minha conta" };

type MyGrant = { level: GrantLevel; is_helper: boolean; sector: { name: string } | null; ark: { name: string } | null };
const KIND: Record<string, string> = { membro: "Membro", congregado: "Congregado", visitante: "Visitante" };

export default async function AccountPage() {
  const claims = await getClaims();
  if (!claims) redirect("/360/login");
  if (claims.user_metadata?.must_change_password) redirect("/360/redefinir-senha");
  const church = await getChurch();
  if (!church) redirect("/360/inicio");
  if (church.needsMfa) redirect("/360/mfa");
  const supabase = await createClient();
  const [{ data: factors }, { data: person, error }, { data: grants }] = await Promise.all([
    supabase.auth.mfa.listFactors(),
    supabase.rpc("my_person", { p_org: church.org.id }).maybeSingle(),
    supabase.from("access_grants").select("level, is_helper, sector:sectors(name), ark:arks(name)").eq("user_id", church.userId).is("revoked_at", null).order("created_at"),
  ]);
  if (error) console.error("dados da pessoa indisponíveis", error.code);
  const me = person as MyPerson | null;
  const email = String(claims.email ?? "");
  const roles = [
    ...(church.financeRole ? [ROLE_LABEL[church.financeRole]] : []),
    ...((grants ?? []) as unknown as MyGrant[]).map((g) => {
      const place = g.sector?.name ?? g.ark?.name;
      return `${g.is_helper ? "Auxiliar" : LEVEL_LABEL[g.level]}${place ? `: ${place}` : ""}`;
    }),
  ];
  const active = (factors?.totp.length ?? 0) > 0;
  return (
    <AuthCard title="Minha conta" subtitle={<>{church.name}<br />{email}</>}>
      <div className="space-y-6">
        {me && (
          <section className="space-y-3">
            <h2 className="font-medium">Meus dados</h2>
            <MyData person={me} email={email} />
          </section>
        )}
        <section className="space-y-2 border-t border-line pt-5">
          <h2 className="font-medium">Na igreja</h2>
          <ul className="space-y-1 text-sm text-muted">
            {me?.kind && <li>{KIND[me.kind]}</li>}
            {roles.map((r) => <li key={r}>{r}</li>)}
          </ul>
        </section>
        <section className="space-y-3 border-t border-line pt-5">
          <h2 className="font-medium">Senha</h2>
          <Link href="/360/redefinir-senha" className={buttonStyles.secondary}>Trocar senha</Link>
        </section>
        <section className="space-y-3 border-t border-line pt-5">
          <h2 className="font-medium">Lembretes neste aparelho</h2>
          <Reminders />
        </section>
        <section className="space-y-3 border-t border-line pt-5">
          <h2 className="font-medium">Aplicativo</h2>
          <InstallApp />
        </section>
        <section className="space-y-3 border-t border-line pt-5">
          <h2 className="font-medium">Verificação em duas etapas</h2>
          {/* A chave recomeça o bloco quando a situação muda, para não reabrir a ativação depois de desativar. */}
          <TwoSteps key={String(active)} active={active} required={church.financeRole === "admin"} />
        </section>
        <p className="border-t border-line pt-5 text-center">
          <Link href="/360/painel" className="text-sm font-medium text-brand underline">Voltar ao sistema</Link>
        </p>
      </div>
    </AuthCard>
  );
}
