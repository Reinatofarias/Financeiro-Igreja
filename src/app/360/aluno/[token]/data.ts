import "server-only";
import type { Metadata } from "next";
import { cache } from "react";
import { z } from "zod";
import { churchTitle } from "@/lib/church-server";
import type { Portal } from "@/lib/courses";
import { createAdminClient } from "@/lib/supabase/admin";

export const getPortal = cache(async (token: string): Promise<Portal | null> => {
  if (!z.uuid().safeParse(token).success) return null;
  const { data, error } = await createAdminClient().rpc("student_portal", { p_token: token });
  if (error) console.error("portal do aluno indisponível", error.code);
  return data as Portal | null;
});

// Nada pessoal no título, que aparece na prévia da conversa.
export const privateMetadata = async (): Promise<Metadata> => ({
  title: await churchTitle("Portal do aluno"),
  description: "Suas aulas e notas no Ensinai.",
  robots: { index: false, follow: false },
  referrer: "no-referrer",
});
