import type { Metadata } from "next";
import Link from "next/link";
import { redirect } from "next/navigation";
import { AuthCard } from "@/components/auth-card";
import { Reminders } from "@/components/reminders";
import { buttonStyles } from "@/components/ui";
import { getChurch } from "@/lib/auth/church";
import { getClaims } from "@/lib/auth/context";
import { createClient } from "@/lib/supabase/server";
import { TwoSteps } from "./two-steps";

export const metadata: Metadata = { title: "Minha conta" };

export default async function AccountPage() {
  const claims = await getClaims();
  if (!claims) redirect("/360/login");
  if (claims.user_metadata?.must_change_password) redirect("/360/redefinir-senha");
  const church = await getChurch();
  if (!church) redirect("/360/inicio");
  if (church.needsMfa) redirect("/360/mfa");
  const supabase = await createClient();
  const { data: factors } = await supabase.auth.mfa.listFactors();
  const active = (factors?.totp.length ?? 0) > 0;
  return (
    <AuthCard title="Minha conta" subtitle={<>{church.name}<br />{String(claims.email ?? "")}</>}>
      <div className="space-y-6">
        <section className="space-y-3">
          <h2 className="font-medium">Senha</h2>
          <Link href="/360/redefinir-senha" className={buttonStyles.secondary}>Trocar senha</Link>
        </section>
        {church.grants.some((g) => g.ark_id) && (
          <section className="space-y-3 border-t border-line pt-5">
            <h2 className="font-medium">Lembretes da arca no celular</h2>
            <Reminders />
          </section>
        )}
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
