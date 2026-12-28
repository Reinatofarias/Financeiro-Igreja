import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { getChurch } from "@/lib/auth/church";
import { createClient } from "@/lib/supabase/server";
import { AuthCard } from "@/components/auth-card";
import { MfaEnroll, MfaVerify } from "./mfa-forms";
import { signOut } from "@/app/auth-actions";

export const metadata: Metadata = { title: "Verificação em duas etapas" };

export default async function MfaPage() {
  const supabase = await createClient();
  const { data } = await supabase.auth.getClaims();
  if (!data?.claims) redirect("/360/login");
  // Login criado pelo administrador com senha provisória: a pessoa cria a própria senha antes de tudo.
  if (data.claims.user_metadata?.must_change_password) redirect("/360/redefinir-senha");
  const church = await getChurch();
  if (!church) redirect("/360/inicio");
  if (data.claims.aal === "aal2") redirect("/360/painel");

  const { data: factors } = await supabase.auth.mfa.listFactors();
  const verified = (factors?.totp ?? []).find((f) => f.status === "verified");

  if (!verified && !church.org.require_mfa) redirect("/360/painel");

  return (
    <AuthCard
      title="Verificação em duas etapas"
      subtitle={
        verified
          ? "Digite o código de 6 números do seu aplicativo autenticador."
          : "Falta só este passo. Instale no celular um aplicativo autenticador, como o Google Authenticator ou o Microsoft Authenticator. A cada entrada, ele mostra um código que só você tem, e isso protege os dados da igreja."
      }
    >
      {verified ? <MfaVerify factorId={verified.id} /> : <MfaEnroll />}
      <form action={signOut} className="mt-4 text-center">
        <button className="text-sm text-muted underline">Sair</button>
      </form>
    </AuthCard>
  );
}
