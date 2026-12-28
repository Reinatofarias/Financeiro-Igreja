import Link from "next/link";
import { listArkPeople, listMeetings } from "../arcas/data";
import type { Ark, Sector } from "../data";
import { listDutyRoles, type RosterSummary } from "../escalas/data";
import { Card } from "@/components/ui";
import type { ChurchContext } from "@/lib/auth/church";
import { addDays, todayIn } from "@/lib/dates";
import { nextSteps } from "@/lib/next-steps";
import { createClient } from "@/lib/supabase/server";

const SHOWN = 5;

/** Para quem lidera: uma lista curta do que fazer agora, cada linha com um toque só. */
export async function NextSteps({ me, arks, sectors, people, waiting, rosters }: { me: ChurchContext; arks: Ark[]; sectors: Sector[]; people: Map<string, number>; waiting: Map<string, number>; rosters: RosterSummary[] | null }) {
  const today = todayIn(me.org.timezone);
  const [mine, meetings, members, roles] = await Promise.all([
    (await createClient()).rpc("my_person", { p_org: me.org.id }).maybeSingle<{ phone: string | null }>(),
    arks.length ? listMeetings(me.org.id, addDays(today, -30)) : [],
    Promise.all(arks.map((a) => listArkPeople(a.id))),
    Promise.all(sectors.map((s) => listDutyRoles(s.id))),
  ]);
  // Sem conseguir ler, melhor não cobrar nada do que cobrar errado.
  if (mine.error || !meetings || !rosters) return null;
  const steps = nextSteps({
    today,
    phone: Boolean(mine.data?.phone),
    arks: arks.map((a, i) => {
      const active = members[i].filter((p) => p.is_active);
      return { ...a, people: active.length, visitors: active.filter((p) => p.kind === "visitante").length, last: meetings.find((m) => m.ark_id === a.id)?.on_date };
    }),
    sectors: sectors.map((s, i) => ({ ...s, people: people.get(s.id) ?? 0, waiting: waiting.get(s.id) ?? 0, roles: roles[i]?.filter((r) => r.is_active).length ?? 0, scheduled: rosters.some((r) => r.sector_id === s.id) })),
  });
  return (
    <Card title="O que fazer agora">
      {steps.length === 0 ? (
        <p className="text-sm text-muted">Tudo em dia. Obrigado por cuidar das pessoas.</p>
      ) : (
        <ul className="-my-2 divide-y divide-line">
          {steps.slice(0, SHOWN).map((s) => (
            <li key={s.href + s.text}>
              <Link href={s.href} className="flex min-h-11 items-center gap-3 py-3 hover:text-brand">
                <span className="min-w-0 flex-1 font-medium">{s.text}</span>
                <span className="shrink-0 text-sm font-semibold text-brand">{s.action}</span>
              </Link>
            </li>
          ))}
        </ul>
      )}
    </Card>
  );
}
