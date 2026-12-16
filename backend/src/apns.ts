import type { AppEnv } from './runtime';

interface ApnsTokenCache {
  jwt: string;
  issuedAt: number;
  keyId: string;
}

let cachedApnsJwt: ApnsTokenCache | null = null;

function base64UrlEncode(bytes: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/g, '');
}

function pemToArrayBuffer(pem: string): ArrayBuffer {
  const cleaned = pem
    .replace(/\\n/g, '\n')
    .replace(/-----BEGIN [^-]+-----/g, '')
    .replace(/-----END [^-]+-----/g, '')
    .replace(/\s+/g, '');
  const binary = atob(cleaned);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes.buffer;
}

async function getApnsAuthJwt(env: AppEnv): Promise<string | null> {
  const keyId = (env.APNS_KEY_ID ?? '').trim();
  const teamId = (env.APNS_TEAM_ID ?? env.APPLE_TEAM_ID ?? '').trim();
  const privateKeyPem = (env.APNS_PRIVATE_KEY ?? '').trim();
  if (!keyId || !teamId || !privateKeyPem) return null;

  const nowSec = Math.floor(Date.now() / 1000);
  if (
    cachedApnsJwt &&
    cachedApnsJwt.keyId === keyId &&
    nowSec - cachedApnsJwt.issuedAt < 45 * 60
  ) {
    return cachedApnsJwt.jwt;
  }

  const header = base64UrlEncode(
    new TextEncoder().encode(JSON.stringify({ alg: 'ES256', kid: keyId })),
  );
  const claims = base64UrlEncode(
    new TextEncoder().encode(JSON.stringify({ iss: teamId, iat: nowSec })),
  );
  const signingInput = `${header}.${claims}`;

  const cryptoKey = await crypto.subtle.importKey(
    'pkcs8',
    pemToArrayBuffer(privateKeyPem),
    { name: 'ECDSA', namedCurve: 'P-256' },
    false,
    ['sign'],
  );

  const signature = await crypto.subtle.sign(
    { name: 'ECDSA', hash: 'SHA-256' },
    cryptoKey,
    new TextEncoder().encode(signingInput),
  );

  const jwt = `${signingInput}.${base64UrlEncode(new Uint8Array(signature))}`;
  cachedApnsJwt = { jwt, issuedAt: nowSec, keyId };
  return jwt;
}

export interface PushPayload {
  title: string;
  body: string;
  kitchenId?: number | null;
  orderId?: number | null;
}

/**
 * Best-effort APNs HTTP/2 push delivery to registered iOS devices.
 * Safely no-ops when APNS_ENABLED !== 'true' or signing credentials are not set.
 */
export async function sendApnsToUsers(
  env: AppEnv,
  userIds: string[],
  payload: PushPayload,
): Promise<void> {
  if (String(env.APNS_ENABLED) !== 'true') return;
  const uniqueIds = [...new Set(userIds.map((u) => u.trim()).filter(Boolean))];
  if (uniqueIds.length === 0) return;

  const jwt = await getApnsAuthJwt(env).catch(() => null);
  const bundleId = (env.APPLE_BUNDLE_ID ?? 'com.tablejo.tablejo').trim();
  if (!jwt || !bundleId) return;

  const placeholders = uniqueIds.map(() => '?').join(', ');
  const tokenRows = await env.DB.prepare(
    `SELECT token, environment FROM device_push_tokens
     WHERE platform = 'ios' AND user_id IN (${placeholders})`,
  )
    .bind(...uniqueIds)
    .all<{ token: string; environment: string }>();

  if (tokenRows.results.length === 0) return;

  const bodyJson = JSON.stringify({
    aps: {
      alert: {
        title: payload.title.slice(0, 120),
        body: payload.body.slice(0, 240),
      },
      sound: 'default',
    },
    ...(payload.kitchenId != null ? { kitchenId: payload.kitchenId } : {}),
    ...(payload.orderId != null ? { orderId: payload.orderId } : {}),
  });

  const staleTokens: string[] = [];

  await Promise.all(
    tokenRows.results.map(async (row) => {
      const host =
        row.environment === 'sandbox'
          ? 'https://api.sandbox.push.apple.com'
          : 'https://api.push.apple.com';
      try {
        const res = await fetch(`${host}/3/device/${encodeURIComponent(row.token)}`, {
          method: 'POST',
          headers: {
            authorization: `bearer ${jwt}`,
            'apns-topic': bundleId,
            'apns-push-type': 'alert',
            'apns-priority': '10',
            'content-type': 'application/json',
          },
          body: bodyJson,
        });
        if (res.status === 410) {
          staleTokens.push(row.token);
        } else if (res.status === 400) {
          const errText = await res.text().catch(() => '');
          if (errText.includes('BadDeviceToken') || errText.includes('Unregistered')) {
            staleTokens.push(row.token);
          }
        }
      } catch {
        // Best-effort delivery; never fail the primary user request.
      }
    }),
  );

  if (staleTokens.length > 0) {
    await env.DB.batch(
      staleTokens.map((t) =>
        env.DB.prepare("DELETE FROM device_push_tokens WHERE platform = 'ios' AND token = ?").bind(t),
      ),
    ).catch(() => {});
  }
}
