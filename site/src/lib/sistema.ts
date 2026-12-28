/** Onde responde o sistema (Proclamai360 e financeiro), que é outro projeto na Vercel. */
export const SISTEMA = (process.env.FINANCE_URL || "https://proclamaifinance.vercel.app").replace(/\/+$/, "");
