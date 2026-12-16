export type AppEnv = Env & {
  WECHAT_APP_SECRET?: string;
  AI_PROVIDER?: string;
  AI_API_KEY?: string;
  AI_API_BASE_URL?: string;
  AI_TEXT_MODEL?: string;
  AI_VISION_MODEL?: string;
  AI_DAILY_QUOTA?: string;
  ALLOW_SANDBOX_BILLING?: string;
  APPLE_IAP_SHARED_SECRET?: string;
  APPLE_TEAM_ID?: string;
  APNS_KEY_ID?: string;
  APNS_TEAM_ID?: string;
  APNS_PRIVATE_KEY?: string;
  TABLEKIN_RELEASE?: string;
};

export type AppVariables = {
  userId: string;
  userEmail: string;
  userName: string;
  h5SessionId?: string;
  h5KitchenId?: number;
  h5InviteId?: number;
};

export function nowIso(): string {
  return new Date().toISOString();
}

/** Beijing date (UTC+8) YYYY-MM-DD so Mainland China diners are never blocked after midnight. */
export function todayBeijingDate(): string {
  const now = new Date(Date.now() + 8 * 60 * 60 * 1000);
  const m = String(now.getUTCMonth() + 1).padStart(2, '0');
  const day = String(now.getUTCDate()).padStart(2, '0');
  return `${now.getUTCFullYear()}-${m}-${day}`;
}

export function addDaysIso(isoDate: string, days: number): string {
  const [y, m, d] = isoDate.split('-').map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d + days));
  const mm = String(dt.getUTCMonth() + 1).padStart(2, '0');
  const dd = String(dt.getUTCDate()).padStart(2, '0');
  return `${dt.getUTCFullYear()}-${mm}-${dd}`;
}

export function round1(n: number): number {
  return Math.round(n * 10) / 10;
}

export const VALID_OPEN_STATUSES = new Set(['open', 'reservation', 'closed']);

export function normalizeOpenStatus(raw: unknown): string {
  const s = String(raw ?? 'open').trim();
  return VALID_OPEN_STATUSES.has(s) ? s : 'open';
}
