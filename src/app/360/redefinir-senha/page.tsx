import type { Metadata } from "next";
import { AuthCard } from "@/components/auth-card";
import { passwordNeedsCode } from "@/lib/auth/password-code";
import { createClient } from "@/lib/supabase/server";
import { ResetPasswordForm } from "./reset-form";

export const metadata: Metadata = { title: "Criar senha" };

export default async function ResetPasswordPage() {
  const needsCode = await passwordNeedsCode(await createClient());
  return (
    <AuthCard title="Criar senha" subtitle="Use pelo menos 10 caracteres. Uma frase longa é mais segura e fácil de lembrar.">
      <ResetPasswordForm needsCode={needsCode} />
    </AuthCard>
  );
}
