import type { MetadataRoute } from "next";
import { MENU, MENU_IGREJA, MENU_PARTICIPE, VISITA } from "@/lib/conteudo";
import { SITE_URL } from "@/lib/site";
export default function sitemap(): MetadataRoute.Sitemap {
  return ["", ...[VISITA, ...MENU_IGREJA, ...MENU_PARTICIPE, ...MENU].map((m) => m.href)].map((c) => ({ url: `${SITE_URL}${c}` }));
}
