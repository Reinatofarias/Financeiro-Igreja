import type { MetadataRoute } from "next";
import { MENU, MENU_IGREJA } from "@/lib/conteudo";
import { SITE_URL } from "@/lib/site";
export default function sitemap(): MetadataRoute.Sitemap {
  return ["", ...[...MENU_IGREJA, ...MENU].map((m) => m.href), "/portal"].map((c) => ({ url: `${SITE_URL}${c}` }));
}
