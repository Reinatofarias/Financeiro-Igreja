import { createServerClient } from "@supabase/ssr";
import { NextResponse, type NextRequest } from "next/server";

// /api/cron confere o CRON_SECRET na própria rota.
// /360/escala/ é o link que a pessoa escalada recebe no WhatsApp e responde sem login.
// /360/cadastro é a página do QR code, que o visitante preenche sem login.
// /360/evento/ (inscrição), /360/ingresso/ (QR code do ingresso) e /360/api/eventos (agenda do site) também são públicos.
// /360/curso/ (inscrição e aulas abertas), /360/formacao/ (inscrição), /360/aluno/ (portal, com link pessoal) e /360/api/cursos (Ensinai no site), idem.
// /360/familia/ (pais acompanham o Kids, com link pessoal) e /360/telao/ (números chamados), idem.
// /360/avisos.js roda no celular para mostrar os lembretes, mesmo com o aplicativo fechado.
// O manifesto precisa abrir sem login para o iPhone/Android instalar o app com o ícone.
const PUBLIC_PATHS = ["/360/login", "/360/auth", "/360/esqueci-senha", "/360/manifest.webmanifest", "/360/escala/", "/360/cadastro", "/360/evento/", "/360/ingresso/", "/360/api/eventos", "/360/api/logo", "/360/curso/", "/360/formacao/", "/360/aluno/", "/360/api/cursos", "/360/familia/", "/360/telao/", "/360/avisos.js", "/360/api/cron/", "/financeiro/api/cron/"];

// Renova a sessão do Supabase a cada requisição e manda para o login quem não está autenticado.
// A autorização de verdade acontece no banco (RLS) e nas páginas; isto é só a porta de entrada.
export async function proxy(request: NextRequest) {
  let response = NextResponse.next({ request });
  const supabase = createServerClient(
    process.env.NEXT_PUBLIC_SUPABASE_URL!,
    process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY!,
    {
      cookies: {
        getAll() {
          return request.cookies.getAll();
        },
        setAll(cookiesToSet) {
          cookiesToSet.forEach(({ name, value }) => request.cookies.set(name, value));
          response = NextResponse.next({ request });
          cookiesToSet.forEach(({ name, value, options }) => response.cookies.set(name, value, options));
        },
      },
    },
  );

  const { data } = await supabase.auth.getClaims();
  const isPublic = PUBLIC_PATHS.some((p) => request.nextUrl.pathname.startsWith(p));
  if (!data?.claims && !isPublic) {
    const url = request.nextUrl.clone();
    url.pathname = "/360/login";
    url.search = "";
    return NextResponse.redirect(url);
  }
  response.headers.set("Cache-Control", "private, no-store");
  return response;
}

export const config = {
  matcher: ["/((?!360-static|_next/static|_next/image|favicon.ico|.*\\.(?:svg|png|jpg|jpeg|gif|webp|ico)$).*)"],
};
