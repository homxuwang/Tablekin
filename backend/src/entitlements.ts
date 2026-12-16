// Phase 8: Data-driven Theme Engine Catalog, Server-Side Entitlements & Privacy-Safe Funnel Telemetry

export type ThemeTier = 'free' | 'plus';

export interface ThemeSpec {
  id: string;
  name: string;
  subtitle: string;
  tier: ThemeTier;
  paper: string;
  headerBg: string;
  ink: string;
  accent: string;
  badgeBg: string;
}

export const THEME_CATALOG: readonly ThemeSpec[] = [
  {
    id: 'retro_bistro',
    name: '复古小馆',
    subtitle: '奶油纸张 · 暖棕 · 橄榄绿',
    tier: 'free',
    paper: '#FFFDF8',
    headerBg: '#3B2A1E',
    ink: '#2A1F18',
    accent: '#B85C32',
    badgeBg: '#E8EFE4',
  },
  {
    id: 'warm_wood',
    name: '日式暖木食堂',
    subtitle: '胡桃木色 · 亚麻 · 焦糖暖调',
    tier: 'free',
    paper: '#FCF8F2',
    headerBg: '#4A3322',
    ink: '#2E2016',
    accent: '#A6632E',
    badgeBg: '#F4E8D8',
  },
  {
    id: 'olive_garden',
    name: '橄榄花园',
    subtitle: '鼠尾草绿 · 象牙白 · 温柔草木',
    tier: 'free',
    paper: '#FAFBF6',
    headerBg: '#2F402C',
    ink: '#232E21',
    accent: '#4E6444',
    badgeBg: '#E6EFE2',
  },
  {
    id: 'healing_journal',
    name: '治愈手帐风',
    subtitle: '奶杏手帐纸 · 樱花粉棕 · 温柔日常',
    tier: 'plus',
    paper: '#FFF9F5',
    headerBg: '#6B4944',
    ink: '#3A2825',
    accent: '#C96F63',
    badgeBg: '#FAEAE6',
  },
  {
    id: 'midnight_izakaya',
    name: '深夜酒馆',
    subtitle: '靛青夜色 · 琥珀灯火 · 微醺暖木',
    tier: 'plus',
    paper: '#F7F5F0',
    headerBg: '#233142',
    ink: '#1E2733',
    accent: '#C47D3B',
    badgeBg: '#EAECEF',
  },
  {
    id: 'french_patisserie',
    name: '法式烘焙沙龙',
    subtitle: '香槟奶油 · 复古玫瑰金 · 柔和灰绿',
    tier: 'plus',
    paper: '#FEFBF6',
    headerBg: '#5C4B51',
    ink: '#33282C',
    accent: '#B57B6E',
    badgeBg: '#F3ECE8',
  },
];

const THEME_BY_ID = new Map(THEME_CATALOG.map((t) => [t.id, t]));

export function normalizeThemeIdV2(raw: unknown): string {
  const s = String(raw ?? 'retro_bistro').trim();
  return THEME_BY_ID.has(s) ? s : 'retro_bistro';
}

export function getThemeSpec(raw: unknown): ThemeSpec {
  const id = normalizeThemeIdV2(raw);
  return THEME_BY_ID.get(id) ?? THEME_CATALOG[0];
}

export function isPlusTheme(themeId: string): boolean {
  return THEME_BY_ID.get(themeId)?.tier === 'plus';
}

export const PLUS_PRODUCTS = [
  {
    product_id: 'tablejo_plus_monthly',
    plan: 'plus_monthly',
    name: 'Tablejo Plus 月度会员',
    duration_days: 31,
    display_price_cny: '¥12 / 月',
    badge: '灵活体验',
  },
  {
    product_id: 'tablejo_plus_yearly',
    plan: 'plus_yearly',
    name: 'Tablejo Plus 年度会员',
    duration_days: 366,
    display_price_cny: '¥98 / 年',
    badge: '省 32%',
  },
] as const;

export const PLUS_PRODUCT_BY_ID = new Map<string, (typeof PLUS_PRODUCTS)[number]>(
  PLUS_PRODUCTS.map((p) => [p.product_id, p]),
);

export interface UserEntitlementState {
  plan: string;
  isPlus: boolean;
  status: string;
  provider: string;
  expiresAt: string | null;
  aiDailyQuota: number;
  unlockedThemeIds: string[];
  features: {
    plusThemes: boolean;
    expandedAiQuota: boolean;
    customShareCardStyles: boolean;
    coreFeaturesAlwaysFree: boolean;
  };
}

export async function getUserEntitlement(
  db: D1Database,
  userId: string,
  baseAiDailyQuota: number,
): Promise<UserEntitlementState> {
  const row = await db
    .prepare('SELECT plan, status, provider, expires_at FROM user_entitlements WHERE user_id = ?')
    .bind(userId)
    .first<{ plan: string; status: string; provider: string; expires_at: string | null }>();

  const now = new Date().toISOString();
  const notExpired = !row?.expires_at || row.expires_at > now;
  const isPlus = Boolean(
    row &&
      row.status === 'active' &&
      (row.plan === 'plus_monthly' || row.plan === 'plus_yearly') &&
      notExpired,
  );

  const effectiveStatus = !row
    ? 'free'
    : !notExpired && row.status === 'active'
      ? 'expired'
      : row.status;

  const unlockedThemeIds = THEME_CATALOG.filter((t) => t.tier === 'free' || isPlus).map((t) => t.id);

  return {
    plan: isPlus ? row!.plan : 'free',
    isPlus,
    status: isPlus ? 'active' : effectiveStatus,
    provider: row?.provider ?? 'none',
    expiresAt: row?.expires_at ?? null,
    aiDailyQuota: isPlus ? baseAiDailyQuota * 4 : baseAiDailyQuota,
    unlockedThemeIds,
    features: {
      plusThemes: isPlus,
      expandedAiQuota: isPlus,
      customShareCardStyles: isPlus,
      coreFeaturesAlwaysFree: true,
    },
  };
}

// Strict allowlist for minimal funnel, retention & usage-habit telemetry.
// NEVER collects private dish names, recipes, stories, notes, emails, or image URLs/paths.
export const ALLOWED_ANALYTICS_EVENTS = new Set([
  // Lifecycle & navigation
  'app_open',
  'session_end',
  'tab_viewed',
  // Identity, appearance & onboarding
  'role_selected',
  'skin_changed',
  'theme_mode_changed',
  'coach_mark_started',
  'coach_mark_completed',
  'coach_mark_skipped',
  // Core kitchen, catalog & ordering habits
  'kitchen_created',
  'kitchen_joined',
  'dish_created',
  'catalog_searched',
  'catalog_imported',
  'dish_favorited',
  'today_menu_updated',
  'ai_menu_confirmed',
  'order_placed',
  'order_completed',
  'invite_created',
  'auth_completed',
  // Social, memories & themes
  'friend_added',
  'meal_event_created',
  'meal_event_confirmed',
  'memory_captured',
  'share_card_exported',
  'theme_previewed',
  'theme_applied',
  'plus_paywall_viewed',
]);

const ALLOWED_ANALYTICS_PROP_KEYS = new Set([
  'source',
  'theme_id',
  'inventory_mode',
  'visibility',
  'dish_count',
  'participant_count',
  'card_type',
  'period',
  'mode',
  'tier',
  // Usage-habit dimensions (enum/numeric/boolean only)
  'tab',
  'role',
  'skin',
  'theme_mode',
  'track',
  'step',
  'category',
  'action',
  'provider',
  'duration_sec',
  'is_guest',
  'locale',
  'screen',
  'count',
]);

export function sanitizeAnalyticsProperties(raw: unknown): Record<string, string | number | boolean> {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return {};
  const out: Record<string, string | number | boolean> = {};
  for (const [k, v] of Object.entries(raw as Record<string, unknown>)) {
    if (!ALLOWED_ANALYTICS_PROP_KEYS.has(k)) continue;
    if (typeof v === 'number' && Number.isFinite(v)) {
      out[k] = v;
    } else if (typeof v === 'boolean') {
      out[k] = v;
    } else if (typeof v === 'string') {
      // Only allow short safe enum-like tokens; reject URLs or long free text
      const trimmed = v.trim().slice(0, 40);
      if (trimmed && !trimmed.includes('://') && !trimmed.includes('/')) {
        out[k] = trimmed;
      }
    }
  }
  return out;
}

export async function hashAnalyticsUserId(userId: string, secret: string): Promise<string> {
  const input = new TextEncoder().encode(`tk-analytics:${secret}:${userId}`);
  const digest = await crypto.subtle.digest('SHA-256', input);
  return Array.from(new Uint8Array(digest))
    .slice(0, 12)
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}
