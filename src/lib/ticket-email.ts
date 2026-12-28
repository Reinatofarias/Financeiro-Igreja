import type { Church } from "./church.ts";
import { whenLabel, type PublicEvent } from "./events.ts";

const esc = (s: string) => s.replace(/[&<>"']/g, (c) => `&#${c.charCodeAt(0)};`);

export type TicketList = { event: PublicEvent; emailed: boolean; tickets: { id: string; token: string; name: string; people: number; arrived: boolean }[] };

/** O e-mail com os ingressos. As imagens `qr-0`, `qr-1`... vão anexadas, na mesma ordem dos ingressos. */
export function ticketEmail({ event, tickets }: TicketList, group: string, base: string, church: Pick<Church, "name" | "color" | "logo">): { subject: string; html: string; text: string } {
  const when = whenLabel(event.starts_at, event.ends_at);
  const color = church.color ?? "#7a0c12";
  const linkColor = church.color ?? "#8f141b";
  const logo = church.logo ? `${base.replace(/\/360$/, "")}${church.logo}` : `${base}/brand/email-simbolo.png`;
  const many = tickets.length > 1;
  const link = (token: string) => `${base}/ingresso/${token}`;
  const intro = many ? "Mostre o código de cada pessoa na entrada." : "Mostre este código na entrada.";
  const cards = tickets.map((t, i) => `
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="margin:0 0 16px;border:1px solid #e7dedd;border-radius:12px"><tr><td align="center" style="padding:20px">
<img src="cid:qr-${i}" width="220" height="220" alt="QR code do ingresso de ${esc(t.name)}" style="display:block;width:220px;height:220px">
<p style="margin:12px 0 4px;font-size:18px;font-weight:bold;color:#2a1012">${esc(t.name)}</p>
<a href="${link(t.token)}" style="font-size:14px;color:${linkColor}">Abrir este ingresso</a>
</td></tr></table>`).join("");
  return {
    subject: `${many ? "Seus ingressos" : "Seu ingresso"}: ${event.title}`,
    text: [`Inscrição confirmada: ${event.title}`, when, event.location, intro, ...tickets.map((t) => `${t.name}: ${link(t.token)}`), church.name].filter(Boolean).join("\n\n"),
    html: `<!doctype html><html lang="pt-BR"><body style="margin:0;background:#f6f1f0;font-family:Arial,Helvetica,sans-serif;color:#2a1012">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td align="center" style="padding:24px 12px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:520px;background:#ffffff;border-radius:16px;overflow:hidden">
<tr><td align="center" style="background:${color};padding:24px"><img src="${logo}" alt="" height="56" style="display:block;height:56px;width:auto${church.logo ? ";background:#ffffff;border-radius:8px;padding:6px" : ""}"><p style="margin:10px 0 0;font-size:18px;font-weight:bold;color:#ffffff">${esc(church.name)}</p></td></tr>
<tr><td style="padding:28px 24px">
<p style="margin:0 0 4px;font-size:14px;color:#75605f">Inscrição confirmada</p>
<h1 style="margin:0 0 8px;font-size:24px;line-height:1.25">${esc(event.title)}</h1>
<p style="margin:0 0 4px;font-size:15px">${esc(when.charAt(0).toUpperCase() + when.slice(1))}</p>
${event.location ? `<p style="margin:0;font-size:15px">${esc(event.location)}</p>` : ""}
<p style="margin:20px 0 16px;font-size:15px">${intro} Se a imagem não abrir, use o link do ingresso.</p>
${cards}
<p style="margin:8px 0 0;font-size:13px;line-height:1.5;color:#75605f">Não vai mais poder ir? <a href="${link(group)}" style="color:${linkColor}">Abra a sua inscrição</a> e cancele, para liberar a vaga. Se você não fez esta inscrição, ignore este e-mail.</p>
</td></tr></table>
</td></tr></table></body></html>`,
  };
}
