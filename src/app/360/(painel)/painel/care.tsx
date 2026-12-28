import { getChurchInfo } from "@/lib/church-server";
import Link from "next/link";
import { listArkPeople, listMeetings } from "../arcas/data";
import type { Ark, Leader } from "../data";
import { listJourneys, managesVisitors } from "../visitantes/data";
import { Badge, buttonStyles, ButtonLink, Card, Notice } from "@/components/ui";
import { absenceStreaks, arkAlerts, missedMessage, type AttendanceRow } from "@/lib/arks";
import type { ChurchContext } from "@/lib/auth/church";
import { addDays, todayIn } from "@/lib/dates";
import { whatsappUrl } from "@/lib/phone";
import { createClient } from "@/lib/supabase/server";

const SHOWN = 8;

/** Para pastores e supervisores: quem e o que precisa de cuidado agora, em todas as arcas. */
export async function Care({ me, arks, leaders, prayers }: { me: ChurchContext; arks: Ark[]; leaders: Leader[]; prayers: Map<string, number> }) {
  const today = todayIn(me.org.timezone);
  const voice = await getChurchInfo();
  const [meetings, manager, journeys] = await Promise.all([listMeetings(me.org.id, addDays(today, -180)), managesVisitors(me), listJourneys(me.org.id)]);
  if (!meetings) return <Notice>Não foi possível carregar o cuidado das arcas agora. Tente de novo em instantes.</Notice>;
  const supabase = await createClient();
  const rows = await Promise.all(
    arks.map(async (ark) => {
      const recent = meetings.filter((m) => m.ark_id === ark.id).slice(0, 8);
      const [people, { data }] = await Promise.all([
        listArkPeople(ark.id),
        recent.length ? supabase.from("ark_attendance").select("meeting_id, person_id, present").in("meeting_id", recent.map((m) => m.id)) : { data: [] },
      ]);
      const streaks = absenceStreaks(recent.map((m) => m.id), (data ?? []) as AttendanceRow[]);
      const missing = people.filter((p) => p.is_active && p.kind !== "visitante" && (streaks.get(p.id) ?? 0) >= 2).map((p) => ({ ...p, ark: ark.name, times: streaks.get(p.id)! }));
      const leader = leaders.some((l) => l.ark_id === ark.id && !l.is_helper);
      return { ark, missing, alerts: arkAlerts({ today, last: recent[0]?.on_date, leader, missing: missing.length, prayers: prayers.get(ark.id) ?? 0 }) };
    }),
  );
  const missing = rows.flatMap((r) => r.missing).sort((a, b) => b.times - a.times);
  const attention = rows.filter((r) => r.alerts.length);
  const late = (journeys ?? []).filter((j) => j.due_on && j.due_on < today).length;
  const alone = (journeys ?? []).filter((j) => !j.owner_id).length;
  return (
    <section className="space-y-5" aria-label="Cuidado">
      {manager && late + alone > 0 && (
        <Card title="Visitantes esperando" actions={<ButtonLink href="/360/visitantes" variant="secondary">Ver visitantes</ButtonLink>}>
          <p className="flex flex-wrap gap-2">
            {late > 0 && <Badge tone="bad">{late === 1 ? "1 contato atrasado" : `${late} contatos atrasados`}</Badge>}
            {alone > 0 && <Badge tone="warn">{alone === 1 ? "1 sem responsável" : `${alone} sem responsável`}</Badge>}
          </p>
        </Card>
      )}
      {missing.length > 0 && (
        <Card title="Quem está faltando nas arcas">
          <ul className="-my-2 divide-y divide-line">
            {missing.slice(0, SHOWN).map((p) => (
              <li key={`${p.ark}-${p.id}`} className="flex items-center gap-3 py-2.5">
                <div className="min-w-0 flex-1">
                  <Link href={`/360/pessoas/${p.id}`} className="-my-2 block truncate py-2 font-medium hover:text-brand hover:underline">{p.full_name}</Link>
                  <p className="text-xs text-muted">{p.ark}: faltou aos últimos {p.times} encontros{!p.phone && ", sem WhatsApp no cadastro"}</p>
                </div>
                {p.phone && <a href={whatsappUrl(p.phone, missedMessage(voice, p.full_name, p.ark))} target="_blank" rel="noreferrer" aria-label={`Mandar mensagem para ${p.full_name}`} className={buttonStyles.secondary}>Mandar mensagem</a>}
              </li>
            ))}
          </ul>
          {missing.length > SHOWN && <p className="mt-3 text-sm text-muted">E mais {missing.length - SHOWN}. Abra cada arca para ver todos.</p>}
        </Card>
      )}
      {attention.length > 0 && (
        <Card title="Como estão as arcas">
          <ul className="-my-2 divide-y divide-line">
            {attention.map(({ ark, alerts }) => (
              <li key={ark.id} className="flex flex-wrap items-center gap-x-3 gap-y-1.5 py-2.5">
                <Link href={`/360/arcas/${ark.slug}`} className="flex min-w-0 flex-1 basis-40 items-center gap-2 font-medium hover:text-brand hover:underline">
                  <span aria-hidden className="h-2.5 w-2.5 shrink-0 rounded-full" style={{ background: ark.color }} />
                  {ark.name}
                </Link>
                <span className="flex flex-wrap gap-1.5">{alerts.map((a) => <Badge key={a.text} tone={a.urgent ? "warn" : "info"}>{a.text}</Badge>)}</span>
              </li>
            ))}
          </ul>
        </Card>
      )}
    </section>
  );
}
