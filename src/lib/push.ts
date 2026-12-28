import "server-only";
import { generateVAPIDKeys, sendNotification } from "web-push";
import { createAdminClient } from "@/lib/supabase/admin";

const SUBJECT = "https://comunidadeproclamai.com.br";

export type Device = { endpoint: string; p256dh: string; auth: string };
export type PushMessage = { title: string; body: string; url: string };
type KeyPair = { public_key: string; private_key: string };

/** Chaves que assinam os avisos. Nascem no primeiro uso e ficam no banco, onde só o servidor lê. */
async function keyPair(): Promise<KeyPair> {
  const admin = createAdminClient();
  const saved = await admin.rpc("push_key_pair");
  if (saved.error) throw new Error(`chaves de aviso: ${saved.error.code}`);
  if (saved.data[0]) return saved.data[0];
  const fresh = generateVAPIDKeys();
  const { data, error } = await admin.rpc("push_key_pair", { p_public: fresh.publicKey, p_private: fresh.privateKey });
  if (error) throw new Error(`chaves de aviso: ${error.code}`);
  return data[0]; // se duas chamadas criarem juntas, vale a que chegou primeiro
}

export async function pushPublicKey(): Promise<string> {
  return (await keyPair()).public_key;
}

/** Manda os avisos e esquece os celulares que desinstalaram o aplicativo. Devolve quantos foram aceitos. */
export async function sendPush(items: { device: Device; message: PushMessage }[], ttl = 12 * 3600): Promise<number> {
  if (!items.length) return 0;
  const keys = await keyPair();
  const vapidDetails = { subject: SUBJECT, publicKey: keys.public_key, privateKey: keys.private_key };
  const results = await Promise.all(
    items.map(async ({ device, message }) => {
      try {
        await sendNotification({ endpoint: device.endpoint, keys: { p256dh: device.p256dh, auth: device.auth } }, JSON.stringify(message), {
          vapidDetails, TTL: ttl, urgency: "high", timeout: 10_000,
        });
        return true;
      } catch (e) {
        const status = (e as { statusCode?: number }).statusCode;
        if (status === 404 || status === 410) await createAdminClient().rpc("drop_push_device", { p_endpoint: device.endpoint });
        else console.error(JSON.stringify({ level: "error", event: "push_failed", host: new URL(device.endpoint).host, status: status ?? "sem resposta" }));
        return false;
      }
    }),
  );
  return results.filter(Boolean).length;
}

export async function sendPushToUser(user: string, message: PushMessage): Promise<number> {
  const { data, error } = await createAdminClient().rpc("push_devices_of", { p_user: user });
  if (error) throw new Error(`celulares: ${error.code}`);
  return sendPush((data as Device[]).map((device) => ({ device, message })));
}
