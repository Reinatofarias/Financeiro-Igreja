import "server-only";
import { cache } from "react";
import { NO_CHURCH, type Church } from "@/lib/church";
import { createAdminClient } from "@/lib/supabase/admin";

/** A igreja desta instalação, também para páginas sem login. Uma ida ao banco por requisição. */
export const getChurchInfo = cache(async (): Promise<Church> => {
  const { data, error } = await createAdminClient().from("organizations").select("name, timezone, phone, address, brand_color, logo_path, messages").order("created_at").limit(1).maybeSingle();
  if (error) console.error("consulta da igreja falhou", error.code);
  if (!data) return NO_CHURCH;
  // O fim do caminho muda a cada envio: o navegador guarda a imagem e troca quando o logo muda.
  const logo = data.logo_path ? `/360/api/logo?v=${encodeURIComponent((data.logo_path as string).split("/").pop()!)}` : null;
  return { name: data.name, timezone: data.timezone, phone: data.phone, address: data.address, color: data.brand_color, logo, messages: (data.messages ?? {}) as Record<string, string> };
});

/** Título das páginas sem login: "Ingresso | Nome da igreja". */
export const churchTitle = async (page: string) => ({ absolute: `${page} | ${(await getChurchInfo()).name}` });
