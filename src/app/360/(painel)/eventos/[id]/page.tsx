import { notFound } from "next/navigation";
import { z } from "zod";
import { getEvent, listRegistrations } from "../data";
import { DoorList, DownloadList, StatusForms } from "../forms";
import { Badge, buttonStyles, ButtonLink, Card, PageHeader, Stat } from "@/components/ui";
import { requireChurch } from "@/lib/auth/church";
import { env } from "@/lib/env";
import { shareText, whenLabel } from "@/lib/events";

export const metadata = { title: "Evento" };

export default async function EventoPage({ params }: { params: Promise<{ id: string }> }) {
  const me = await requireChurch();
  if (!me.ready) return null;
  const { id } = await params;
  const event = z.uuid().safeParse(id).success ? await getEvent(id) : null;
  if (!event) notFound();
  const registrations = await listRegistrations(id);
  const sum = (list: typeof registrations) => list.reduce((n, r) => n + r.people, 0);
  const [people, arrived] = [sum(registrations), sum(registrations.filter((r) => r.checked_in_at))];
  const url = `${env.churchUrl()}/evento/${event.slug}`;
  const live = event.status === "publicado";
  return (
    <>
      <PageHeader
        title={event.title}
        description={<span className="inline-block first-letter:uppercase">{whenLabel(event.starts_at, event.ends_at, me.org.timezone)}{event.location && `. ${event.location}`}</span>}
        actions={<>
          {live && <a href={`https://wa.me/?text=${encodeURIComponent(shareText(event, url, me.org.timezone))}`} target="_blank" rel="noreferrer" className={buttonStyles.primary}>Divulgar no WhatsApp</a>}
          {me.oversees && <ButtonLink href={`/360/eventos/${id}/editar`} variant="secondary">Editar</ButtonLink>}
        </>}
      />
      <Card>
        <div className="space-y-4">
          <p className="flex flex-wrap items-center gap-2 text-sm text-muted">
            {live ? <Badge tone="good">No site</Badge> : event.status === "cancelado" ? <Badge tone="bad">Cancelado</Badge> : <Badge tone="warn">Fora do site</Badge>}
            {live ? <a href={url} target="_blank" rel="noreferrer" className="break-all text-brand underline">{url.replace(/^https?:\/\//, "")}</a>
              : event.status === "cancelado" ? registrations.length > 0 && "Avise quem se inscreveu pelos botões do WhatsApp abaixo."
              : "Confira os dados e publique para abrir as inscrições."}
          </p>
          {me.oversees && <StatusForms id={id} status={event.status} people={people} />}
        </div>
      </Card>
      {(event.registration || registrations.length > 0) && (
        <>
          <div className="grid grid-cols-2 gap-3">
            <Stat label="Inscritos" value={people} help={event.capacity ? `de ${event.capacity} vagas` : "sem limite de vagas"} />
            <Stat label="Já chegaram" value={arrived} help={people ? (people > arrived ? `faltam ${people - arrived}` : "todos chegaram") : undefined} />
          </div>
          {registrations.length > 0 ? (
            <Card title="Lista da porta" actions={me.oversees && <DownloadList registrations={registrations} file={event.slug} timeZone={me.org.timezone} />}>
              {live && <p className="mb-4 text-sm text-muted">Aponte a câmera do celular para o QR code do ingresso, ou procure pelo nome. Para usar a câmera, entre no sistema antes pelo navegador do celular.</p>}
              <DoorList registrations={registrations} title={event.title} from={me.name} status={event.status} manages={me.oversees} />
            </Card>
          ) : (
            live && <p className="text-sm text-muted">Ninguém se inscreveu ainda. Divulgue o link no grupo da igreja.</p>
          )}
        </>
      )}
    </>
  );
}
