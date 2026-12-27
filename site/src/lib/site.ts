const producao = process.env.VERCEL_PROJECT_PRODUCTION_URL;
export const SITE_URL = (process.env.NEXT_PUBLIC_SITE_URL || (producao ? `https://${producao}` : "http://localhost:3001")).replace(/\/+$/, "");
