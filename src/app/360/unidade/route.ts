import { cookies } from "next/headers";
import { redirect } from "next/navigation";
import { UNIT_COOKIE } from "@/lib/supabase/server";

/** A unidade guardada neste aparelho não vale mais para quem entrou: esquece a escolha e volta ao início. */
export async function GET() {
  (await cookies()).delete(UNIT_COOKIE);
  redirect("/360/painel");
}
