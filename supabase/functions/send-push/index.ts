// Supabase Edge Function "send-push": sends one queued notification to a person's devices.
//
// Needs one secret: VAPID_PRIVATE_KEY. Turn JWT verification OFF for this function.
// That is safe here: a caller can only name a queued message by its random id, and each
// message is claimed before sending, so it goes out once and nobody can write their own.
//
// The encryption follows the Web Push standards (RFC 8291 and RFC 8292) with no libraries.

const VAPID_PUBLIC_KEY = "BIAp_jpzEktjsNL1NRLLOkiO9icGHPCCLs_d3UM0bifjqUoH22gyGrf6_wHRdrTqInvK42QLPaQUkJXlL1EM_GU";
const VAPID_SUBJECT = "https://dawarriddhi081-collab.github.io/FanLoop/";

const text = new TextEncoder();

export function fromBase64Url(value: string): Uint8Array {
  const base64 = value.replace(/-/g, "+").replace(/_/g, "/") + "===".slice((value.length + 3) % 4);
  return Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
}

export function toBase64Url(bytes: Uint8Array): string {
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

function join(...parts: Uint8Array[]): Uint8Array {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let at = 0;
  for (const part of parts) {
    out.set(part, at);
    at += part.length;
  }
  return out;
}

async function hmac(key: Uint8Array, data: Uint8Array): Promise<Uint8Array> {
  const k = await crypto.subtle.importKey("raw", key, { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  return new Uint8Array(await crypto.subtle.sign("HMAC", k, data));
}

// Encrypt a message so that only the receiving phone can read it.
export async function encrypt(message: string, p256dh: string, auth: string): Promise<Uint8Array> {
  const receiverPublic = fromBase64Url(p256dh);
  const receiverKey = await crypto.subtle.importKey("raw", receiverPublic, { name: "ECDH", namedCurve: "P-256" }, false, []);
  const sender = await crypto.subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, true, ["deriveBits"]);
  const senderPublic = new Uint8Array(await crypto.subtle.exportKey("raw", sender.publicKey));
  const shared = new Uint8Array(await crypto.subtle.deriveBits({ name: "ECDH", public: receiverKey }, sender.privateKey, 256));

  const one = new Uint8Array([1]);
  const prkKey = await hmac(fromBase64Url(auth), shared);
  const ikm = await hmac(prkKey, join(text.encode("WebPush: info\0"), receiverPublic, senderPublic, one));
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const prk = await hmac(salt, ikm);
  const key = (await hmac(prk, join(text.encode("Content-Encoding: aes128gcm\0"), one))).slice(0, 16);
  const nonce = (await hmac(prk, join(text.encode("Content-Encoding: nonce\0"), one))).slice(0, 12);

  const aes = await crypto.subtle.importKey("raw", key, "AES-GCM", false, ["encrypt"]);
  const record = join(text.encode(message), new Uint8Array([2]));
  const sealed = new Uint8Array(await crypto.subtle.encrypt({ name: "AES-GCM", iv: nonce }, aes, record));

  const recordSize = new Uint8Array([0, 0, 16, 0]); // 4096
  return join(salt, recordSize, new Uint8Array([senderPublic.length]), senderPublic, sealed);
}

// The signed note that tells the push service the message really comes from Fan Loop.
export async function vapidHeader(endpoint: string, publicKey: string, privateKey: string): Promise<string> {
  const point = fromBase64Url(publicKey);
  const key = await crypto.subtle.importKey("jwk", {
    kty: "EC", crv: "P-256", d: privateKey,
    x: toBase64Url(point.slice(1, 33)), y: toBase64Url(point.slice(33, 65)),
  }, { name: "ECDSA", namedCurve: "P-256" }, false, ["sign"]);
  const part = (value: unknown) => toBase64Url(text.encode(JSON.stringify(value)));
  const unsigned = part({ typ: "JWT", alg: "ES256" }) + "." + part({
    aud: new URL(endpoint).origin,
    exp: Math.floor(Date.now() / 1000) + 12 * 60 * 60,
    sub: VAPID_SUBJECT,
  });
  const signature = new Uint8Array(await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, text.encode(unsigned)));
  return `vapid t=${unsigned}.${toBase64Url(signature)}, k=${publicKey}`;
}

function secretKey(): string {
  const keys = Deno.env.get("SUPABASE_SECRET_KEYS");
  if (keys) {
    const found = JSON.parse(keys).default;
    if (found) return found;
  }
  return Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
}

async function handle(request: Request): Promise<Response> {
  const privateKey = Deno.env.get("VAPID_PRIVATE_KEY")?.trim();
  if (!privateKey) return new Response("The VAPID_PRIVATE_KEY secret is not set", { status: 500 });

  let id: unknown;
  try {
    ({ id } = await request.json());
  } catch {
    return new Response("Bad request", { status: 400 });
  }
  if (typeof id !== "string" || !/^[0-9a-f-]{36}$/i.test(id)) return new Response("Bad request", { status: 400 });

  const { createClient } = await import("npm:@supabase/supabase-js@2.45.4");
  const db = createClient(Deno.env.get("SUPABASE_URL")!, secretKey(), { auth: { persistSession: false } });

  // Claim the message first, so it can only ever be sent once.
  const { data: note, error } = await db.from("notifications")
    .update({ sent_at: new Date().toISOString() })
    .eq("id", id).is("sent_at", null)
    .select().maybeSingle();
  if (error) return new Response("Database error: " + error.message, { status: 500 });
  if (!note) return new Response("Nothing to send");

  const { data: devices, error: devicesError } = await db.from("push_subscriptions")
    .select("*").eq("user_id", note.user_id);
  if (devicesError) return new Response("Database error: " + devicesError.message, { status: 500 });

  const message = JSON.stringify({ title: note.title, body: note.body });
  await Promise.all((devices ?? []).map(async (device) => {
    try {
      const response = await fetch(device.endpoint, {
        method: "POST",
        redirect: "error",
        headers: {
          "Authorization": await vapidHeader(device.endpoint, VAPID_PUBLIC_KEY, privateKey),
          "Content-Encoding": "aes128gcm",
          "Content-Type": "application/octet-stream",
          "TTL": "86400",
          "Urgency": "high",
        },
        body: await encrypt(message, device.p256dh, device.auth),
      });
      // The phone has unsubscribed or removed the app: forget it.
      if (response.status === 404 || response.status === 410) {
        await db.from("push_subscriptions").delete().eq("endpoint", device.endpoint);
      } else if (!response.ok) {
        console.error("Push refused", response.status, await response.text());
      }
    } catch (problem) {
      console.error("Push failed", String(problem));
    }
  }));
  return new Response("Sent");
}

// The check lets the encryption above be tested outside Supabase.
if (typeof Deno !== "undefined") Deno.serve(handle);
