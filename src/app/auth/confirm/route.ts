import type { EmailOtpType } from "@supabase/supabase-js";
import { NextResponse, type NextRequest } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { withBase } from "@/lib/base-path";

// Recebe o link do e-mail (convite, recuperação de senha, confirmação) e cria a sessão.
// Os modelos de e-mail do Supabase devem apontar para:
//   {{ .SiteURL }}/auth/confirm?token_hash={{ .TokenHash }}&type=<invite|recovery|email>&next=/redefinir-senha
export async function GET(request: NextRequest) {
  const { searchParams } = new URL(request.url);
  const tokenHash = searchParams.get("token_hash");
  const code = searchParams.get("code");
  const type = searchParams.get("type") as EmailOtpType | null;
  const nextParam = searchParams.get("next") ?? "/";
  const next = nextParam.startsWith("/") && !nextParam.startsWith("//") ? nextParam : "/";

  const supabase = await createClient();
  let ok = false;
  if (tokenHash && type) {
    ok = !(await supabase.auth.verifyOtp({ type, token_hash: tokenHash })).error;
  } else if (code) {
    ok = !(await supabase.auth.exchangeCodeForSession(code)).error;
  }
  // Location relativo: atrás do site da igreja, a origem vista aqui não é a do navegador.
  return new NextResponse(null, { status: 307, headers: { Location: withBase(ok ? next : "/login?erro=link") } });
}
