import "server-only";
import { getChurchInfo } from "@/lib/church-server";
import { env } from "@/lib/env";
import { qrPng } from "@/lib/qr-png";
import { createAdminClient } from "@/lib/supabase/admin";
import { ticketEmail, type TicketList } from "@/lib/ticket-email";

type Mail = { from: string; to: string; subject: string; html: string; text: string; attachments?: { filename: string; content: string; content_id: string }[] };

/** Sem a chave do Resend no servidor, o sistema segue funcionando e só não manda e-mail. */
export const mailReady = () => !!process.env.RESEND_API_KEY;

async function sendMail(mail: Mail): Promise<boolean> {
  const key = process.env.RESEND_API_KEY;
  if (!key) return false;
  try {
    const r = await fetch(process.env.RESEND_API_URL ?? "https://api.resend.com/emails", {
      method: "POST",
      headers: { authorization: `Bearer ${key}`, "content-type": "application/json" },
      body: JSON.stringify({ ...mail, from: `${mail.from.replace(/["<>\r\n]/g, "")} <${env.mailFrom()}>`, to: [mail.to] }),
      signal: AbortSignal.timeout(8000),
    });
    if (!r.ok) {
      // Só o nome do erro (ex.: invalid_from_address): a mensagem do Resend pode trazer o e-mail da pessoa.
      const { name } = (await r.json().catch(() => ({}))) as { name?: string };
      console.error(JSON.stringify({ level: "error", event: "mail_failed", status: r.status, reason: name }));
    }
    return r.ok;
  } catch (e) {
    console.error(JSON.stringify({ level: "error", event: "mail_failed", reason: (e as Error).name }));
    return false;
  }
}

/** Manda os ingressos de uma inscrição para o e-mail informado nela. */
export async function sendTickets(group: string): Promise<boolean> {
  if (!mailReady()) return false;
  const admin = createAdminClient();
  const [{ data: to }, { data }] = await Promise.all([admin.rpc("tickets_email", { p_group: group }), admin.rpc("event_tickets", { p_token: group })]);
  if (!to || !data) return false;
  const base = env.churchUrl();
  const church = await getChurchInfo();
  const list = data as TicketList;
  const sent = await sendMail({
    from: church.name,
    to: to as string,
    ...ticketEmail(list, group, base, church),
    attachments: list.tickets.map((t, i) => ({ filename: `ingresso-${i + 1}.png`, content: qrPng(`${base}/ingresso/${t.token}`).toString("base64"), content_id: `qr-${i}` })),
  });
  if (sent) await admin.rpc("mark_tickets_emailed", { p_group: group });
  return sent;
}
