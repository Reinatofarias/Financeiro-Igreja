import "server-only";
import { familyNotice, type FamilyMoment } from "@/lib/kids";
import { sendPush, type Device } from "@/lib/push";
import { createAdminClient } from "@/lib/supabase/admin";

/** Avisa os celulares da família. Chame só depois que o banco confirmou que quem pediu cuida do Kids. */
export async function tellFamily(checkin: string, moment: FamilyMoment): Promise<number> {
  try {
    const { data, error } = await createAdminClient().rpc("kid_devices_of", { p_checkin: checkin });
    if (error) throw new Error(error.code);
    const rows = data as (Device & { family: string; number: number | null })[];
    // Depois de quinze minutos o aviso já não ajuda.
    return await sendPush(rows.map(({ endpoint, p256dh, auth, family, number }) => ({ device: { endpoint, p256dh, auth }, message: familyNotice(moment, number, family) })), 900);
  } catch (e) {
    console.error("kids: aviso não enviado", (e as Error).message);
    return 0;
  }
}
