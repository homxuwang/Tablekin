// Pure Web Crypto utilities for Cloudflare Workers (PBKDF2, HS256 JWT, RS256 Apple/Google OIDC).

const te = new TextEncoder();
const td = new TextDecoder();

function bytesToBase64Url(bytes: Uint8Array): string {
  let binary = '';
  for (let i = 0; i < bytes.length; i++) {
    binary += String.fromCharCode(bytes[i]);
  }
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function base64UrlToBytes(input: string): Uint8Array {
  const padded = input.replace(/-/g, '+').replace(/_/g, '/') + '==='.slice((input.length + 3) % 4);
  const binary = atob(padded);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

function constantTimeEqual(a: Uint8Array, b: Uint8Array): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff === 0;
}

export function generateInviteCode(length = 8): string {
  const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  const bytes = new Uint8Array(length);
  crypto.getRandomValues(bytes);
  let out = '';
  for (let i = 0; i < length; i++) {
    out += alphabet[bytes[i] % alphabet.length];
  }
  return out;
}

export async function hashPassword(password: string): Promise<string> {
  const salt = new Uint8Array(16);
  crypto.getRandomValues(salt);
  const iterations = 100_000;
  const baseKey = await crypto.subtle.importKey('raw', te.encode(password), 'PBKDF2', false, ['deriveBits']);
  const derived = await crypto.subtle.deriveBits(
    { name: 'PBKDF2', salt, iterations, hash: 'SHA-256' },
    baseKey,
    256,
  );
  return `pbkdf2$${iterations}$${bytesToBase64Url(salt)}$${bytesToBase64Url(new Uint8Array(derived))}`;
}

export async function verifyPassword(password: string, stored: string): Promise<boolean> {
  const parts = stored.split('$');
  if (parts.length !== 4 || parts[0] !== 'pbkdf2') return false;
  const iterations = Number.parseInt(parts[1], 10);
  if (!Number.isFinite(iterations) || iterations < 10_000) return false;
  const salt = base64UrlToBytes(parts[2]);
  const expected = base64UrlToBytes(parts[3]);
  const baseKey = await crypto.subtle.importKey('raw', te.encode(password), 'PBKDF2', false, ['deriveBits']);
  const derived = await crypto.subtle.deriveBits(
    { name: 'PBKDF2', salt, iterations, hash: 'SHA-256' },
    baseKey,
    expected.length * 8,
  );
  return constantTimeEqual(new Uint8Array(derived), expected);
}

export interface SessionJwtPayload {
  sub: string;
  email: string;
  name: string;
  scope?: 'user' | 'h5_guest';
  kitchenId?: number;
  inviteId?: number;
  sessionId?: string;
  iat: number;
  exp: number;
}

export async function signJwt(
  payload: Omit<SessionJwtPayload, 'iat' | 'exp'>,
  secret: string,
  expiresInSeconds = 60 * 60 * 24 * 30,
): Promise<string> {
  const now = Math.floor(Date.now() / 1000);
  const fullPayload: SessionJwtPayload = {
    ...payload,
    scope: payload.scope ?? 'user',
    iat: now,
    exp: now + expiresInSeconds,
  };
  const headerB64 = bytesToBase64Url(te.encode(JSON.stringify({ alg: 'HS256', typ: 'JWT' })));
  const payloadB64 = bytesToBase64Url(te.encode(JSON.stringify(fullPayload)));
  const signingInput = `${headerB64}.${payloadB64}`;
  const key = await crypto.subtle.importKey(
    'raw',
    te.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const sig = await crypto.subtle.sign('HMAC', key, te.encode(signingInput));
  return `${signingInput}.${bytesToBase64Url(new Uint8Array(sig))}`;
}

export async function verifyJwt(token: string, secret: string): Promise<SessionJwtPayload | null> {
  const parts = token.split('.');
  if (parts.length !== 3) return null;
  const [headerB64, payloadB64, sigB64] = parts;
  const key = await crypto.subtle.importKey(
    'raw',
    te.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  );
  const expectedSig = new Uint8Array(
    await crypto.subtle.sign('HMAC', key, te.encode(`${headerB64}.${payloadB64}`)),
  );
  let actualSig: Uint8Array;
  try {
    actualSig = base64UrlToBytes(sigB64);
  } catch {
    return null;
  }
  if (!constantTimeEqual(expectedSig, actualSig)) return null;
  try {
    const parsed = JSON.parse(td.decode(base64UrlToBytes(payloadB64))) as SessionJwtPayload;
    const now = Math.floor(Date.now() / 1000);
    if (!parsed.sub || typeof parsed.exp !== 'number' || parsed.exp <= now) {
      return null;
    }
    return parsed;
  } catch {
    return null;
  }
}

interface JwkKey extends JsonWebKey {
  kid?: string;
}

interface OidcClaims {
  sub: string;
  email?: string;
  email_verified?: boolean | string;
  name?: string;
  iss?: string;
  aud?: string | string[];
  exp?: number;
}

async function verifyRs256OidcToken(
  idToken: string,
  jwksUrl: string,
  validIssuers: string[],
  allowedAudiences: string[],
): Promise<OidcClaims> {
  if (allowedAudiences.length === 0) {
    throw new Error('oidc_not_configured');
  }

  const parts = idToken.split('.');
  if (parts.length !== 3) throw new Error('invalid_id_token');
  const [headerB64, payloadB64, sigB64] = parts;
  const header = JSON.parse(td.decode(base64UrlToBytes(headerB64))) as { alg?: string; kid?: string };
  if (header.alg !== 'RS256' || !header.kid) {
    throw new Error('unsupported_token_alg');
  }

  const jwksRes = await fetch(jwksUrl, { cf: { cacheTtl: 3600, cacheEverything: true } });
  if (!jwksRes.ok) throw new Error('jwks_fetch_failed');
  const jwks = (await jwksRes.json()) as { keys?: JwkKey[] };
  const jwk = jwks.keys?.find((k) => k.kid === header.kid);
  if (!jwk) throw new Error('signing_key_not_found');

  const key = await crypto.subtle.importKey(
    'jwk',
    jwk,
    { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
    false,
    ['verify'],
  );
  const valid = await crypto.subtle.verify(
    'RSASSA-PKCS1-v1_5',
    key,
    base64UrlToBytes(sigB64),
    te.encode(`${headerB64}.${payloadB64}`),
  );
  if (!valid) throw new Error('invalid_token_signature');

  const claims = JSON.parse(td.decode(base64UrlToBytes(payloadB64))) as OidcClaims;
  const now = Math.floor(Date.now() / 1000);
  if (!claims.sub) throw new Error('missing_sub');
  if (typeof claims.exp !== 'number' || claims.exp <= now) throw new Error('token_expired');
  if (!claims.iss || !validIssuers.includes(claims.iss)) throw new Error('invalid_issuer');

  const auds = Array.isArray(claims.aud) ? claims.aud : claims.aud ? [claims.aud] : [];
  const matched = auds.some((a) => allowedAudiences.includes(a));
  if (!matched) throw new Error('invalid_audience');

  return claims;
}

export async function verifyAppleIdentityToken(
  identityToken: string,
  appleBundleId: string,
): Promise<{ sub: string; email?: string; emailVerified: boolean }> {
  const audiences = appleBundleId
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);
  const claims = await verifyRs256OidcToken(
    identityToken,
    'https://appleid.apple.com/auth/keys',
    ['https://appleid.apple.com'],
    audiences,
  );
  const emailVerified = claims.email_verified === true || claims.email_verified === 'true';
  return { sub: claims.sub, email: claims.email, emailVerified };
}

export async function verifyGoogleIdentityToken(
  idToken: string,
  googleClientIds: string,
): Promise<{ sub: string; email?: string; emailVerified: boolean; name?: string }> {
  const audiences = googleClientIds
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);
  const claims = await verifyRs256OidcToken(
    idToken,
    'https://www.googleapis.com/oauth2/v3/certs',
    ['https://accounts.google.com', 'accounts.google.com'],
    audiences,
  );
  const emailVerified = claims.email_verified === true || claims.email_verified === 'true';
  return { sub: claims.sub, email: claims.email, emailVerified, name: claims.name };
}
