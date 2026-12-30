import type { Voice } from "./messages.ts";

/** A identidade da igreja nas páginas, nos e-mails e nas mensagens. Vem das Configurações. */
export type Church = Voice & { timezone: string; phone: string | null; address: string | null; color: string | null; logo: string | null };
/** Usada enquanto a igreja não foi criada, ou se o banco não responder. */
export const NO_CHURCH: Church = { timezone: "America/Sao_Paulo", name: "Igreja", messages: {}, phone: null, address: null, color: null, logo: null };

const channel = (hex: string, i: number) => {
  const c = parseInt(hex.slice(i, i + 2), 16) / 255;
  return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
};
/** O texto branco dos botões precisa de contraste de 4,5 para 1. */
export const readableUnderWhite = (hex: string) => 1.05 / (0.2126 * channel(hex, 1) + 0.7152 * channel(hex, 3) + 0.0722 * channel(hex, 5) + 0.05) >= 4.5;

/** As cores do sistema a partir de uma só. Sem cor escolhida, vale o padrão do globals.css. */
export const brandStyle = (color: string | null): Record<string, string> | undefined =>
  color && /^#[0-9a-f]{6}$/.test(color)
    ? {
        "--brand": color,
        "--brand-soft": `color-mix(in srgb, ${color} 8%, white)`,
        "--brand-deep": `color-mix(in srgb, ${color} 62%, black)`,
        "--glow": `color-mix(in srgb, ${color} 85%, white)`,
        "--glow-mid": color,
      }
    : undefined;
