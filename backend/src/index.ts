import { Hono } from 'hono';
import { cors } from 'hono/cors';
import {
  generateInviteCode,
  hashPassword,
  signJwt,
  verifyAppleIdentityToken,
  verifyGoogleIdentityToken,
  verifyJwt,
  verifyPassword,
} from './crypto';
import {
  renderH5ChefInvitePage,
  renderH5ErrorPage,
  renderH5OrderPage,
  renderPrivacyPolicyPage,
  renderSupportPage,
} from './h5';
import {
  type AiImageInput,
  type AiMode,
  type AiSuggestedIngredient,
  createAiService,
  resolveAiConfig,
  sanitizeImagePaths,
  validateAiDishDraftList,
} from './ai';
import {
  type InventoryMode,
  type RawProcurementNeed,
  computePrepRecommendations,
  deriveStockStatusFromNumbers,
  mergeProcurementNeeds,
  normalizeInventoryMode,
  normalizePrepStatus,
  normalizeStockStatus,
} from './inventory';
import {
  ALLOWED_ANALYTICS_EVENTS,
  PLUS_PRODUCTS,
  PLUS_PRODUCT_BY_ID,
  THEME_CATALOG,
  getUserEntitlement,
  hashAnalyticsUserId,
  isPlusTheme,
  normalizeThemeIdV2,
  sanitizeAnalyticsProperties,
} from './entitlements';

export type KitchenRole = 'owner' | 'chef' | 'guest';

type AppEnv = Env & {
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
};

type AppVariables = {
  userId: string;
  userEmail: string;
  userName: string;
  h5SessionId?: string;
  h5KitchenId?: number;
  h5InviteId?: number;
};

export const app = new Hono<{ Bindings: AppEnv; Variables: AppVariables }>();

app.use('*', cors());

function isPublicEnabled(env: AppEnv): boolean {
  return String(env.ENABLE_PUBLIC_KITCHENS) === 'true';
}

function isApnsEnabled(env: AppEnv): boolean {
  return String(env.APNS_ENABLED) === 'true';
}

function nowIso(): string {
  return new Date().toISOString();
}

/** Beijing date (UTC+8) YYYY-MM-DD so Mainland China diners are never blocked after midnight. */
function todayBeijingDate(): string {
  const now = new Date(Date.now() + 8 * 60 * 60 * 1000);
  const m = String(now.getUTCMonth() + 1).padStart(2, '0');
  const day = String(now.getUTCDate()).padStart(2, '0');
  return `${now.getUTCFullYear()}-${m}-${day}`;
}

function addDaysIso(isoDate: string, days: number): string {
  const [y, m, d] = isoDate.split('-').map(Number);
  const dt = new Date(Date.UTC(y, m - 1, d + days));
  const mm = String(dt.getUTCMonth() + 1).padStart(2, '0');
  const dd = String(dt.getUTCDate()).padStart(2, '0');
  return `${dt.getUTCFullYear()}-${mm}-${dd}`;
}

function round1(n: number): number {
  return Math.round(n * 10) / 10;
}

export function normalizeRole(raw: unknown): KitchenRole {
  const s = String(raw ?? '').trim().toLowerCase();
  if (s === 'owner') return 'owner';
  if (s === 'chef' || s === 'member') return 'chef';
  return 'guest';
}

export function canManageRole(role: KitchenRole): boolean {
  return role === 'owner' || role === 'chef';
}

function parseJsonArray(raw: unknown): string[] {
  if (Array.isArray(raw)) return raw.map((e) => String(e));
  if (typeof raw === 'string' && raw.trim().startsWith('[')) {
    try {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed)) return parsed.map((e) => String(e));
    } catch {
      return [];
    }
  }
  return [];
}

function resolvePublicOrigin(env: AppEnv, reqUrl: string): string {
  const configured = (env.PUBLIC_WEB_ORIGIN ?? '').trim().replace(/\/+$/, '');
  if (configured) return configured;
  try {
    return new URL(reqUrl).origin;
  } catch {
    return '';
  }
}

const VALID_OPEN_STATUSES = new Set(['open', 'reservation', 'closed']);
const VALID_MENU_STYLES = new Set(['list', 'card']);

function normalizeThemeId(raw: unknown): string {
  return normalizeThemeIdV2(raw);
}

function normalizeOpenStatus(raw: unknown): string {
  const s = String(raw ?? 'open').trim();
  return VALID_OPEN_STATUSES.has(s) ? s : 'open';
}

function normalizeMenuStyle(raw: unknown): string {
  const s = String(raw ?? 'list').trim();
  return VALID_MENU_STYLES.has(s) ? s : 'list';
}

function mapKitchenRow(row: Record<string, unknown>) {
  const role = row.role != null ? normalizeRole(row.role) : null;
  const linkIng = Number(row.link_ingredients ?? 1) !== 0;
  const inventoryMode = normalizeInventoryMode(row.inventory_mode, linkIng);
  return {
    id: Number(row.id),
    owner_id: String(row.owner_id ?? ''),
    name: String(row.name ?? ''),
    description: String(row.description ?? ''),
    cover_path: row.cover_path ? String(row.cover_path) : null,
    avatar_path: row.avatar_path ? String(row.avatar_path) : null,
    theme_id: normalizeThemeId(row.theme_id),
    story: String(row.story ?? ''),
    chef_bio: String(row.chef_bio ?? ''),
    open_status: normalizeOpenStatus(row.open_status),
    booking_hours: String(row.booking_hours ?? ''),
    menu_style: normalizeMenuStyle(row.menu_style),
    inventory_mode: inventoryMode,
    is_public: Number(row.is_public ?? 0) !== 0,
    link_ingredients: inventoryMode !== 'light',
    created_at: String(row.created_at ?? nowIso()),
    member_id: row.member_id != null ? Number(row.member_id) : null,
    role,
    my_nickname: row.my_nickname != null ? String(row.my_nickname) : null,
  };
}

function mapMemberRow(row: Record<string, unknown>) {
  return {
    id: Number(row.id),
    kitchen_id: Number(row.kitchen_id),
    user_id: String(row.user_id ?? ''),
    role: normalizeRole(row.role),
    nickname: String(row.nickname ?? ''),
    created_at: String(row.created_at ?? nowIso()),
  };
}

function mapCategoryRow(row: Record<string, unknown>) {
  return {
    id: Number(row.id),
    kitchen_id: Number(row.kitchen_id),
    name: String(row.name ?? ''),
    is_public: Number(row.is_public ?? 1) !== 0,
    sort_order: Number(row.sort_order ?? 0),
  };
}

function mapDishRow(row: Record<string, unknown>, options?: { includePrivateRecipe?: boolean }) {
  const paths = parseJsonArray(row.image_paths);
  const single = row.image_path ? String(row.image_path) : null;
  if (paths.length === 0 && single) paths.push(single);
  const isRecipePublic = Number(row.is_recipe_public ?? 1) !== 0;
  const canSeeRecipe = isRecipePublic || options?.includePrivateRecipe === true;
  return {
    id: Number(row.id),
    kitchen_id: Number(row.kitchen_id),
    category_id: row.category_id != null ? Number(row.category_id) : null,
    name: String(row.name ?? ''),
    description: String(row.description ?? ''),
    story: String(row.story ?? ''),
    recipe: canSeeRecipe ? String(row.recipe ?? '') : '',
    image_path: paths[0] ?? null,
    image_paths: paths,
    tags: parseJsonArray(row.tags),
    is_public: Number(row.is_public ?? 1) !== 0,
    is_recipe_public: isRecipePublic,
    is_available: Number(row.is_available ?? 1) !== 0,
    is_signature: Number(row.is_signature ?? 0) !== 0,
    prep_status: normalizePrepStatus(row.prep_status),
    sort_order: Number(row.sort_order ?? 0),
    created_at: row.created_at ? String(row.created_at) : null,
    updated_at: row.updated_at ? String(row.updated_at) : null,
  };
}

function mapIngredientRow(row: Record<string, unknown>) {
  const stock = Number(row.stock ?? 0);
  const alertThreshold = Number(row.alert_threshold ?? 0);
  return {
    id: Number(row.id),
    kitchen_id: Number(row.kitchen_id),
    name: String(row.name ?? ''),
    unit: String(row.unit ?? '份'),
    stock,
    reserved_stock: round1(Number(row.reserved_stock ?? 0)),
    alert_threshold: alertThreshold,
    stock_status: row.stock_status
      ? normalizeStockStatus(row.stock_status)
      : deriveStockStatusFromNumbers(stock, alertThreshold),
    expires_at: row.expires_at ? String(row.expires_at) : null,
    sort_order: Number(row.sort_order ?? 0),
  };
}

function mapInviteLinkRow(row: Record<string, unknown>, origin: string) {
  const code = String(row.code ?? '');
  const role = normalizeRole(row.role) === 'chef' ? 'chef' : 'guest';
  const revokedAt = row.revoked_at ? String(row.revoked_at) : null;
  const expiresAt = row.expires_at ? String(row.expires_at) : null;
  const maxUses = row.max_uses != null ? Number(row.max_uses) : null;
  const useCount = Number(row.use_count ?? 0);
  const expired = expiresAt != null && expiresAt <= nowIso();
  const exhausted = maxUses != null && useCount >= maxUses;
  const isActive = revokedAt == null && !expired && !exhausted;
  const shareUrl = origin ? `${origin}/invite/${code}` : `/invite/${code}`;
  return {
    id: Number(row.id),
    kitchen_id: Number(row.kitchen_id),
    code,
    role,
    scope: String(row.scope ?? (role === 'guest' ? 'h5_order' : 'join')),
    label: String(row.label ?? ''),
    expires_at: expiresAt,
    max_uses: maxUses,
    use_count: useCount,
    revoked_at: revokedAt,
    created_at: String(row.created_at ?? nowIso()),
    is_active: isActive,
    share_url: shareUrl,
  };
}

interface MembershipInfo {
  id: number;
  role: KitchenRole;
  isOwner: boolean;
  canManage: boolean;
  nickname: string;
}

async function getMembership(
  db: D1Database,
  kitchenId: number,
  userId: string,
): Promise<MembershipInfo | null> {
  const row = await db
    .prepare('SELECT id, role, nickname FROM kitchen_members WHERE kitchen_id = ? AND user_id = ?')
    .bind(kitchenId, userId)
    .first<{ id: number; role: string; nickname: string }>();
  if (!row) return null;
  const role = normalizeRole(row.role);
  return {
    id: Number(row.id),
    role,
    isOwner: role === 'owner',
    canManage: canManageRole(role),
    nickname: String(row.nickname ?? ''),
  };
}

function friendPair(a: string, b: string): [string, string] {
  return a < b ? [a, b] : [b, a];
}

async function isBlockedBetween(db: D1Database, userA: string, userB: string): Promise<boolean> {
  if (!userA || !userB || userA === userB) return false;
  const row = await db
    .prepare(
      `SELECT 1 AS hit FROM user_blocks
       WHERE (blocker_id = ? AND blocked_id = ?) OR (blocker_id = ? AND blocked_id = ?)
       LIMIT 1`,
    )
    .bind(userA, userB, userB, userA)
    .first<{ hit: number }>();
  return row != null;
}

async function areFriends(db: D1Database, userA: string, userB: string): Promise<boolean> {
  if (!userA || !userB || userA === userB) return false;
  const [low, high] = friendPair(userA, userB);
  const row = await db
    .prepare(`SELECT 1 AS hit FROM friendships WHERE user_low = ? AND user_high = ? AND status = 'accepted' LIMIT 1`)
    .bind(low, high)
    .first<{ hit: number }>();
  return row != null;
}

async function ensureUserFriendCode(db: D1Database, userId: string): Promise<string> {
  const row = await db
    .prepare('SELECT friend_code FROM users WHERE id = ?')
    .bind(userId)
    .first<{ friend_code: string | null }>();
  if (row?.friend_code) return row.friend_code;
  for (let i = 0; i < 6; i++) {
    const code = `TK${generateInviteCode(6)}`;
    try {
      await db.prepare('UPDATE users SET friend_code = ? WHERE id = ? AND friend_code IS NULL').bind(code, userId).run();
      const updated = await db
        .prepare('SELECT friend_code FROM users WHERE id = ?')
        .bind(userId)
        .first<{ friend_code: string | null }>();
      if (updated?.friend_code) return updated.friend_code;
    } catch {
      // retry collision
    }
  }
  return generateInviteCode(8);
}

async function canViewKitchen(env: AppEnv, kitchenId: number, userId: string): Promise<boolean> {
  const k = await env.DB.prepare('SELECT owner_id, is_public FROM kitchens WHERE id = ?')
    .bind(kitchenId)
    .first<{ owner_id: string; is_public: number }>();
  if (!k) return false;
  if (k.owner_id === userId) return true;
  if (await isBlockedBetween(env.DB, userId, k.owner_id)) return false;

  const m = await getMembership(env.DB, kitchenId, userId);
  if (m) return true;
  if (await areFriends(env.DB, userId, k.owner_id)) return true;
  if (!isPublicEnabled(env)) return false;
  return k.is_public !== 0;
}

async function issueAuthResponse(
  env: AppEnv,
  user: { id: string; email: string | null; display_name: string },
) {
  const email = user.email ?? '';
  const displayName = user.display_name || (email ? email.split('@')[0] : '朋友');
  const token = await signJwt(
    { sub: user.id, email, name: displayName, scope: 'user' },
    env.JWT_SECRET,
  );
  return {
    token,
    user: { id: user.id, email, displayName },
  };
}

async function checkRateLimit(
  db: D1Database,
  bucketKey: string,
  maxRequests: number,
  windowSeconds: number,
): Promise<boolean> {
  const nowSec = Math.floor(Date.now() / 1000);
  const existing = await db
    .prepare('SELECT count, window_start FROM rate_limits WHERE bucket_key = ?')
    .bind(bucketKey)
    .first<{ count: number; window_start: number }>();

  if (!existing || nowSec - existing.window_start >= windowSeconds) {
    await db
      .prepare(
        `INSERT INTO rate_limits (bucket_key, count, window_start)
         VALUES (?, 1, ?)
         ON CONFLICT(bucket_key) DO UPDATE SET count = 1, window_start = excluded.window_start`,
      )
      .bind(bucketKey, nowSec)
      .run();
    return true;
  }

  if (existing.count >= maxRequests) {
    return false;
  }

  await db
    .prepare('UPDATE rate_limits SET count = count + 1 WHERE bucket_key = ?')
    .bind(bucketKey)
    .run();
  return true;
}

function validateOrderSchedule(params: {
  orderDate: string;
  mealTimeType: string;
  mealTimeStart: string | null;
  mealTimeEnd: string | null;
}): string | null {
  const { orderDate, mealTimeType, mealTimeStart, mealTimeEnd } = params;
  if (!/^\d{4}-\d{2}-\d{2}$/.test(orderDate)) return 'order_date_invalid';
  const today = todayBeijingDate();
  const maxDate = addDaysIso(today, 365);
  if (orderDate < today) return 'order_date_past';
  if (orderDate > maxDate) return 'order_date_invalid';

  if (!['asap', 'point', 'range'].includes(mealTimeType)) return 'meal_time_invalid';
  if (mealTimeType === 'asap') {
    if (orderDate !== today) return 'asap_requires_today';
    return null;
  }
  const hmRe = /^([01]\d|2[0-3]):[0-5]\d$/;
  if (!mealTimeStart || !hmRe.test(mealTimeStart)) return 'meal_time_invalid';
  if (mealTimeType === 'range' && mealTimeEnd) {
    if (!hmRe.test(mealTimeEnd) || mealTimeEnd <= mealTimeStart) return 'meal_time_invalid';
  }
  return null;
}

async function notifyKitchenManagers(
  db: D1Database,
  kitchenId: number,
  excludeUserId: string,
  orderId: number | null,
  title: string,
  body: string,
  now: string,
): Promise<void> {
  const managers = await db
    .prepare(
      `SELECT user_id FROM kitchen_members
       WHERE kitchen_id = ? AND role IN ('owner', 'chef', 'member') AND user_id <> ?`,
    )
    .bind(kitchenId, excludeUserId)
    .all<{ user_id: string }>();

  if (managers.results.length === 0) return;
  await db.batch(
    managers.results.map((m) =>
      db
        .prepare(
          `INSERT INTO notifications (user_id, kitchen_id, order_id, title, body, created_at)
           VALUES (?, ?, ?, ?, ?, ?)`,
        )
        .bind(m.user_id, kitchenId, orderId, title, body, now),
    ),
  );
}

interface ResolvedInvite {
  source: 'link' | 'legacy';
  inviteId: number | null;
  kitchenId: number;
  code: string;
  role: 'guest' | 'chef';
  scope: 'join' | 'h5_order';
}

async function resolveInviteByCode(
  db: D1Database,
  rawCode: string,
): Promise<{ ok: true; invite: ResolvedInvite } | { ok: false; error: string }> {
  const code = rawCode.trim().toUpperCase();
  if (!code) return { ok: false, error: 'invite_code_not_found' };

  const link = await db
    .prepare('SELECT * FROM kitchen_invite_links WHERE UPPER(code) = ?')
    .bind(code)
    .first<{
      id: number;
      kitchen_id: number;
      code: string;
      role: string;
      scope: string;
      expires_at: string | null;
      max_uses: number | null;
      use_count: number;
      revoked_at: string | null;
    }>();

  if (link) {
    if (link.revoked_at) return { ok: false, error: 'invite_revoked' };
    if (link.expires_at && link.expires_at <= nowIso()) return { ok: false, error: 'invite_expired' };
    if (link.max_uses != null && link.use_count >= link.max_uses) {
      return { ok: false, error: 'invite_exhausted' };
    }
    const role: 'guest' | 'chef' = normalizeRole(link.role) === 'chef' ? 'chef' : 'guest';
    const scope: 'join' | 'h5_order' = link.scope === 'h5_order' ? 'h5_order' : 'join';
    return {
      ok: true,
      invite: {
        source: 'link',
        inviteId: Number(link.id),
        kitchenId: Number(link.kitchen_id),
        code: link.code,
        role,
        scope,
      },
    };
  }

  const legacy = await db
    .prepare('SELECT kitchen_id, invite_code FROM kitchen_invites WHERE UPPER(invite_code) = ?')
    .bind(code)
    .first<{ kitchen_id: number; invite_code: string }>();
  if (legacy) {
    // Legacy invite codes default to 'guest' so sharing a basic code never leaks write permissions.
    return {
      ok: true,
      invite: {
        source: 'legacy',
        inviteId: null,
        kitchenId: Number(legacy.kitchen_id),
        code: legacy.invite_code,
        role: 'guest',
        scope: 'join',
      },
    };
  }

  return { ok: false, error: 'invite_code_not_found' };
}

interface DerivedDishAvailability {
  dish_id: number;
  has_recipe: boolean;
  can_make: number | null;
  has_expired: boolean;
  has_expiring_soon: boolean;
  prep_status: string;
}

async function getReservedStockMap(db: D1Database, kitchenId: number): Promise<Map<number, number>> {
  const rows = await db
    .prepare(
      `SELECT ingredient_id, SUM(amount) AS total
       FROM stock_reservations
       WHERE kitchen_id = ? AND status = 'reserved'
       GROUP BY ingredient_id`,
    )
    .bind(kitchenId)
    .all<{ ingredient_id: number; total: number }>();
  const map = new Map<number, number>();
  for (const r of rows.results) {
    map.set(Number(r.ingredient_id), round1(Number(r.total ?? 0)));
  }
  return map;
}

/**
 * Computes derived dish availability without exposing raw ingredient stocks, thresholds, or recipes.
 * Respects kitchen inventory_mode ('light' | 'smart' | 'exact') and active stock reservations.
 */
async function computeDishAvailabilityMap(
  db: D1Database,
  kitchenId: number,
  inventoryMode: InventoryMode,
  dishIds: number[],
): Promise<Record<string, DerivedDishAvailability>> {
  const result: Record<string, DerivedDishAvailability> = {};
  if (dishIds.length === 0) return result;

  const ph = dishIds.map(() => '?').join(',');
  const dishStatusRows = await db
    .prepare(`SELECT id, prep_status FROM dishes WHERE kitchen_id = ? AND id IN (${ph})`)
    .bind(kitchenId, ...dishIds)
    .all<{ id: number; prep_status: string }>();
  const prepByDish = new Map(dishStatusRows.results.map((d) => [Number(d.id), normalizePrepStatus(d.prep_status)]));

  if (inventoryMode === 'light') {
    for (const id of dishIds) {
      const ps = prepByDish.get(id) ?? 'ready';
      result[String(id)] = {
        dish_id: id,
        has_recipe: false,
        can_make: ps === 'unavailable' ? 0 : null,
        has_expired: false,
        has_expiring_soon: false,
        prep_status: ps,
      };
    }
    return result;
  }

  const recipes = await db
    .prepare('SELECT dish_id, ingredient_id, amount FROM dish_ingredients WHERE kitchen_id = ?')
    .bind(kitchenId)
    .all<{ dish_id: number; ingredient_id: number; amount: number }>();
  const ings = await db
    .prepare('SELECT id, stock, stock_status, expires_at FROM ingredients WHERE kitchen_id = ?')
    .bind(kitchenId)
    .all<{ id: number; stock: number; stock_status: string; expires_at: string | null }>();
  const reservedMap = inventoryMode === 'exact' ? await getReservedStockMap(db, kitchenId) : new Map<number, number>();

  const ingById = new Map(ings.results.map((i) => [Number(i.id), i]));
  const byDish = new Map<number, { ingredient_id: number; amount: number }[]>();
  for (const r of recipes.results) {
    const list = byDish.get(Number(r.dish_id)) ?? [];
    list.push(r);
    byDish.set(Number(r.dish_id), list);
  }

  const today = todayBeijingDate();
  const soonLimit = addDaysIso(today, 2);

  for (const dishId of dishIds) {
    const ps = prepByDish.get(dishId) ?? 'ready';
    const rows = byDish.get(dishId) ?? [];
    let canMake: number | null = null;
    let hasExpired = false;
    let hasExpiringSoon = false;
    let smartOut = false;

    for (const row of rows) {
      const ing = ingById.get(Number(row.ingredient_id));
      if (!ing || Number(row.amount) <= 0) continue;
      if (ing.expires_at) {
        const expDay = ing.expires_at.slice(0, 10);
        if (expDay < today) hasExpired = true;
        else if (expDay <= soonLimit) hasExpiringSoon = true;
      }
      if (inventoryMode === 'smart') {
        if (normalizeStockStatus(ing.stock_status) === 'out') {
          smartOut = true;
        }
      } else {
        const reserved = reservedMap.get(Number(ing.id)) ?? 0;
        const available = Math.max(0, round1(Number(ing.stock) - reserved));
        const possible = Math.floor(available / Number(row.amount));
        canMake = canMake === null ? possible : Math.min(canMake, possible);
      }
    }

    if (inventoryMode === 'smart') {
      canMake = smartOut || hasExpired ? 0 : null;
    }

    result[String(dishId)] = {
      dish_id: dishId,
      has_recipe: rows.length > 0,
      can_make: canMake,
      has_expired: hasExpired,
      has_expiring_soon: hasExpiringSoon,
      prep_status: ps,
    };
  }
  return result;
}

// ---------- Public Health & Config ----------

app.get('/health', (c) => c.json({ ok: true, time: nowIso() }));

app.get('/privacy', (c) =>
  c.html(renderPrivacyPolicyPage(), 200, {
    'cache-control': 'public, max-age=3600',
    'x-content-type-options': 'nosniff',
  }),
);

app.get('/support', (c) =>
  c.html(renderSupportPage(), 200, {
    'cache-control': 'public, max-age=3600',
    'x-content-type-options': 'nosniff',
  }),
);

app.get('/config', (c) =>
  c.json({
    enablePublicKitchens: isPublicEnabled(c.env),
    apnsEnabled: isApnsEnabled(c.env),
    wechatAuthEnabled: Boolean(c.env.WECHAT_APP_ID && c.env.WECHAT_APP_SECRET),
    notificationMode: isApnsEnabled(c.env) ? 'apns_and_in_app' : 'in_app_polling_fallback',
  }),
);

// iOS Universal Links association file (enabled once APPLE_TEAM_ID is configured)
app.get('/.well-known/apple-app-site-association', (c) => {
  const teamId = (c.env.APPLE_TEAM_ID ?? '').trim();
  const bundleId = (c.env.APPLE_BUNDLE_ID ?? '').trim();
  if (!teamId || !bundleId) {
    return c.json({ error: 'universal_links_not_configured' }, 404);
  }
  const appId = `${teamId}.${bundleId}`;
  return c.json(
    {
      applinks: {
        apps: [],
        details: [
          {
            appIDs: [appId],
            components: [
              { '/': '/invite/*' },
              { '/': '/k/*' },
            ],
          },
        ],
      },
    },
    200,
    {
      'content-type': 'application/json',
      'cache-control': 'public, max-age=3600',
    },
  );
});

// Public R2 image delivery (UUID keys are unguessable; cached at edge)
app.get('/images/:key{.+}', async (c) => {
  const key = c.req.param('key');
  const object = await c.env.IMAGES.get(key);
  if (!object) return c.json({ error: 'image_not_found' }, 404);
  const headers = new Headers();
  object.writeHttpMetadata(headers);
  headers.set('etag', object.httpEtag);
  headers.set('cache-control', 'public, max-age=31536000, immutable');
  return new Response(object.body, { headers });
});

// ---------- H5 Invite Landing Pages (No App Download Needed) ----------

async function handleInviteLanding(c: {
  req: { param: (k: string) => string; url: string };
  env: AppEnv;
  html: (body: string, status?: 200 | 404 | 410) => Response | Promise<Response>;
}) {
  const rawCode = c.req.param('code');
  const resolved = await resolveInviteByCode(c.env.DB, rawCode);
  if (!resolved.ok) {
    const msgMap: Record<string, string> = {
      invite_revoked: '厨房主人已撤销这条邀请链接，如需访问请联系对方重新分享。',
      invite_expired: '这条邀请链接已过期，请联系厨房主人获取新链接。',
      invite_exhausted: '这条邀请链接已达到使用次数上限。',
      invite_code_not_found: '找不到对应的厨房邀请，请核对链接或邀请码是否正确。',
    };
    return c.html(
      renderH5ErrorPage('邀请链接已失效', msgMap[resolved.error] ?? '邀请无效'),
      resolved.error === 'invite_code_not_found' ? 404 : 410,
    );
  }

  const kitchen = await c.env.DB.prepare(
    'SELECT id, name, description, cover_path, story, chef_bio, open_status, booking_hours, theme_id FROM kitchens WHERE id = ?',
  )
    .bind(resolved.invite.kitchenId)
    .first<{
      id: number;
      name: string;
      description: string;
      cover_path: string | null;
      story: string;
      chef_bio: string;
      open_status: string;
      booking_hours: string;
      theme_id: string;
    }>();
  if (!kitchen) {
    return c.html(renderH5ErrorPage('厨房不存在', '该厨房可能已被主人删除。'), 404);
  }

  if (resolved.invite.role === 'chef') {
    return c.html(
      renderH5ChefInvitePage({
        kitchenName: kitchen.name,
        inviteCode: resolved.invite.code,
        deepLink: `tablekin://join?code=${encodeURIComponent(resolved.invite.code)}`,
      }),
    );
  }

  const origin = resolvePublicOrigin(c.env, c.req.url);
  const coverUrl = kitchen.cover_path
    ? kitchen.cover_path.startsWith('http')
      ? kitchen.cover_path
      : `${origin}/images/${kitchen.cover_path}`
    : null;

  return c.html(
    renderH5OrderPage({
      inviteCode: resolved.invite.code,
      kitchenName: kitchen.name,
      kitchenDescription: kitchen.description,
      story: kitchen.story ?? '',
      chefBio: kitchen.chef_bio ?? '',
      openStatus: normalizeOpenStatus(kitchen.open_status),
      bookingHours: kitchen.booking_hours ?? '',
      themeId: normalizeThemeId(kitchen.theme_id),
      coverUrl,
    }),
  );
}

app.get('/invite/:code', (c) => handleInviteLanding(c));
app.get('/k/:code', (c) => handleInviteLanding(c));

// ---------- Scoped H5 Guest Session & Ordering APIs ----------

app.post('/h5/api/session', async (c) => {
  const ip = c.req.header('cf-connecting-ip') ?? 'unknown';
  const allowed = await checkRateLimit(c.env.DB, `h5_sess:${ip}`, 30, 600);
  if (!allowed) return c.json({ error: 'rate_limited' }, 429);

  const body = await c.req.json<{ code?: string; dinerName?: string }>().catch(() => ({}));
  const resolved = await resolveInviteByCode(c.env.DB, (body as { code?: string }).code ?? '');
  if (!resolved.ok) {
    return c.json({ error: resolved.error }, resolved.error === 'invite_code_not_found' ? 404 : 403);
  }
  if (resolved.invite.role !== 'guest') {
    return c.json({ error: 'chef_invite_requires_app' }, 403);
  }

  // Ensure an active kitchen_invite_links record exists (if user arrived via legacy code, materialize a link only for session binding? No — reject legacy unless inviteId exists, OR create a backing guest link? Better: for legacy code we still check kitchen_invites on every request!)
  // Wait: h5_guest_sessions.invite_id REFERENCES kitchen_invite_links(id).
  // So if a legacy kitchen_invites code is opened in H5, auto-sync a corresponding guest invite link row with the same code!
  let inviteId = resolved.invite.inviteId;
  if (inviteId == null) {
    const kitchen = await c.env.DB.prepare('SELECT owner_id FROM kitchens WHERE id = ?')
      .bind(resolved.invite.kitchenId)
      .first<{ owner_id: string }>();
    if (!kitchen) return c.json({ error: 'kitchen_not_found' }, 404);
    const ins = await c.env.DB.prepare(
      `INSERT INTO kitchen_invite_links (kitchen_id, code, role, scope, label, created_by, created_at)
       VALUES (?, ?, 'guest', 'h5_order', '默认食客邀请', ?, ?)
       ON CONFLICT(code) DO UPDATE SET code = excluded.code`,
    )
      .bind(resolved.invite.kitchenId, resolved.invite.code, kitchen.owner_id, nowIso())
      .run();
    const row = await c.env.DB.prepare('SELECT id FROM kitchen_invite_links WHERE code = ?')
      .bind(resolved.invite.code)
      .first<{ id: number }>();
    inviteId = row ? Number(row.id) : Number(ins.meta.last_row_id);
  }

  const dinerName = ((body as { dinerName?: string }).dinerName ?? '').trim().slice(0, 16) || '好友';
  const guestUserId = `h5_${crypto.randomUUID()}`;
  const sessionId = crypto.randomUUID();
  const now = nowIso();
  const expiresAt = new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString();

  await c.env.DB.batch([
    c.env.DB.prepare(
      `INSERT INTO users (id, display_name, is_guest, created_at) VALUES (?, ?, 1, ?)`,
    ).bind(guestUserId, dinerName, now),
    c.env.DB.prepare(
      `INSERT INTO h5_guest_sessions (id, invite_id, kitchen_id, guest_user_id, diner_name, expires_at, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?)`,
    ).bind(sessionId, inviteId, resolved.invite.kitchenId, guestUserId, dinerName, expiresAt, now),
  ]);

  const token = await signJwt(
    {
      sub: guestUserId,
      email: '',
      name: dinerName,
      scope: 'h5_guest',
      kitchenId: resolved.invite.kitchenId,
      inviteId,
      sessionId,
    },
    c.env.JWT_SECRET,
    60 * 60 * 24 * 7,
  );

  return c.json({ token, kitchenId: resolved.invite.kitchenId, dinerName, expiresAt }, 201);
});

app.use('/h5/api/*', async (c, next) => {
  if (c.req.path === '/h5/api/session') return next();

  const auth = c.req.header('Authorization') ?? '';
  const token = auth.startsWith('Bearer ') ? auth.slice(7).trim() : '';
  if (!token) return c.json({ error: 'not_signed_in' }, 401);

  const payload = await verifyJwt(token, c.env.JWT_SECRET);
  if (!payload || payload.scope !== 'h5_guest' || !payload.sessionId || !payload.inviteId || !payload.kitchenId) {
    return c.json({ error: 'session_expired' }, 401);
  }

  const session = await c.env.DB.prepare(
    `SELECT s.id, s.kitchen_id, s.guest_user_id, s.diner_name, s.expires_at, s.revoked_at,
            l.revoked_at AS invite_revoked_at, l.expires_at AS invite_expires_at, l.role AS invite_role
     FROM h5_guest_sessions s
     JOIN kitchen_invite_links l ON l.id = s.invite_id
     WHERE s.id = ? AND s.guest_user_id = ?`,
  )
    .bind(payload.sessionId, payload.sub)
    .first<{
      id: string;
      kitchen_id: number;
      guest_user_id: string;
      diner_name: string;
      expires_at: string;
      revoked_at: string | null;
      invite_revoked_at: string | null;
      invite_expires_at: string | null;
      invite_role: string;
    }>();

  if (!session) {
    return c.json({ error: 'session_expired' }, 401);
  }
  if (session.invite_revoked_at) return c.json({ error: 'invite_revoked' }, 403);
  if (session.invite_expires_at && session.invite_expires_at <= nowIso()) {
    return c.json({ error: 'invite_expired' }, 403);
  }
  if (session.revoked_at || session.expires_at <= nowIso()) {
    return c.json({ error: 'session_expired' }, 401);
  }
  if (normalizeRole(session.invite_role) !== 'guest') {
    return c.json({ error: 'forbidden' }, 403);
  }

  c.set('userId', session.guest_user_id);
  c.set('userEmail', '');
  c.set('userName', session.diner_name);
  c.set('h5SessionId', session.id);
  c.set('h5KitchenId', Number(session.kitchen_id));
  c.set('h5InviteId', payload.inviteId);
  await next();
});

app.get('/h5/api/menu', async (c) => {
  const kitchenId = c.get('h5KitchenId')!;
  const kitchen = await c.env.DB.prepare(
    'SELECT id, name, description, cover_path, story, chef_bio, open_status, booking_hours, theme_id, menu_style, inventory_mode, link_ingredients FROM kitchens WHERE id = ?',
  )
    .bind(kitchenId)
    .first<{
      id: number;
      name: string;
      description: string;
      cover_path: string | null;
      story: string;
      chef_bio: string;
      open_status: string;
      booking_hours: string;
      theme_id: string;
      menu_style: string;
      inventory_mode?: string;
      link_ingredients: number;
    }>();
  if (!kitchen) return c.json({ error: 'kitchen_not_found' }, 404);

  const cats = await c.env.DB.prepare(
    'SELECT * FROM categories WHERE kitchen_id = ? AND is_public = 1 ORDER BY sort_order ASC, id ASC',
  )
    .bind(kitchenId)
    .all<Record<string, unknown>>();
  const dishes = await c.env.DB.prepare(
    'SELECT * FROM dishes WHERE kitchen_id = ? AND is_public = 1 ORDER BY is_signature DESC, sort_order ASC, id ASC',
  )
    .bind(kitchenId)
    .all<Record<string, unknown>>();

  const origin = resolvePublicOrigin(c.env, c.req.url);
  const mappedDishes = dishes.results.map((r) => {
    const d = mapDishRow(r, { includePrivateRecipe: false });
    const coverUrl = d.image_path
      ? d.image_path.startsWith('http')
        ? d.image_path
        : `${origin}/images/${d.image_path}`
      : null;
    return { ...d, cover_url: coverUrl };
  });

  const availability = await computeDishAvailabilityMap(
    c.env.DB,
    kitchenId,
    normalizeInventoryMode(kitchen.inventory_mode, Number(kitchen.link_ingredients ?? 1) !== 0),
    mappedDishes.map((d) => d.id),
  );

  return c.json({
    kitchen: {
      id: kitchen.id,
      name: kitchen.name,
      description: kitchen.description,
      story: kitchen.story ?? '',
      chef_bio: kitchen.chef_bio ?? '',
      open_status: normalizeOpenStatus(kitchen.open_status),
      booking_hours: kitchen.booking_hours ?? '',
      theme_id: normalizeThemeId(kitchen.theme_id),
      menu_style: normalizeMenuStyle(kitchen.menu_style),
      cover_url: kitchen.cover_path
        ? kitchen.cover_path.startsWith('http')
          ? kitchen.cover_path
          : `${origin}/images/${kitchen.cover_path}`
        : null,
    },
    categories: cats.results.map(mapCategoryRow),
    dishes: mappedDishes,
    availability,
  });
});

app.post('/h5/api/orders', async (c) => {
  const uid = c.get('userId');
  const kitchenId = c.get('h5KitchenId')!;
  const sessionId = c.get('h5SessionId')!;

  const allowed = await checkRateLimit(c.env.DB, `h5_ord:${sessionId}`, 10, 3600);
  if (!allowed) return c.json({ error: 'rate_limited' }, 429);

  const body = await c.req.json<{
    clientRequestId?: string;
    items?: { dishId: number; quantity: number }[];
    dinerName?: string;
    note?: string;
    orderDate?: string;
    mealTimeType?: string;
    mealTimeStart?: string | null;
    mealTimeEnd?: string | null;
  }>();

  const result = await createOrderInternal(c.env, {
    clientRequestId: body.clientRequestId,
    uid,
    kitchenId,
    isManager: false,
    items: body.items ?? [],
    dinerName: (body.dinerName ?? '').trim() || c.get('userName') || '好友',
    note: (body.note ?? '').trim(),
    orderDate: body.orderDate || todayBeijingDate(),
    mealTimeType: body.mealTimeType || 'asap',
    mealTimeStart: body.mealTimeStart ?? null,
    mealTimeEnd: body.mealTimeEnd ?? null,
  });
  if (!result.ok) return c.json({ error: result.error }, result.status);
  return c.json({ order: result.order }, 201);
});

app.get('/h5/api/orders', async (c) => {
  const uid = c.get('userId');
  const kitchenId = c.get('h5KitchenId')!;
  const rows = await c.env.DB.prepare(
    'SELECT * FROM orders WHERE diner_id = ? AND kitchen_id = ? ORDER BY created_at DESC LIMIT 20',
  )
    .bind(uid, kitchenId)
    .all<Record<string, unknown>>();
  return c.json({ orders: await hydrateOrders(c.env.DB, rows.results) });
});

app.post('/h5/api/orders/:id/cancel', async (c) => {
  const uid = c.get('userId');
  const kitchenId = c.get('h5KitchenId')!;
  const id = Number(c.req.param('id'));
  const order = await c.env.DB.prepare('SELECT diner_id, kitchen_id, status FROM orders WHERE id = ?')
    .bind(id)
    .first<{ diner_id: string; kitchen_id: number; status: string }>();
  if (!order || order.kitchen_id !== kitchenId) return c.json({ error: 'order_not_found' }, 404);
  if (order.diner_id !== uid) return c.json({ error: 'forbidden' }, 403);
  if (order.status === 'accepted') return c.json({ error: 'order_already_accepted' }, 400);
  if (order.status !== 'pending') return c.json({ error: 'order_not_cancelable' }, 400);

  const res = await c.env.DB.prepare(
    `UPDATE orders SET status = 'cancelled', cancelled_at = ? WHERE id = ? AND status = 'pending'`,
  )
    .bind(nowIso(), id)
    .run();
  if ((res.meta.changes ?? 0) === 0) return c.json({ error: 'order_not_cancelable' }, 400);
  return c.json({ ok: true });
});

// ---------- Auth Endpoints ----------

app.post('/auth/signup', async (c) => {
  const body = await c.req.json<{ email?: string; password?: string; displayName?: string }>();
  const email = (body.email ?? '').trim().toLowerCase();
  const password = body.password ?? '';
  if (!email || !email.includes('@')) return c.json({ error: 'email_invalid' }, 400);
  if (password.length < 6) return c.json({ error: 'password_too_short' }, 400);

  const existing = await c.env.DB.prepare('SELECT id FROM users WHERE email = ?')
    .bind(email)
    .first();
  if (existing) return c.json({ error: 'email_already_registered' }, 409);

  const id = crypto.randomUUID();
  const displayName = (body.displayName ?? '').trim() || email.split('@')[0];
  const passwordHash = await hashPassword(password);
  await c.env.DB.prepare(
    'INSERT INTO users (id, email, password_hash, display_name, is_guest, created_at) VALUES (?, ?, ?, ?, 0, ?)',
  )
    .bind(id, email, passwordHash, displayName, nowIso())
    .run();

  return c.json(await issueAuthResponse(c.env, { id, email, display_name: displayName }), 201);
});

app.post('/auth/signin', async (c) => {
  const body = await c.req.json<{ email?: string; password?: string }>();
  const email = (body.email ?? '').trim().toLowerCase();
  const password = body.password ?? '';
  if (!email || !password) return c.json({ error: 'invalid_credentials' }, 400);

  const row = await c.env.DB.prepare(
    'SELECT id, email, password_hash, display_name FROM users WHERE email = ? AND is_guest = 0',
  )
    .bind(email)
    .first<{ id: string; email: string; password_hash: string | null; display_name: string }>();

  if (!row || !row.password_hash) return c.json({ error: 'invalid_credentials' }, 401);
  const ok = await verifyPassword(password, row.password_hash);
  if (!ok) return c.json({ error: 'invalid_credentials' }, 401);

  return c.json(await issueAuthResponse(c.env, row));
});

app.post('/auth/apple', async (c) => {
  const body = await c.req.json<{
    identityToken?: string;
    displayName?: string;
    email?: string;
  }>();
  const idToken = (body.identityToken ?? '').trim();
  if (!idToken) return c.json({ error: 'identity_token_required' }, 400);

  let claims: { sub: string; email?: string; emailVerified: boolean };
  try {
    claims = await verifyAppleIdentityToken(idToken, c.env.APPLE_BUNDLE_ID || '');
  } catch (e) {
    const errCode = e instanceof Error && e.message === 'oidc_not_configured' ? 'oidc_not_configured' : 'apple_token_invalid';
    console.error(JSON.stringify({ message: 'apple auth failed', error: String(e) }));
    return c.json({ error: errCode }, errCode === 'oidc_not_configured' ? 503 : 401);
  }

  let user = await c.env.DB.prepare('SELECT id, email, display_name FROM users WHERE apple_sub = ?')
    .bind(claims.sub)
    .first<{ id: string; email: string | null; display_name: string }>();

  const verifiedEmail = claims.emailVerified && claims.email ? claims.email.trim().toLowerCase() : null;
  if (!user && verifiedEmail) {
    user = await c.env.DB.prepare('SELECT id, email, display_name FROM users WHERE email = ? AND is_guest = 0')
      .bind(verifiedEmail)
      .first<{ id: string; email: string | null; display_name: string }>();
    if (user) {
      await c.env.DB.prepare('UPDATE users SET apple_sub = ? WHERE id = ?')
        .bind(claims.sub, user.id)
        .run();
    }
  }

  if (!user) {
    const id = crypto.randomUUID();
    const email = verifiedEmail ?? ((body.email ?? '').trim().toLowerCase() || null);
    const displayName = (body.displayName ?? '').trim() || (email ? email.split('@')[0] : '苹果用户');
    await c.env.DB.prepare(
      'INSERT INTO users (id, email, display_name, apple_sub, is_guest, created_at) VALUES (?, ?, ?, ?, 0, ?)',
    )
      .bind(id, verifiedEmail, displayName, claims.sub, nowIso())
      .run();
    user = { id, email: verifiedEmail, display_name: displayName };
  }

  return c.json(await issueAuthResponse(c.env, user));
});

app.post('/auth/google', async (c) => {
  const body = await c.req.json<{
    idToken?: string;
    displayName?: string;
    email?: string;
  }>();
  const idToken = (body.idToken ?? '').trim();
  if (!idToken) return c.json({ error: 'id_token_required' }, 400);

  let claims: { sub: string; email?: string; emailVerified: boolean; name?: string };
  try {
    claims = await verifyGoogleIdentityToken(idToken, c.env.GOOGLE_CLIENT_IDS || '');
  } catch (e) {
    const errCode = e instanceof Error && e.message === 'oidc_not_configured' ? 'oidc_not_configured' : 'google_token_invalid';
    console.error(JSON.stringify({ message: 'google auth failed', error: String(e) }));
    return c.json({ error: errCode }, errCode === 'oidc_not_configured' ? 503 : 401);
  }

  let user = await c.env.DB.prepare('SELECT id, email, display_name FROM users WHERE google_sub = ?')
    .bind(claims.sub)
    .first<{ id: string; email: string | null; display_name: string }>();

  const verifiedEmail = claims.emailVerified && claims.email ? claims.email.trim().toLowerCase() : null;
  if (!user && verifiedEmail) {
    user = await c.env.DB.prepare('SELECT id, email, display_name FROM users WHERE email = ? AND is_guest = 0')
      .bind(verifiedEmail)
      .first<{ id: string; email: string | null; display_name: string }>();
    if (user) {
      await c.env.DB.prepare('UPDATE users SET google_sub = ? WHERE id = ?')
        .bind(claims.sub, user.id)
        .run();
    }
  }

  if (!user) {
    const id = crypto.randomUUID();
    const displayName =
      (body.displayName ?? claims.name ?? '').trim() || (verifiedEmail ? verifiedEmail.split('@')[0] : 'Google 用户');
    await c.env.DB.prepare(
      'INSERT INTO users (id, email, display_name, google_sub, is_guest, created_at) VALUES (?, ?, ?, ?, 0, ?)',
    )
      .bind(id, verifiedEmail, displayName, claims.sub, nowIso())
      .run();
    user = { id, email: verifiedEmail, display_name: displayName };
  }

  return c.json(await issueAuthResponse(c.env, user));
});

// Cross-platform WeChat Mini-Program login (requires WECHAT_APP_ID & WECHAT_APP_SECRET)
app.post('/auth/wechat', async (c) => {
  const appId = (c.env.WECHAT_APP_ID ?? '').trim();
  const appSecret = (c.env.WECHAT_APP_SECRET ?? '').trim();
  if (!appId || !appSecret) {
    return c.json({ error: 'wechat_auth_not_configured' }, 503);
  }

  const body = await c.req.json<{ code?: string; displayName?: string }>();
  const code = (body.code ?? '').trim();
  if (!code) return c.json({ error: 'wechat_code_required' }, 400);

  const qs = new URLSearchParams({
    appid: appId,
    secret: appSecret,
    js_code: code,
    grant_type: 'authorization_code',
  });
  const wxRes = await fetch(`https://api.weixin.qq.com/sns/jscode2session?${qs.toString()}`);
  if (!wxRes.ok) return c.json({ error: 'wechat_auth_failed' }, 502);
  const wxData = (await wxRes.json()) as {
    openid?: string;
    unionid?: string;
    errcode?: number;
    errmsg?: string;
  };
  if (!wxData.openid || (wxData.errcode && wxData.errcode !== 0)) {
    return c.json({ error: 'wechat_code_invalid' }, 401);
  }

  let user: { id: string; email: string | null; display_name: string } | null = null;
  if (wxData.unionid) {
    user = await c.env.DB.prepare('SELECT id, email, display_name FROM users WHERE wechat_unionid = ?')
      .bind(wxData.unionid)
      .first();
  }
  if (!user) {
    user = await c.env.DB.prepare('SELECT id, email, display_name FROM users WHERE wechat_openid = ?')
      .bind(wxData.openid)
      .first();
    if (user && wxData.unionid) {
      await c.env.DB.prepare('UPDATE users SET wechat_unionid = ? WHERE id = ?')
        .bind(wxData.unionid, user.id)
        .run();
    }
  }

  if (!user) {
    const id = crypto.randomUUID();
    const displayName = (body.displayName ?? '').trim() || '微信好友';
    await c.env.DB.prepare(
      `INSERT INTO users (id, display_name, wechat_openid, wechat_unionid, is_guest, created_at)
       VALUES (?, ?, ?, ?, 0, ?)`,
    )
      .bind(id, displayName, wxData.openid, wxData.unionid ?? null, nowIso())
      .run();
    user = { id, email: null, display_name: displayName };
  }

  return c.json(await issueAuthResponse(c.env, user));
});

// ---------- Auth Middleware for Protected User Routes ----------

app.use('/api/*', async (c, next) => {
  const auth = c.req.header('Authorization') ?? '';
  const token = auth.startsWith('Bearer ') ? auth.slice(7).trim() : '';
  if (!token) return c.json({ error: 'not_signed_in' }, 401);
  const payload = await verifyJwt(token, c.env.JWT_SECRET);
  if (!payload) return c.json({ error: 'session_expired' }, 401);
  if ((payload.scope ?? 'user') !== 'user') {
    return c.json({ error: 'forbidden' }, 403);
  }
  c.set('userId', payload.sub);
  c.set('userEmail', payload.email);
  c.set('userName', payload.name);
  await next();
});

app.get('/api/auth/me', async (c) => {
  const uid = c.get('userId');
  const row = await c.env.DB.prepare(
    'SELECT id, email, display_name, apple_sub, google_sub, wechat_openid FROM users WHERE id = ? AND is_guest = 0',
  )
    .bind(uid)
    .first<{
      id: string;
      email: string | null;
      display_name: string;
      apple_sub: string | null;
      google_sub: string | null;
      wechat_openid: string | null;
    }>();
  if (!row) return c.json({ error: 'not_signed_in' }, 401);
  return c.json({
    user: {
      id: row.id,
      email: row.email ?? '',
      displayName: row.display_name,
      linkedProviders: {
        email: Boolean(row.email),
        apple: Boolean(row.apple_sub),
        google: Boolean(row.google_sub),
        wechat: Boolean(row.wechat_openid),
      },
    },
  });
});

// Cross-platform identity linking: generate a 10-minute one-time code to bind another device/provider
app.post('/api/auth/link-code', async (c) => {
  const uid = c.get('userId');
  const code = generateInviteCode(8);
  const now = nowIso();
  const expiresAt = new Date(Date.now() + 10 * 60 * 1000).toISOString();
  await c.env.DB.prepare(
    'INSERT INTO account_link_codes (code, user_id, expires_at, created_at) VALUES (?, ?, ?, ?)',
  )
    .bind(code, uid, expiresAt, now)
    .run();
  return c.json({ code, expires_at: expiresAt }, 201);
});

// Claim a link code from another login (e.g. WeChat -> iOS primary user) to unify identity without duplicates
app.post('/api/auth/link-claim', async (c) => {
  const currentUid = c.get('userId');
  const body = await c.req.json<{ code?: string }>();
  const code = (body.code ?? '').trim().toUpperCase();
  if (!code) return c.json({ error: 'link_code_invalid' }, 400);

  const linkRow = await c.env.DB.prepare(
    'SELECT code, user_id, expires_at, consumed_at FROM account_link_codes WHERE UPPER(code) = ?',
  )
    .bind(code)
    .first<{ code: string; user_id: string; expires_at: string; consumed_at: string | null }>();
  if (!linkRow || linkRow.consumed_at || linkRow.expires_at <= nowIso()) {
    return c.json({ error: 'link_code_invalid' }, 400);
  }
  const targetUid = linkRow.user_id;
  if (targetUid === currentUid) {
    return c.json({ error: 'cannot_link_same_account' }, 400);
  }

  const [sourceUser, targetUser] = await Promise.all([
    c.env.DB.prepare('SELECT * FROM users WHERE id = ?')
      .bind(currentUid)
      .first<Record<string, unknown>>(),
    c.env.DB.prepare('SELECT * FROM users WHERE id = ?')
      .bind(targetUid)
      .first<Record<string, unknown>>(),
  ]);
  if (!sourceUser || !targetUser) return c.json({ error: 'not_signed_in' }, 401);

  // Prevent clobbering already-bound conflicting providers
  if (sourceUser.apple_sub && targetUser.apple_sub && sourceUser.apple_sub !== targetUser.apple_sub) {
    return c.json({ error: 'provider_already_bound' }, 409);
  }
  if (sourceUser.google_sub && targetUser.google_sub && sourceUser.google_sub !== targetUser.google_sub) {
    return c.json({ error: 'provider_already_bound' }, 409);
  }
  if (sourceUser.wechat_openid && targetUser.wechat_openid && sourceUser.wechat_openid !== targetUser.wechat_openid) {
    return c.json({ error: 'provider_already_bound' }, 409);
  }

  const now = nowIso();
  const stmts: D1PreparedStatement[] = [
    c.env.DB.prepare('UPDATE account_link_codes SET consumed_at = ? WHERE code = ?').bind(now, linkRow.code),
    // Migrate kitchens, memberships (avoiding duplicates), orders, ratings, notifications, push tokens
    c.env.DB.prepare('UPDATE kitchens SET owner_id = ? WHERE owner_id = ?').bind(targetUid, currentUid),
    c.env.DB.prepare(
      `DELETE FROM kitchen_members WHERE user_id = ? AND kitchen_id IN (SELECT kitchen_id FROM kitchen_members WHERE user_id = ?)`,
    ).bind(currentUid, targetUid),
    c.env.DB.prepare('UPDATE kitchen_members SET user_id = ? WHERE user_id = ?').bind(targetUid, currentUid),
    c.env.DB.prepare('UPDATE orders SET diner_id = ? WHERE diner_id = ?').bind(targetUid, currentUid),
    c.env.DB.prepare('UPDATE orders SET owner_id = ? WHERE owner_id = ?').bind(targetUid, currentUid),
    c.env.DB.prepare('UPDATE dish_ratings SET user_id = ? WHERE user_id = ?').bind(targetUid, currentUid),
    c.env.DB.prepare('UPDATE notifications SET user_id = ? WHERE user_id = ?').bind(targetUid, currentUid),
    c.env.DB.prepare('UPDATE device_push_tokens SET user_id = ? WHERE user_id = ?').bind(targetUid, currentUid),
    c.env.DB.prepare('UPDATE kitchen_invite_links SET created_by = ? WHERE created_by = ?').bind(targetUid, currentUid),
    // Clear unique provider columns on source before moving them to target
    c.env.DB.prepare(
      'UPDATE users SET email = NULL, apple_sub = NULL, google_sub = NULL, wechat_openid = NULL, wechat_unionid = NULL WHERE id = ?',
    ).bind(currentUid),
    c.env.DB.prepare(
      `UPDATE users SET
         email = COALESCE(email, ?),
         password_hash = COALESCE(password_hash, ?),
         apple_sub = COALESCE(apple_sub, ?),
         google_sub = COALESCE(google_sub, ?),
         wechat_openid = COALESCE(wechat_openid, ?),
         wechat_unionid = COALESCE(wechat_unionid, ?)
       WHERE id = ?`,
    ).bind(
      sourceUser.email ?? null,
      sourceUser.password_hash ?? null,
      sourceUser.apple_sub ?? null,
      sourceUser.google_sub ?? null,
      sourceUser.wechat_openid ?? null,
      sourceUser.wechat_unionid ?? null,
      targetUid,
    ),
    c.env.DB.prepare('DELETE FROM users WHERE id = ?').bind(currentUid),
  ];
  await c.env.DB.batch(stmts);

  const unified = await c.env.DB.prepare('SELECT id, email, display_name FROM users WHERE id = ?')
    .bind(targetUid)
    .first<{ id: string; email: string | null; display_name: string }>();
  return c.json(await issueAuthResponse(c.env, unified!));
});

// Device push token registration (APNs / WeChat prep)
app.post('/api/push-tokens', async (c) => {
  const uid = c.get('userId');
  const body = await c.req.json<{ platform?: string; token?: string; environment?: string }>();
  const platform = (body.platform ?? '').trim().toLowerCase();
  const token = (body.token ?? '').trim();
  const environment = (body.environment ?? 'production').trim().toLowerCase();
  if (!['ios', 'wechat', 'web'].includes(platform) || !token) {
    return c.json({ error: 'invalid_push_token' }, 400);
  }
  await c.env.DB.prepare(
    `INSERT INTO device_push_tokens (user_id, platform, token, environment, updated_at)
     VALUES (?, ?, ?, ?, ?)
     ON CONFLICT(platform, token) DO UPDATE SET user_id = excluded.user_id, environment = excluded.environment, updated_at = excluded.updated_at`,
  )
    .bind(uid, platform, token, environment, nowIso())
    .run();
  return c.json({ ok: true, apnsEnabled: isApnsEnabled(c.env) });
});

app.delete('/api/push-tokens', async (c) => {
  const uid = c.get('userId');
  const body = await c.req.json<{ platform?: string; token?: string }>().catch(() => ({}));
  const token = ((body as { token?: string }).token ?? '').trim();
  if (token) {
    await c.env.DB.prepare('DELETE FROM device_push_tokens WHERE user_id = ? AND token = ?')
      .bind(uid, token)
      .run();
  } else {
    await c.env.DB.prepare('DELETE FROM device_push_tokens WHERE user_id = ?').bind(uid).run();
  }
  return c.json({ ok: true });
});

// App Store Guideline 5.1.1(v): self-service account & associated data deletion
app.delete('/api/auth/account', async (c) => {
  const uid = c.get('userId');

  const coverRows = await c.env.DB.prepare(
    'SELECT cover_path FROM kitchens WHERE owner_id = ? AND cover_path IS NOT NULL',
  )
    .bind(uid)
    .all<{ cover_path: string }>();
  const dishRows = await c.env.DB.prepare('SELECT image_paths FROM dishes WHERE owner_id = ?')
    .bind(uid)
    .all<{ image_paths: string }>();

  const keysToDelete: string[] = [];
  for (const r of coverRows.results) {
    if (r.cover_path) keysToDelete.push(r.cover_path);
  }
  for (const r of dishRows.results) {
    for (const p of parseJsonArray(r.image_paths)) {
      if (p) keysToDelete.push(p);
    }
  }

  await c.env.DB.prepare('PRAGMA foreign_keys = ON').run();
  await c.env.DB.prepare('DELETE FROM users WHERE id = ?').bind(uid).run();

  if (keysToDelete.length > 0) {
    c.executionCtx.waitUntil(Promise.allSettled(keysToDelete.map((k) => c.env.IMAGES.delete(k))));
  }
  return c.json({ ok: true });
});

// ---------- Kitchens ----------

app.get('/api/kitchens/mine', async (c) => {
  const uid = c.get('userId');
  const rows = await c.env.DB.prepare(
    `SELECT k.*, m.id AS member_id, m.role AS role, m.nickname AS my_nickname
     FROM kitchen_members m
     JOIN kitchens k ON k.id = m.kitchen_id
     WHERE m.user_id = ?
     ORDER BY m.id ASC`,
  )
    .bind(uid)
    .all<Record<string, unknown>>();
  return c.json({ kitchens: rows.results.map(mapKitchenRow) });
});

app.get('/api/kitchens/search', async (c) => {
  const uid = c.get('userId');
  const kw = (c.req.query('keyword') ?? '').trim();
  const allowPublic = isPublicEnabled(c.env);

  let rows: D1Result<Record<string, unknown>>;
  if (allowPublic) {
    if (kw) {
      rows = await c.env.DB.prepare(
        `SELECT k.*, m.id AS member_id, m.role AS role, m.nickname AS my_nickname
         FROM kitchens k
         LEFT JOIN kitchen_members m ON m.kitchen_id = k.id AND m.user_id = ?
         WHERE (k.is_public = 1 OR m.id IS NOT NULL)
           AND (k.name LIKE ? OR k.description LIKE ?)
         ORDER BY k.created_at DESC
         LIMIT 30`,
      )
        .bind(uid, `%${kw}%`, `%${kw}%`)
        .all<Record<string, unknown>>();
    } else {
      rows = await c.env.DB.prepare(
        `SELECT k.*, m.id AS member_id, m.role AS role, m.nickname AS my_nickname
         FROM kitchens k
         LEFT JOIN kitchen_members m ON m.kitchen_id = k.id AND m.user_id = ?
         WHERE k.is_public = 1
         ORDER BY k.created_at DESC
         LIMIT 30`,
      )
        .bind(uid)
        .all<Record<string, unknown>>();
    }
  } else {
    if (kw) {
      rows = await c.env.DB.prepare(
        `SELECT k.*, m.id AS member_id, m.role AS role, m.nickname AS my_nickname
         FROM kitchen_members m
         JOIN kitchens k ON k.id = m.kitchen_id
         WHERE m.user_id = ?
           AND (k.name LIKE ? OR k.description LIKE ?)
         ORDER BY m.id ASC
         LIMIT 30`,
      )
        .bind(uid, `%${kw}%`, `%${kw}%`)
        .all<Record<string, unknown>>();
    } else {
      rows = await c.env.DB.prepare(
        `SELECT k.*, m.id AS member_id, m.role AS role, m.nickname AS my_nickname
         FROM kitchen_members m
         JOIN kitchens k ON k.id = m.kitchen_id
         WHERE m.user_id = ?
         ORDER BY m.id ASC
         LIMIT 30`,
      )
        .bind(uid)
        .all<Record<string, unknown>>();
    }
  }

  return c.json({ kitchens: rows.results.map(mapKitchenRow) });
});

app.post('/api/kitchens/public-dish-counts', async (c) => {
  const uid = c.get('userId');
  const body = await c.req.json<{ kitchenIds?: number[] }>();
  const ids = (body.kitchenIds ?? []).map(Number).filter(Number.isFinite);
  if (ids.length === 0) return c.json({ counts: {} });

  const allowPublic = isPublicEnabled(c.env);
  const placeholders = ids.map(() => '?').join(',');
  const rows = allowPublic
    ? await c.env.DB.prepare(
        `SELECT d.kitchen_id, COUNT(*) AS cnt
         FROM dishes d
         JOIN kitchens k ON k.id = d.kitchen_id
         LEFT JOIN kitchen_members m ON m.kitchen_id = d.kitchen_id AND m.user_id = ?
         WHERE d.kitchen_id IN (${placeholders})
           AND d.is_available = 1
           AND (
             (m.role IN ('owner', 'chef', 'member'))
             OR (m.id IS NOT NULL AND d.is_public = 1)
             OR (k.is_public = 1 AND d.is_public = 1)
           )
         GROUP BY d.kitchen_id`,
      )
        .bind(uid, ...ids)
        .all<{ kitchen_id: number; cnt: number }>()
    : await c.env.DB.prepare(
        `SELECT d.kitchen_id, COUNT(*) AS cnt
         FROM dishes d
         JOIN kitchen_members m ON m.kitchen_id = d.kitchen_id AND m.user_id = ?
         WHERE d.kitchen_id IN (${placeholders})
           AND d.is_available = 1
           AND (m.role IN ('owner', 'chef', 'member') OR d.is_public = 1)
         GROUP BY d.kitchen_id`,
      )
        .bind(uid, ...ids)
        .all<{ kitchen_id: number; cnt: number }>();

  const counts: Record<string, number> = {};
  for (const id of ids) counts[String(id)] = 0;
  for (const r of rows.results) counts[String(r.kitchen_id)] = Number(r.cnt);
  return c.json({ counts });
});

// Badges restricted strictly to kitchens where the caller is owner/chef
app.get('/api/kitchens/badges', async (c) => {
  const uid = c.get('userId');
  const rawIds = (c.req.query('kitchenIds') ?? '')
    .split(',')
    .map((s) => Number(s.trim()))
    .filter(Number.isFinite);
  if (rawIds.length === 0) return c.json({ badges: {} });

  const placeholders = rawIds.map(() => '?').join(',');
  const managedRows = await c.env.DB.prepare(
    `SELECT kitchen_id FROM kitchen_members
     WHERE user_id = ? AND role IN ('owner', 'chef', 'member') AND kitchen_id IN (${placeholders})`,
  )
    .bind(uid, ...rawIds)
    .all<{ kitchen_id: number }>();
  const allowedIds = managedRows.results.map((r) => Number(r.kitchen_id));

  const badges: Record<string, { pending: number; alerts: number }> = {};
  for (const id of allowedIds) badges[String(id)] = { pending: 0, alerts: 0 };
  if (allowedIds.length === 0) return c.json({ badges });

  const allowedPh = allowedIds.map(() => '?').join(',');
  const pendingRows = await c.env.DB.prepare(
    `SELECT kitchen_id, COUNT(*) AS cnt FROM orders
     WHERE kitchen_id IN (${allowedPh}) AND status = 'pending'
     GROUP BY kitchen_id`,
  )
    .bind(...allowedIds)
    .all<{ kitchen_id: number; cnt: number }>();

  const alertRows = await c.env.DB.prepare(
    `SELECT kitchen_id, COUNT(*) AS cnt FROM shortage_alerts
     WHERE kitchen_id IN (${allowedPh}) AND is_read = 0
     GROUP BY kitchen_id`,
  )
    .bind(...allowedIds)
    .all<{ kitchen_id: number; cnt: number }>();

  for (const r of pendingRows.results) badges[String(r.kitchen_id)].pending = Number(r.cnt);
  for (const r of alertRows.results) badges[String(r.kitchen_id)].alerts = Number(r.cnt);
  return c.json({ badges });
});

app.get('/api/kitchens/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  if (!(await canViewKitchen(c.env, id, uid))) return c.json({ error: 'kitchen_not_found' }, 404);

  const row = await c.env.DB.prepare(
    `SELECT k.*, m.id AS member_id, m.role AS role, m.nickname AS my_nickname
     FROM kitchens k
     LEFT JOIN kitchen_members m ON m.kitchen_id = k.id AND m.user_id = ?
     WHERE k.id = ?`,
  )
    .bind(uid, id)
    .first<Record<string, unknown>>();
  if (!row) return c.json({ error: 'kitchen_not_found' }, 404);
  return c.json({ kitchen: mapKitchenRow(row) });
});

// Safe derived dish availability endpoint for guests & diners (never exposes raw stock or recipes)
app.get('/api/kitchens/:id/availability', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  if (!(await canViewKitchen(c.env, id, uid))) return c.json({ error: 'forbidden' }, 403);

  const kitchen = await c.env.DB.prepare('SELECT link_ingredients, inventory_mode FROM kitchens WHERE id = ?')
    .bind(id)
    .first<{ link_ingredients: number; inventory_mode?: string }>();
  if (!kitchen) return c.json({ error: 'kitchen_not_found' }, 404);

  const membership = await getMembership(c.env.DB, id, uid);
  const canManage = membership?.canManage === true;
  const dishRows = await c.env.DB.prepare(
    `SELECT id FROM dishes WHERE kitchen_id = ? ${canManage ? '' : 'AND is_public = 1'}`,
  )
    .bind(id)
    .all<{ id: number }>();

  const availability = await computeDishAvailabilityMap(
    c.env.DB,
    id,
    normalizeInventoryMode(kitchen.inventory_mode, Number(kitchen.link_ingredients ?? 1) !== 0),
    dishRows.results.map((r) => Number(r.id)),
  );
  return c.json({ availability });
});

app.post('/api/kitchens', async (c) => {
  const uid = c.get('userId');
  const body = await c.req.json<{
    name?: string;
    description?: string;
    coverPath?: string | null;
    avatarPath?: string | null;
    themeId?: string;
    story?: string;
    chefBio?: string;
    openStatus?: string;
    bookingHours?: string;
    menuStyle?: string;
    inventoryMode?: string;
    isPublic?: boolean;
    linkIngredients?: boolean;
    nickname?: string;
  }>();
  const name = (body.name ?? '').trim();
  if (!name) return c.json({ error: 'kitchen_name_required' }, 400);
  if (name.length > 30) return c.json({ error: 'kitchen_name_too_long' }, 400);

  // New kitchens default to private (is_public = 0) unless public mode is explicitly enabled and requested
  const isPublic = isPublicEnabled(c.env) ? (body.isPublic ?? false) : false;
  const inventoryMode = body.inventoryMode
    ? normalizeInventoryMode(body.inventoryMode, body.linkIngredients ?? true)
    : (body.linkIngredients === false ? 'light' : 'exact');
  const linkIngredients = inventoryMode !== 'light';
  const themeId = normalizeThemeId(body.themeId);
  if (isPlusTheme(themeId)) {
    const ent = await getUserEntitlement(c.env.DB, uid, resolveAiConfig(c.env).dailyQuota);
    if (!ent.isPlus) {
      return c.json({ error: 'entitlement_required', required_plan: 'plus', theme_id: themeId }, 403);
    }
  }
  const openStatus = normalizeOpenStatus(body.openStatus);
  const menuStyle = normalizeMenuStyle(body.menuStyle);
  const now = nowIso();
  const nick = (body.nickname ?? '').trim() || c.get('userName') || '主厨';

  const insertRes = await c.env.DB.prepare(
    `INSERT INTO kitchens
     (owner_id, name, description, cover_path, avatar_path, theme_id, story, chef_bio, open_status, booking_hours, menu_style, inventory_mode, is_public, link_ingredients, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
  )
    .bind(
      uid,
      name,
      (body.description ?? '').trim(),
      body.coverPath && body.coverPath.trim() ? body.coverPath.trim() : null,
      body.avatarPath && body.avatarPath.trim() ? body.avatarPath.trim() : null,
      themeId,
      (body.story ?? '').trim().slice(0, 300),
      (body.chefBio ?? '').trim().slice(0, 120),
      openStatus,
      (body.bookingHours ?? '').trim().slice(0, 80),
      menuStyle,
      inventoryMode,
      isPublic ? 1 : 0,
      linkIngredients ? 1 : 0,
      now,
    )
    .run();
  const kitchenId = Number(insertRes.meta.last_row_id);
  const defaultCode = generateInviteCode();

  await c.env.DB.batch([
    c.env.DB.prepare(
      `INSERT INTO kitchen_members (kitchen_id, user_id, role, nickname, created_at)
       VALUES (?, ?, 'owner', ?, ?)`,
    ).bind(kitchenId, uid, nick, now),
    c.env.DB.prepare(
      `INSERT INTO kitchen_invites (kitchen_id, invite_code, created_at)
       VALUES (?, ?, ?)`,
    ).bind(kitchenId, defaultCode, now),
    c.env.DB.prepare(
      `INSERT INTO kitchen_invite_links (kitchen_id, code, role, scope, label, created_by, created_at)
       VALUES (?, ?, 'guest', 'h5_order', '亲友点菜邀请', ?, ?)`,
    ).bind(kitchenId, defaultCode, uid, now),
  ]);

  const row = await c.env.DB.prepare(
    `SELECT k.*, m.id AS member_id, m.role AS role, m.nickname AS my_nickname
     FROM kitchens k
     LEFT JOIN kitchen_members m ON m.kitchen_id = k.id AND m.user_id = ?
     WHERE k.id = ?`,
  )
    .bind(uid, kitchenId)
    .first<Record<string, unknown>>();
  return c.json({ kitchen: mapKitchenRow(row!) }, 201);
});

app.patch('/api/kitchens/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const existing = await c.env.DB.prepare('SELECT * FROM kitchens WHERE id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  if (!existing) return c.json({ error: 'kitchen_not_found' }, 404);
  if (String(existing.owner_id) !== uid) return c.json({ error: 'forbidden' }, 403);

  const body = await c.req.json<{
    name?: string;
    description?: string;
    isPublic?: boolean;
    linkIngredients?: boolean;
    coverPath?: string | null;
    clearCover?: boolean;
    avatarPath?: string | null;
    clearAvatar?: boolean;
    themeId?: string;
    story?: string;
    chefBio?: string;
    openStatus?: string;
    bookingHours?: string;
    menuStyle?: string;
    inventoryMode?: string;
  }>();

  const name = (body.name ?? String(existing.name)).trim();
  if (!name) return c.json({ error: 'kitchen_name_required' }, 400);
  if (name.length > 30) return c.json({ error: 'kitchen_name_too_long' }, 400);

  const description = (body.description ?? String(existing.description ?? '')).trim();
  const isPublic = isPublicEnabled(c.env)
    ? body.isPublic != null
      ? body.isPublic
      : Number(existing.is_public) !== 0
    : Number(existing.is_public) !== 0;
  const existingMode = normalizeInventoryMode(
    existing.inventory_mode,
    Number(existing.link_ingredients ?? 1) !== 0,
  );
  const inventoryMode =
    body.inventoryMode !== undefined
      ? normalizeInventoryMode(body.inventoryMode, true)
      : body.linkIngredients !== undefined
        ? body.linkIngredients
          ? (existingMode === 'light' ? 'exact' : existingMode)
          : 'light'
        : existingMode;
  const linkIngredients = inventoryMode !== 'light';
  let coverPath = existing.cover_path ? String(existing.cover_path) : null;
  if (body.clearCover) {
    coverPath = null;
  } else if (body.coverPath !== undefined) {
    coverPath = body.coverPath && body.coverPath.trim() ? body.coverPath.trim() : null;
  }
  let avatarPath = existing.avatar_path ? String(existing.avatar_path) : null;
  if (body.clearAvatar) {
    avatarPath = null;
  } else if (body.avatarPath !== undefined) {
    avatarPath = body.avatarPath && body.avatarPath.trim() ? body.avatarPath.trim() : null;
  }
  const existingThemeId = normalizeThemeId(existing.theme_id);
  const themeId = body.themeId !== undefined ? normalizeThemeId(body.themeId) : existingThemeId;
  if (body.themeId !== undefined && themeId !== existingThemeId && isPlusTheme(themeId)) {
    const ent = await getUserEntitlement(c.env.DB, uid, resolveAiConfig(c.env).dailyQuota);
    if (!ent.isPlus) {
      return c.json({ error: 'entitlement_required', required_plan: 'plus', theme_id: themeId }, 403);
    }
  }
  const story = body.story !== undefined ? body.story.trim().slice(0, 300) : String(existing.story ?? '');
  const chefBio = body.chefBio !== undefined ? body.chefBio.trim().slice(0, 120) : String(existing.chef_bio ?? '');
  const openStatus =
    body.openStatus !== undefined ? normalizeOpenStatus(body.openStatus) : normalizeOpenStatus(existing.open_status);
  const bookingHours =
    body.bookingHours !== undefined ? body.bookingHours.trim().slice(0, 80) : String(existing.booking_hours ?? '');
  const menuStyle =
    body.menuStyle !== undefined ? normalizeMenuStyle(body.menuStyle) : normalizeMenuStyle(existing.menu_style);

  await c.env.DB.prepare(
    `UPDATE kitchens
     SET name = ?, description = ?, is_public = ?, link_ingredients = ?, inventory_mode = ?,
         cover_path = ?, avatar_path = ?, theme_id = ?, story = ?, chef_bio = ?,
         open_status = ?, booking_hours = ?, menu_style = ?
     WHERE id = ?`,
  )
    .bind(
      name,
      description,
      isPublic ? 1 : 0,
      linkIngredients ? 1 : 0,
      inventoryMode,
      coverPath,
      avatarPath,
      themeId,
      story,
      chefBio,
      openStatus,
      bookingHours,
      menuStyle,
      id,
    )
    .run();

  const row = await c.env.DB.prepare(
    `SELECT k.*, m.id AS member_id, m.role AS role, m.nickname AS my_nickname
     FROM kitchens k
     LEFT JOIN kitchen_members m ON m.kitchen_id = k.id AND m.user_id = ?
     WHERE k.id = ?`,
  )
    .bind(uid, id)
    .first<Record<string, unknown>>();
  return c.json({ kitchen: mapKitchenRow(row!) });
});

// Quick operating-status toggle for owner & chef
app.patch('/api/kitchens/:id/status', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const m = await getMembership(c.env.DB, id, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{ openStatus?: string; bookingHours?: string }>();
  if (!body.openStatus || !VALID_OPEN_STATUSES.has(body.openStatus.trim())) {
    return c.json({ error: 'invalid_open_status' }, 400);
  }
  const openStatus = body.openStatus.trim();
  if (body.bookingHours !== undefined) {
    await c.env.DB.prepare('UPDATE kitchens SET open_status = ?, booking_hours = ? WHERE id = ?')
      .bind(openStatus, body.bookingHours.trim().slice(0, 80), id)
      .run();
  } else {
    await c.env.DB.prepare('UPDATE kitchens SET open_status = ? WHERE id = ?')
      .bind(openStatus, id)
      .run();
  }

  const row = await c.env.DB.prepare(
    `SELECT k.*, m.id AS member_id, m.role AS role, m.nickname AS my_nickname
     FROM kitchens k
     LEFT JOIN kitchen_members m ON m.kitchen_id = k.id AND m.user_id = ?
     WHERE k.id = ?`,
  )
    .bind(uid, id)
    .first<Record<string, unknown>>();
  return c.json({ kitchen: mapKitchenRow(row!) });
});

// Phase 4: Switch kitchen inventory mode ('light' | 'smart' | 'exact') — owner only
app.patch('/api/kitchens/:id/inventory-mode', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const existing = await c.env.DB.prepare('SELECT owner_id FROM kitchens WHERE id = ?')
    .bind(id)
    .first<{ owner_id: string }>();
  if (!existing) return c.json({ error: 'kitchen_not_found' }, 404);
  if (existing.owner_id !== uid) return c.json({ error: 'not_kitchen_owner' }, 403);

  const body = await c.req.json<{ inventoryMode?: string }>();
  const raw = (body.inventoryMode ?? '').trim().toLowerCase();
  if (!['light', 'smart', 'exact'].includes(raw)) {
    return c.json({ error: 'invalid_inventory_mode' }, 400);
  }
  const linkIng = raw !== 'light' ? 1 : 0;
  await c.env.DB.prepare('UPDATE kitchens SET inventory_mode = ?, link_ingredients = ? WHERE id = ?')
    .bind(raw, linkIng, id)
    .run();

  const row = await c.env.DB.prepare(
    `SELECT k.*, m.id AS member_id, m.role AS role, m.nickname AS my_nickname
     FROM kitchens k
     LEFT JOIN kitchen_members m ON m.kitchen_id = k.id AND m.user_id = ?
     WHERE k.id = ?`,
  )
    .bind(uid, id)
    .first<Record<string, unknown>>();
  return c.json({ kitchen: mapKitchenRow(row!) });
});

app.delete('/api/kitchens/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const existing = await c.env.DB.prepare('SELECT owner_id FROM kitchens WHERE id = ?')
    .bind(id)
    .first<{ owner_id: string }>();
  if (!existing) return c.json({ error: 'kitchen_not_found' }, 404);
  if (existing.owner_id !== uid) return c.json({ error: 'forbidden' }, 403);

  await c.env.DB.prepare('PRAGMA foreign_keys = ON').run();
  await c.env.DB.prepare('DELETE FROM kitchens WHERE id = ?').bind(id).run();
  return c.json({ ok: true });
});

// ---------- Invites (Legacy + Scoped Role/Expirable/Revocable Links) & Members ----------

// Owner-only legacy invite code fetch
app.get('/api/kitchens/:id/invite', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const k = await c.env.DB.prepare('SELECT owner_id FROM kitchens WHERE id = ?')
    .bind(id)
    .first<{ owner_id: string }>();
  if (!k) return c.json({ error: 'kitchen_not_found' }, 404);
  if (k.owner_id !== uid) return c.json({ error: 'not_kitchen_owner' }, 403);

  let inv = await c.env.DB.prepare('SELECT * FROM kitchen_invites WHERE kitchen_id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  if (!inv) {
    const code = generateInviteCode();
    const now = nowIso();
    await c.env.DB.batch([
      c.env.DB.prepare(
        'INSERT INTO kitchen_invites (kitchen_id, invite_code, created_at) VALUES (?, ?, ?)',
      ).bind(id, code, now),
      c.env.DB.prepare(
        `INSERT INTO kitchen_invite_links (kitchen_id, code, role, scope, label, created_by, created_at)
         VALUES (?, ?, 'guest', 'h5_order', '亲友点菜邀请', ?, ?)`,
      ).bind(id, code, uid, now),
    ]);
    inv = { kitchen_id: id, invite_code: code, created_at: now, rotated_at: null };
  }
  return c.json({ invite: inv });
});

app.post('/api/kitchens/:id/invite/reset', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const k = await c.env.DB.prepare('SELECT owner_id FROM kitchens WHERE id = ?')
    .bind(id)
    .first<{ owner_id: string }>();
  if (!k || k.owner_id !== uid) return c.json({ error: 'not_kitchen_owner' }, 403);

  const oldInv = await c.env.DB.prepare('SELECT invite_code FROM kitchen_invites WHERE kitchen_id = ?')
    .bind(id)
    .first<{ invite_code: string }>();
  const code = generateInviteCode();
  const now = nowIso();

  const stmts: D1PreparedStatement[] = [
    c.env.DB.prepare(
      `INSERT INTO kitchen_invites (kitchen_id, invite_code, created_at, rotated_at)
       VALUES (?, ?, ?, ?)
       ON CONFLICT(kitchen_id) DO UPDATE SET invite_code = excluded.invite_code, rotated_at = excluded.rotated_at`,
    ).bind(id, code, now, now),
    c.env.DB.prepare(
      `INSERT INTO kitchen_invite_links (kitchen_id, code, role, scope, label, created_by, created_at)
       VALUES (?, ?, 'guest', 'h5_order', '亲友点菜邀请', ?, ?)`,
    ).bind(id, code, uid, now),
  ];
  if (oldInv?.invite_code) {
    stmts.push(
      c.env.DB.prepare(
        'UPDATE kitchen_invite_links SET revoked_at = ? WHERE kitchen_id = ? AND code = ? AND revoked_at IS NULL',
      ).bind(now, id, oldInv.invite_code),
    );
  }
  await c.env.DB.batch(stmts);

  const inv = await c.env.DB.prepare('SELECT * FROM kitchen_invites WHERE kitchen_id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  return c.json({ invite: inv });
});

// List scoped invite links for a kitchen (owner only)
app.get('/api/kitchens/:id/invites', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const k = await c.env.DB.prepare('SELECT owner_id FROM kitchens WHERE id = ?')
    .bind(id)
    .first<{ owner_id: string }>();
  if (!k) return c.json({ error: 'kitchen_not_found' }, 404);
  if (k.owner_id !== uid) return c.json({ error: 'not_kitchen_owner' }, 403);

  // Ensure legacy invite code is visible as a guest link if no links exist yet
  let rows = await c.env.DB.prepare(
    'SELECT * FROM kitchen_invite_links WHERE kitchen_id = ? ORDER BY id DESC',
  )
    .bind(id)
    .all<Record<string, unknown>>();

  if (rows.results.length === 0) {
    const legacy = await c.env.DB.prepare('SELECT invite_code, created_at FROM kitchen_invites WHERE kitchen_id = ?')
      .bind(id)
      .first<{ invite_code: string; created_at: string }>();
    const code = legacy?.invite_code ?? generateInviteCode();
    const now = nowIso();
    await c.env.DB.prepare(
      `INSERT INTO kitchen_invite_links (kitchen_id, code, role, scope, label, created_by, created_at)
       VALUES (?, ?, 'guest', 'h5_order', '亲友点菜邀请', ?, ?)`,
    )
      .bind(id, code, uid, now)
      .run();
    rows = await c.env.DB.prepare(
      'SELECT * FROM kitchen_invite_links WHERE kitchen_id = ? ORDER BY id DESC',
    )
      .bind(id)
      .all<Record<string, unknown>>();
  }

  const origin = resolvePublicOrigin(c.env, c.req.url);
  return c.json({ invites: rows.results.map((r) => mapInviteLinkRow(r, origin)) });
});

// Create a new scoped invite link (owner only): role = 'guest' | 'chef', optional expiresInDays, maxUses
app.post('/api/kitchens/:id/invites', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const k = await c.env.DB.prepare('SELECT owner_id FROM kitchens WHERE id = ?')
    .bind(id)
    .first<{ owner_id: string }>();
  if (!k) return c.json({ error: 'kitchen_not_found' }, 404);
  if (k.owner_id !== uid) return c.json({ error: 'not_kitchen_owner' }, 403);

  const body = await c.req.json<{
    role?: string;
    label?: string;
    expiresInDays?: number | null;
    maxUses?: number | null;
  }>();
  const rawRole = (body.role ?? 'guest').trim().toLowerCase();
  if (rawRole !== 'guest' && rawRole !== 'chef') {
    return c.json({ error: 'invalid_role' }, 400);
  }
  const role: 'guest' | 'chef' = rawRole;
  const scope: 'h5_order' | 'join' = role === 'guest' ? 'h5_order' : 'join';
  const label = (body.label ?? '').trim().slice(0, 30) || (role === 'chef' ? '共同主厨邀请' : '亲友点菜邀请');

  let expiresAt: string | null = null;
  if (body.expiresInDays != null && Number.isFinite(Number(body.expiresInDays))) {
    const days = Math.max(1, Math.min(365, Math.floor(Number(body.expiresInDays))));
    expiresAt = new Date(Date.now() + days * 24 * 60 * 60 * 1000).toISOString();
  }
  let maxUses: number | null = null;
  if (body.maxUses != null && Number.isFinite(Number(body.maxUses))) {
    maxUses = Math.max(1, Math.min(1000, Math.floor(Number(body.maxUses))));
  }

  const code = generateInviteCode();
  const now = nowIso();
  const res = await c.env.DB.prepare(
    `INSERT INTO kitchen_invite_links (kitchen_id, code, role, scope, label, created_by, expires_at, max_uses, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
  )
    .bind(id, code, role, scope, label, uid, expiresAt, maxUses, now)
    .run();

  const row = await c.env.DB.prepare('SELECT * FROM kitchen_invite_links WHERE id = ?')
    .bind(res.meta.last_row_id)
    .first<Record<string, unknown>>();
  const origin = resolvePublicOrigin(c.env, c.req.url);
  return c.json({ invite: mapInviteLinkRow(row!, origin) }, 201);
});

// Revoke an invite link immediately (also invalidates all bound H5 guest sessions!)
app.delete('/api/invites/:id', async (c) => {
  const uid = c.get('userId');
  const inviteId = Number(c.req.param('id'));
  const inv = await c.env.DB.prepare(
    'SELECT id, kitchen_id, code FROM kitchen_invite_links WHERE id = ?',
  )
    .bind(inviteId)
    .first<{ id: number; kitchen_id: number; code: string }>();
  if (!inv) return c.json({ error: 'invite_code_not_found' }, 404);

  const k = await c.env.DB.prepare('SELECT owner_id FROM kitchens WHERE id = ?')
    .bind(inv.kitchen_id)
    .first<{ owner_id: string }>();
  if (!k || k.owner_id !== uid) return c.json({ error: 'not_kitchen_owner' }, 403);

  const now = nowIso();
  await c.env.DB.batch([
    c.env.DB.prepare('UPDATE kitchen_invite_links SET revoked_at = COALESCE(revoked_at, ?) WHERE id = ?').bind(
      now,
      inviteId,
    ),
    c.env.DB.prepare('UPDATE h5_guest_sessions SET revoked_at = COALESCE(revoked_at, ?) WHERE invite_id = ?').bind(
      now,
      inviteId,
    ),
    // Also rotate away if this code happened to match legacy kitchen_invites
    c.env.DB.prepare('DELETE FROM kitchen_invites WHERE kitchen_id = ? AND invite_code = ?').bind(
      inv.kitchen_id,
      inv.code,
    ),
  ]);
  return c.json({ ok: true });
});

app.post('/api/kitchens/join', async (c) => {
  const uid = c.get('userId');
  const allowed = await checkRateLimit(c.env.DB, `join:${uid}`, 20, 600);
  if (!allowed) return c.json({ error: 'rate_limited' }, 429);

  const body = await c.req.json<{ code?: string; nickname?: string }>();
  const resolved = await resolveInviteByCode(c.env.DB, body.code ?? '');
  if (!resolved.ok) {
    return c.json({ error: resolved.error }, resolved.error === 'invite_code_not_found' ? 404 : 403);
  }

  const inv = resolved.invite;
  const nick = (body.nickname ?? '').trim() || c.get('userName') || (inv.role === 'chef' ? '共同主厨' : '食客');
  const now = nowIso();

  const existingMember = await getMembership(c.env.DB, inv.kitchenId, uid);
  const stmts: D1PreparedStatement[] = [];

  if (!existingMember) {
    stmts.push(
      c.env.DB.prepare(
        `INSERT INTO kitchen_members (kitchen_id, user_id, role, nickname, created_at)
         VALUES (?, ?, ?, ?, ?)`,
      ).bind(inv.kitchenId, uid, inv.role, nick, now),
    );
    if (inv.source === 'link' && inv.inviteId != null) {
      stmts.push(
        c.env.DB.prepare('UPDATE kitchen_invite_links SET use_count = use_count + 1 WHERE id = ?').bind(
          inv.inviteId,
        ),
      );
    }
  } else {
    // Never downgrade an owner or chef when they re-join via a guest link; allow upgrading guest -> chef via chef invite.
    const nextRole: KitchenRole =
      existingMember.role === 'owner'
        ? 'owner'
        : existingMember.role === 'chef' || inv.role === 'chef'
          ? 'chef'
          : 'guest';
    stmts.push(
      c.env.DB.prepare(
        'UPDATE kitchen_members SET role = ?, nickname = COALESCE(NULLIF(?, ""), nickname) WHERE id = ?',
      ).bind(nextRole, nick, existingMember.id),
    );
  }

  await c.env.DB.batch(stmts);

  // Notify kitchen owner on brand new member join
  if (!existingMember) {
    const kitchen = await c.env.DB.prepare('SELECT owner_id, name FROM kitchens WHERE id = ?')
      .bind(inv.kitchenId)
      .first<{ owner_id: string; name: string }>();
    if (kitchen && kitchen.owner_id !== uid) {
      const roleLabel = inv.role === 'chef' ? '共同主厨' : '食客';
      await c.env.DB.prepare(
        `INSERT INTO notifications (user_id, kitchen_id, title, body, created_at)
         VALUES (?, ?, ?, ?, ?)`,
      )
        .bind(
          kitchen.owner_id,
          inv.kitchenId,
          `${nick} 加入了「${kitchen.name}」`,
          `身份：${roleLabel}`,
          now,
        )
        .run();
    }
  }

  const row = await c.env.DB.prepare(
    `SELECT k.*, m.id AS member_id, m.role AS role, m.nickname AS my_nickname
     FROM kitchens k
     LEFT JOIN kitchen_members m ON m.kitchen_id = k.id AND m.user_id = ?
     WHERE k.id = ?`,
  )
    .bind(uid, inv.kitchenId)
    .first<Record<string, unknown>>();
  return c.json({ kitchen: mapKitchenRow(row!) });
});

app.get('/api/kitchens/:id/members', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const membership = await getMembership(c.env.DB, id, uid);
  if (!membership) return c.json({ error: 'forbidden' }, 403);

  const rows = await c.env.DB.prepare(
    'SELECT id, kitchen_id, user_id, role, nickname, created_at FROM kitchen_members WHERE kitchen_id = ? ORDER BY id ASC',
  )
    .bind(id)
    .all<Record<string, unknown>>();
  return c.json({ members: rows.results.map(mapMemberRow) });
});

app.patch('/api/members/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const target = await c.env.DB.prepare('SELECT * FROM kitchen_members WHERE id = ?')
    .bind(id)
    .first<{ id: number; kitchen_id: number; user_id: string; role: string; nickname: string }>();
  if (!target) return c.json({ error: 'member_not_found' }, 404);

  const k = await c.env.DB.prepare('SELECT owner_id FROM kitchens WHERE id = ?')
    .bind(target.kitchen_id)
    .first<{ owner_id: string }>();
  const isOwner = k?.owner_id === uid;
  const isSelf = target.user_id === uid;
  if (!isSelf && !isOwner) return c.json({ error: 'forbidden' }, 403);

  const body = await c.req.json<{ nickname?: string; role?: string }>();
  let nextRole = normalizeRole(target.role);

  if (body.role !== undefined) {
    // Only owner may change another non-owner member's role; never allow self-escalation or owner demotion
    if (!isOwner) return c.json({ error: 'not_kitchen_owner' }, 403);
    if (normalizeRole(target.role) === 'owner' || isSelf) {
      return c.json({ error: 'cannot_change_owner_role' }, 400);
    }
    const requested = body.role.trim().toLowerCase();
    if (requested !== 'chef' && requested !== 'guest') {
      return c.json({ error: 'invalid_role' }, 400);
    }
    nextRole = requested;
  }

  const nextNickname = body.nickname !== undefined ? body.nickname.trim() : target.nickname;
  await c.env.DB.prepare('UPDATE kitchen_members SET nickname = ?, role = ? WHERE id = ?')
    .bind(nextNickname, nextRole, id)
    .run();
  const updated = await c.env.DB.prepare('SELECT * FROM kitchen_members WHERE id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  return c.json({ member: mapMemberRow(updated!) });
});

app.delete('/api/members/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const target = await c.env.DB.prepare('SELECT * FROM kitchen_members WHERE id = ?')
    .bind(id)
    .first<{ id: number; kitchen_id: number; user_id: string; role: string }>();
  if (!target) return c.json({ error: 'member_not_found' }, 404);
  if (normalizeRole(target.role) === 'owner') return c.json({ error: 'cannot_remove_owner' }, 400);

  const k = await c.env.DB.prepare('SELECT owner_id FROM kitchens WHERE id = ?')
    .bind(target.kitchen_id)
    .first<{ owner_id: string }>();
  if (target.user_id !== uid && k?.owner_id !== uid) return c.json({ error: 'forbidden' }, 403);

  await c.env.DB.prepare('DELETE FROM kitchen_members WHERE id = ?').bind(id).run();
  return c.json({ ok: true });
});

// ---------- Categories ----------

app.get('/api/kitchens/:id/categories', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  if (!(await canViewKitchen(c.env, id, uid))) return c.json({ error: 'forbidden' }, 403);
  const membership = await getMembership(c.env.DB, id, uid);
  const canManage = membership?.canManage === true;
  const publicOnly = c.req.query('publicOnly') === 'true' || !canManage;
  const rows = await c.env.DB.prepare(
    `SELECT * FROM categories WHERE kitchen_id = ? ${publicOnly ? 'AND is_public = 1' : ''}
     ORDER BY sort_order ASC, id ASC`,
  )
    .bind(id)
    .all<Record<string, unknown>>();
  return c.json({ categories: rows.results.map(mapCategoryRow) });
});

app.post('/api/kitchens/:id/categories', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{ name?: string; isPublic?: boolean }>();
  const name = (body.name ?? '').trim();
  if (!name) return c.json({ error: 'name_required' }, 400);

  const countRow = await c.env.DB.prepare(
    'SELECT COUNT(*) AS cnt FROM categories WHERE kitchen_id = ?',
  )
    .bind(kitchenId)
    .first<{ cnt: number }>();
  const res = await c.env.DB.prepare(
    'INSERT INTO categories (kitchen_id, owner_id, name, is_public, sort_order) VALUES (?, ?, ?, ?, ?)',
  )
    .bind(kitchenId, uid, name, (body.isPublic ?? true) ? 1 : 0, Number(countRow?.cnt ?? 0) + 1)
    .run();
  const row = await c.env.DB.prepare('SELECT * FROM categories WHERE id = ?')
    .bind(res.meta.last_row_id)
    .first<Record<string, unknown>>();
  return c.json({ category: mapCategoryRow(row!) }, 201);
});

app.patch('/api/categories/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const existing = await c.env.DB.prepare('SELECT * FROM categories WHERE id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  if (!existing) return c.json({ error: 'not_found' }, 404);
  const m = await getMembership(c.env.DB, Number(existing.kitchen_id), uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{ name?: string; isPublic?: boolean }>();
  const name = body.name != null ? body.name.trim() : String(existing.name);
  const isPublic = body.isPublic != null ? (body.isPublic ? 1 : 0) : Number(existing.is_public);
  await c.env.DB.prepare('UPDATE categories SET name = ?, is_public = ? WHERE id = ?')
    .bind(name, isPublic, id)
    .run();
  const updated = await c.env.DB.prepare('SELECT * FROM categories WHERE id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  return c.json({ category: mapCategoryRow(updated!) });
});

app.delete('/api/categories/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const existing = await c.env.DB.prepare('SELECT kitchen_id FROM categories WHERE id = ?')
    .bind(id)
    .first<{ kitchen_id: number }>();
  if (!existing) return c.json({ error: 'not_found' }, 404);
  const m = await getMembership(c.env.DB, existing.kitchen_id, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  await c.env.DB.batch([
    c.env.DB.prepare('UPDATE dishes SET category_id = NULL WHERE category_id = ?').bind(id),
    c.env.DB.prepare('DELETE FROM categories WHERE id = ?').bind(id),
  ]);
  return c.json({ ok: true });
});

// ---------- Dishes & Tags & Reorder ----------

app.get('/api/kitchens/:id/dishes', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  if (!(await canViewKitchen(c.env, kitchenId, uid))) return c.json({ error: 'forbidden' }, 403);

  const membership = await getMembership(c.env.DB, kitchenId, uid);
  const canManage = membership?.canManage === true;
  const publicOnly = c.req.query('publicOnly') === 'true' || !canManage;
  const tagsParam = (c.req.query('tags') ?? '')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);
  const tagMode = c.req.query('tagMode') === 'any' ? 'any' : 'all';

  const rows = await c.env.DB.prepare(
    `SELECT * FROM dishes WHERE kitchen_id = ? ${publicOnly ? 'AND is_public = 1' : ''}
     ORDER BY sort_order ASC, id ASC`,
  )
    .bind(kitchenId)
    .all<Record<string, unknown>>();

  let list = rows.results.map((r) => mapDishRow(r, { includePrivateRecipe: canManage }));
  if (tagsParam.length > 0) {
    list = list.filter((d) =>
      tagMode === 'any'
        ? tagsParam.some((t) => d.tags.includes(t))
        : tagsParam.every((t) => d.tags.includes(t)),
    );
  }
  return c.json({ dishes: list });
});

app.get('/api/dishes/search', async (c) => {
  const uid = c.get('userId');
  const kw = (c.req.query('keyword') ?? '').trim().toLowerCase();
  const kitchenIdRaw = c.req.query('kitchenId');
  const kitchenId = kitchenIdRaw ? Number(kitchenIdRaw) : null;
  const tags = (c.req.query('tags') ?? '')
    .split(',')
    .map((s) => s.trim())
    .filter(Boolean);
  const tagMode = c.req.query('tagMode') === 'any' ? 'any' : 'all';

  if (!kw && tags.length === 0) return c.json({ dishes: [] });

  const allowPublic = isPublicEnabled(c.env);
  let rows: D1Result<Record<string, unknown>>;
  if (kitchenId != null && Number.isFinite(kitchenId)) {
    if (!(await canViewKitchen(c.env, kitchenId, uid))) return c.json({ dishes: [] });
    const m = await getMembership(c.env.DB, kitchenId, uid);
    const canManage = m?.canManage === true;
    rows = await c.env.DB.prepare(
      `SELECT d.*, '${canManage ? 'chef' : 'guest'}' AS caller_role
       FROM dishes d WHERE d.kitchen_id = ? ${canManage ? '' : 'AND d.is_public = 1'}
       ORDER BY d.id ASC LIMIT 100`,
    )
      .bind(kitchenId)
      .all<Record<string, unknown>>();
  } else if (allowPublic) {
    rows = await c.env.DB.prepare(
      `SELECT d.*, COALESCE(m.role, 'guest') AS caller_role
       FROM dishes d
       JOIN kitchens k ON k.id = d.kitchen_id
       LEFT JOIN kitchen_members m ON m.kitchen_id = d.kitchen_id AND m.user_id = ?
       WHERE (m.role IN ('owner', 'chef', 'member'))
          OR (m.id IS NOT NULL AND d.is_public = 1)
          OR (k.is_public = 1 AND d.is_public = 1)
       ORDER BY d.id ASC LIMIT 200`,
    )
      .bind(uid)
      .all<Record<string, unknown>>();
  } else {
    rows = await c.env.DB.prepare(
      `SELECT d.*, m.role AS caller_role
       FROM dishes d
       JOIN kitchen_members m ON m.kitchen_id = d.kitchen_id AND m.user_id = ?
       WHERE m.role IN ('owner', 'chef', 'member') OR d.is_public = 1
       ORDER BY d.id ASC LIMIT 200`,
    )
      .bind(uid)
      .all<Record<string, unknown>>();
  }

  const list = rows.results
    .map((r) => mapDishRow(r, { includePrivateRecipe: canManageRole(normalizeRole(r.caller_role)) }))
    .filter((d) => {
      if (
        kw &&
        !d.name.toLowerCase().includes(kw) &&
        !d.description.toLowerCase().includes(kw)
      ) {
        return false;
      }
      if (tags.length > 0) {
        return tagMode === 'any'
          ? tags.some((t) => d.tags.includes(t))
          : tags.every((t) => d.tags.includes(t));
      }
      return true;
    });
  return c.json({ dishes: list.slice(0, 60) });
});

app.get('/api/dishes/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const row = await c.env.DB.prepare('SELECT * FROM dishes WHERE id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  if (!row) return c.json({ error: 'not_found' }, 404);
  const kitchenId = Number(row.kitchen_id);
  if (!(await canViewKitchen(c.env, kitchenId, uid))) {
    return c.json({ error: 'forbidden' }, 403);
  }
  const m = await getMembership(c.env.DB, kitchenId, uid);
  const canManage = m?.canManage === true;
  if (!canManage && Number(row.is_public ?? 1) === 0) {
    return c.json({ error: 'forbidden' }, 403);
  }
  return c.json({ dish: mapDishRow(row, { includePrivateRecipe: canManage }) });
});

app.get('/api/tags', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.query('kitchenId') ?? 0);
  const allowPublic = isPublicEnabled(c.env);

  let rows: D1Result<{ tags: string }>;
  if (kitchenId > 0) {
    if (!(await canViewKitchen(c.env, kitchenId, uid))) return c.json({ tags: [] });
    const m = await getMembership(c.env.DB, kitchenId, uid);
    const canManage = m?.canManage === true;
    rows = await c.env.DB.prepare(
      `SELECT tags FROM dishes WHERE kitchen_id = ? ${canManage ? '' : 'AND is_public = 1'}`,
    )
      .bind(kitchenId)
      .all<{ tags: string }>();
  } else if (allowPublic) {
    rows = await c.env.DB.prepare(
      `SELECT d.tags FROM dishes d
       JOIN kitchens k ON k.id = d.kitchen_id
       LEFT JOIN kitchen_members m ON m.kitchen_id = d.kitchen_id AND m.user_id = ?
       WHERE (m.role IN ('owner', 'chef', 'member'))
          OR (m.id IS NOT NULL AND d.is_public = 1)
          OR (k.is_public = 1 AND d.is_public = 1)`,
    )
      .bind(uid)
      .all<{ tags: string }>();
  } else {
    rows = await c.env.DB.prepare(
      `SELECT d.tags FROM dishes d
       JOIN kitchen_members m ON m.kitchen_id = d.kitchen_id AND m.user_id = ?
       WHERE m.role IN ('owner', 'chef', 'member') OR d.is_public = 1`,
    )
      .bind(uid)
      .all<{ tags: string }>();
  }

  const counts = new Map<string, number>();
  for (const r of rows.results) {
    for (const tag of parseJsonArray(r.tags)) {
      const t = tag.trim();
      if (t) counts.set(t, (counts.get(t) ?? 0) + 1);
    }
  }
  const tags = Array.from(counts.entries())
    .map(([name, count]) => ({ name, count }))
    .sort((a, b) => (b.count !== a.count ? b.count - a.count : a.name.localeCompare(b.name)))
    .slice(0, 60);
  return c.json({ tags });
});

app.post('/api/kitchens/:id/dishes', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{
    categoryId?: number | null;
    name?: string;
    description?: string;
    recipe?: string;
    imagePaths?: string[];
    tags?: string[];
    isPublic?: boolean;
    isRecipePublic?: boolean;
    isAvailable?: boolean;
    isSignature?: boolean;
    prepStatus?: string;
  }>();
  const name = (body.name ?? '').trim();
  if (!name) return c.json({ error: 'dish_name_required' }, 400);

  const imagePaths = (body.imagePaths ?? []).filter(Boolean).slice(0, 9);
  const tags = (body.tags ?? []).map((t) => t.trim()).filter(Boolean).slice(0, 12);
  const prepStatus = normalizePrepStatus(body.prepStatus);
  const now = nowIso();
  const countRow = await c.env.DB.prepare('SELECT COUNT(*) AS cnt FROM dishes WHERE kitchen_id = ?')
    .bind(kitchenId)
    .first<{ cnt: number }>();

  const res = await c.env.DB.prepare(
    `INSERT INTO dishes
     (kitchen_id, category_id, owner_id, name, description, recipe, image_path, image_paths, tags,
      is_public, is_recipe_public, is_available, is_signature, prep_status, sort_order, created_at, updated_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
  )
    .bind(
      kitchenId,
      body.categoryId ?? null,
      uid,
      name,
      (body.description ?? '').trim(),
      (body.recipe ?? '').trim(),
      imagePaths[0] ?? null,
      JSON.stringify(imagePaths),
      JSON.stringify(tags),
      (body.isPublic ?? true) ? 1 : 0,
      (body.isRecipePublic ?? true) ? 1 : 0,
      (body.isAvailable ?? true) ? 1 : 0,
      body.isSignature ? 1 : 0,
      prepStatus,
      Number(countRow?.cnt ?? 0) + 1,
      now,
      now,
    )
    .run();

  const row = await c.env.DB.prepare('SELECT * FROM dishes WHERE id = ?')
    .bind(res.meta.last_row_id)
    .first<Record<string, unknown>>();
  return c.json({ dish: mapDishRow(row!, { includePrivateRecipe: true }) }, 201);
});

app.patch('/api/dishes/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const existing = await c.env.DB.prepare('SELECT * FROM dishes WHERE id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  if (!existing) return c.json({ error: 'not_found' }, 404);
  const m = await getMembership(c.env.DB, Number(existing.kitchen_id), uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{
    categoryId?: number | null;
    clearCategory?: boolean;
    name?: string;
    description?: string;
    story?: string;
    recipe?: string;
    imagePaths?: string[];
    tags?: string[];
    isPublic?: boolean;
    isRecipePublic?: boolean;
    isAvailable?: boolean;
    isSignature?: boolean;
    prepStatus?: string;
  }>();

  const categoryId = body.clearCategory
    ? null
    : body.categoryId !== undefined
      ? body.categoryId
      : existing.category_id;
  const imagePaths = (body.imagePaths !== undefined ? body.imagePaths : parseJsonArray(existing.image_paths)).slice(0, 9);
  const tags = (body.tags !== undefined ? body.tags : parseJsonArray(existing.tags)).slice(0, 12);
  const prepStatus =
    body.prepStatus !== undefined ? normalizePrepStatus(body.prepStatus) : normalizePrepStatus(existing.prep_status);

  await c.env.DB.prepare(
    `UPDATE dishes SET
      category_id = ?, name = ?, description = ?, story = ?, recipe = ?,
      image_path = ?, image_paths = ?, tags = ?,
      is_public = ?, is_recipe_public = ?, is_available = ?, is_signature = ?, prep_status = ?, updated_at = ?
     WHERE id = ?`,
  )
    .bind(
      categoryId ?? null,
      body.name !== undefined ? body.name.trim() : String(existing.name),
      body.description !== undefined ? body.description.trim() : String(existing.description ?? ''),
      body.story !== undefined ? body.story.trim().slice(0, 1000) : String(existing.story ?? ''),
      body.recipe !== undefined ? body.recipe.trim() : String(existing.recipe ?? ''),
      imagePaths[0] ?? null,
      JSON.stringify(imagePaths),
      JSON.stringify(tags),
      body.isPublic !== undefined ? (body.isPublic ? 1 : 0) : Number(existing.is_public),
      body.isRecipePublic !== undefined ? (body.isRecipePublic ? 1 : 0) : Number(existing.is_recipe_public),
      body.isAvailable !== undefined ? (body.isAvailable ? 1 : 0) : Number(existing.is_available),
      body.isSignature !== undefined ? (body.isSignature ? 1 : 0) : Number(existing.is_signature ?? 0),
      prepStatus,
      nowIso(),
      id,
    )
    .run();

  const updated = await c.env.DB.prepare('SELECT * FROM dishes WHERE id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  return c.json({ dish: mapDishRow(updated!, { includePrivateRecipe: true }) });
});

app.delete('/api/dishes/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const existing = await c.env.DB.prepare('SELECT kitchen_id FROM dishes WHERE id = ?')
    .bind(id)
    .first<{ kitchen_id: number }>();
  if (!existing) return c.json({ error: 'not_found' }, 404);
  const m = await getMembership(c.env.DB, existing.kitchen_id, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  await c.env.DB.prepare('PRAGMA foreign_keys = ON').run();
  await c.env.DB.prepare('DELETE FROM dishes WHERE id = ?').bind(id).run();
  return c.json({ ok: true });
});

app.post('/api/kitchens/:id/reorder', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{ kind?: string; ids?: number[]; expectedIds?: number[] }>();
  if (body.kind !== 'categories' && body.kind !== 'dishes') {
    return c.json({ error: 'sort_kind_invalid' }, 400);
  }
  const table = body.kind === 'categories' ? 'categories' : 'dishes';
  const ids = (body.ids ?? []).map(Number).filter(Number.isFinite);
  if (ids.length === 0) return c.json({ ok: true });

  const currentRows = await c.env.DB.prepare(
    `SELECT id FROM ${table} WHERE kitchen_id = ? ORDER BY sort_order ASC, id ASC`,
  )
    .bind(kitchenId)
    .all<{ id: number }>();
  const currentIds = currentRows.results.map((r) => Number(r.id));

  if (Array.isArray(body.expectedIds) && body.expectedIds.length > 0) {
    const expected = body.expectedIds.map(Number);
    const matches =
      expected.length === currentIds.length && expected.every((v, idx) => v === currentIds[idx]);
    if (!matches) return c.json({ error: 'sort_conflict' }, 409);
  }

  const currentSet = new Set(currentIds);
  if (new Set(ids).size !== ids.length || ids.some((itemId) => !currentSet.has(itemId))) {
    return c.json({ error: 'sort_items_invalid' }, 400);
  }

  await c.env.DB.batch(
    ids.map((itemId, idx) =>
      c.env.DB.prepare(`UPDATE ${table} SET sort_order = ? WHERE id = ? AND kitchen_id = ?`).bind(
        idx + 1,
        itemId,
        kitchenId,
      ),
    ),
  );
  return c.json({ ok: true });
});

// ---------- Images (R2 Upload) ----------

app.post('/api/images/upload', async (c) => {
  const uid = c.get('userId');
  const rawKind = c.req.query('kind');
  const kind = rawKind === 'kitchen' ? 'kitchens' : rawKind === 'memory' ? 'memories' : 'dishes';
  const rawName = (c.req.query('filename') ?? 'image.jpg').replace(/[^a-zA-Z0-9._-]/g, '');
  const ext = rawName.includes('.') ? rawName.split('.').pop()!.toLowerCase() : 'jpg';
  const safeExt = ['jpg', 'jpeg', 'png', 'webp', 'heic'].includes(ext) ? ext : 'jpg';
  const contentType =
    safeExt === 'png'
      ? 'image/png'
      : safeExt === 'webp'
        ? 'image/webp'
        : safeExt === 'heic'
          ? 'image/heic'
          : 'image/jpeg';

  const contentLength = Number(c.req.header('content-length') ?? 0);
  if (contentLength > 10 * 1024 * 1024) {
    return c.json({ error: 'image_too_large' }, 413);
  }
  const bytes = await c.req.arrayBuffer();
  if (bytes.byteLength > 10 * 1024 * 1024) {
    return c.json({ error: 'image_too_large' }, 413);
  }

  const key = `${uid}/${kind}/${crypto.randomUUID()}.${safeExt}`;
  await c.env.IMAGES.put(key, bytes, {
    httpMetadata: { contentType },
  });
  return c.json({ path: key }, 201);
});

// ---------- Ingredients, Stock Logs & Recipes (Managers Only) ----------

app.get('/api/kitchens/:id/ingredients', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const rows = await c.env.DB.prepare(
    `SELECT i.*,
            COALESCE((SELECT SUM(sr.amount) FROM stock_reservations sr
                      WHERE sr.ingredient_id = i.id AND sr.status = 'reserved'), 0) AS reserved_stock
     FROM ingredients i
     WHERE i.kitchen_id = ?
     ORDER BY i.sort_order ASC, i.id ASC`,
  )
    .bind(kitchenId)
    .all<Record<string, unknown>>();
  return c.json({ ingredients: rows.results.map(mapIngredientRow) });
});

// Phase 4: Quick dish prep status toggle for lightweight mode ('ready' | 'need_buy' | 'reservation' | 'unavailable')
app.patch('/api/dishes/:id/prep-status', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const existing = await c.env.DB.prepare('SELECT kitchen_id FROM dishes WHERE id = ?')
    .bind(id)
    .first<{ kitchen_id: number }>();
  if (!existing) return c.json({ error: 'not_found' }, 404);
  const m = await getMembership(c.env.DB, Number(existing.kitchen_id), uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{ prepStatus?: string }>();
  const raw = (body.prepStatus ?? '').trim().toLowerCase();
  if (!['ready', 'need_buy', 'reservation', 'unavailable'].includes(raw)) {
    return c.json({ error: 'invalid_prep_status' }, 400);
  }
  await c.env.DB.prepare('UPDATE dishes SET prep_status = ?, updated_at = ? WHERE id = ?')
    .bind(raw, nowIso(), id)
    .run();
  const updated = await c.env.DB.prepare('SELECT * FROM dishes WHERE id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  return c.json({ dish: mapDishRow(updated!, { includePrivateRecipe: true }) });
});

// Phase 4: Quick ingredient qualitative status toggle for smart mode ('in_stock' | 'low' | 'out' | 'unknown')
app.patch('/api/ingredients/:id/status', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const existing = await c.env.DB.prepare('SELECT kitchen_id FROM ingredients WHERE id = ?')
    .bind(id)
    .first<{ kitchen_id: number }>();
  if (!existing) return c.json({ error: 'ingredient_not_found' }, 404);
  const m = await getMembership(c.env.DB, Number(existing.kitchen_id), uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{ stockStatus?: string }>();
  const raw = (body.stockStatus ?? '').trim().toLowerCase();
  if (!['in_stock', 'low', 'out', 'unknown'].includes(raw)) {
    return c.json({ error: 'invalid_stock_status' }, 400);
  }
  await c.env.DB.prepare('UPDATE ingredients SET stock_status = ? WHERE id = ?')
    .bind(raw, id)
    .run();
  const updated = await c.env.DB.prepare(
    `SELECT i.*,
            COALESCE((SELECT SUM(sr.amount) FROM stock_reservations sr
                      WHERE sr.ingredient_id = i.id AND sr.status = 'reserved'), 0) AS reserved_stock
     FROM ingredients i WHERE i.id = ?`,
  )
    .bind(id)
    .first<Record<string, unknown>>();
  return c.json({ ingredient: mapIngredientRow(updated!) });
});

app.post('/api/kitchens/:id/ingredients', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{
    name?: string;
    unit?: string;
    initialStock?: number;
    alertThreshold?: number;
    stockStatus?: string;
    expiresAt?: string | null;
  }>();
  const name = (body.name ?? '').trim();
  if (!name) return c.json({ error: 'name_required' }, 400);
  const unit = (body.unit ?? '').trim() || '份';
  const initialStock = round1(Number(body.initialStock ?? 0));
  if (initialStock < 0) return c.json({ error: 'stock_negative' }, 400);
  const alertThreshold = Math.max(0, round1(Number(body.alertThreshold ?? 0)));
  const stockStatus = body.stockStatus
    ? normalizeStockStatus(body.stockStatus)
    : deriveStockStatusFromNumbers(initialStock, alertThreshold);
  const countRow = await c.env.DB.prepare(
    'SELECT COUNT(*) AS cnt FROM ingredients WHERE kitchen_id = ?',
  )
    .bind(kitchenId)
    .first<{ cnt: number }>();

  const res = await c.env.DB.prepare(
    `INSERT INTO ingredients (kitchen_id, owner_id, name, unit, stock, alert_threshold, stock_status, expires_at, sort_order)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
  )
    .bind(
      kitchenId,
      uid,
      name,
      unit,
      initialStock,
      alertThreshold,
      stockStatus,
      body.expiresAt ?? null,
      Number(countRow?.cnt ?? 0) + 1,
    )
    .run();
  const ingId = Number(res.meta.last_row_id);
  if (initialStock > 0) {
    await c.env.DB.prepare(
      `INSERT INTO stock_logs (kitchen_id, actor_id, ingredient_id, mode, change, balance, reason, request_id, created_at)
       VALUES (?, ?, ?, 'recount', ?, ?, '初始记录', ?, ?)`,
    )
      .bind(kitchenId, uid, ingId, initialStock, initialStock, `initial-${ingId}`, nowIso())
      .run();
  }
  const row = await c.env.DB.prepare('SELECT * FROM ingredients WHERE id = ?')
    .bind(ingId)
    .first<Record<string, unknown>>();
  return c.json({ ingredient: mapIngredientRow(row!) }, 201);
});

app.patch('/api/ingredients/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const existing = await c.env.DB.prepare('SELECT * FROM ingredients WHERE id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  if (!existing) return c.json({ error: 'ingredient_not_found' }, 404);
  const m = await getMembership(c.env.DB, Number(existing.kitchen_id), uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{
    name?: string;
    unit?: string;
    alertThreshold?: number;
    expiresAt?: string | null;
    clearExpiresAt?: boolean;
  }>();
  const expiresAt = body.clearExpiresAt
    ? null
    : body.expiresAt !== undefined
      ? body.expiresAt
      : existing.expires_at;

  await c.env.DB.prepare(
    'UPDATE ingredients SET name = ?, unit = ?, alert_threshold = ?, expires_at = ? WHERE id = ?',
  )
    .bind(
      (body.name ?? String(existing.name)).trim(),
      (body.unit ?? String(existing.unit)).trim(),
      Math.max(0, round1(Number(body.alertThreshold ?? existing.alert_threshold ?? 0))),
      expiresAt ?? null,
      id,
    )
    .run();
  const updated = await c.env.DB.prepare('SELECT * FROM ingredients WHERE id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  return c.json({ ingredient: mapIngredientRow(updated!) });
});

app.delete('/api/ingredients/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const existing = await c.env.DB.prepare('SELECT kitchen_id FROM ingredients WHERE id = ?')
    .bind(id)
    .first<{ kitchen_id: number }>();
  if (!existing) return c.json({ error: 'ingredient_not_found' }, 404);
  const m = await getMembership(c.env.DB, existing.kitchen_id, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  await c.env.DB.prepare('PRAGMA foreign_keys = ON').run();
  await c.env.DB.prepare('DELETE FROM ingredients WHERE id = ?').bind(id).run();
  return c.json({ ok: true });
});

// Atomic stock adjustment with idempotent requestId replay & optimistic locking on recount
app.post('/api/ingredients/:id/stock', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const ing = await c.env.DB.prepare('SELECT * FROM ingredients WHERE id = ?')
    .bind(id)
    .first<{ id: number; kitchen_id: number; stock: number }>();
  if (!ing) return c.json({ error: 'ingredient_not_found' }, 404);
  const m = await getMembership(c.env.DB, ing.kitchen_id, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{
    mode?: string;
    value?: number;
    expectedStock?: number | null;
    reason?: string;
    requestId?: string | null;
  }>();
  const mode = body.mode === 'recount' ? 'recount' : body.mode === 'delta' ? 'delta' : '';
  if (!mode) return c.json({ error: 'mode_invalid' }, 400);

  const requestId = body.requestId?.trim() || null;
  if (requestId) {
    const existingLog = await c.env.DB.prepare(
      'SELECT balance, change, mode FROM stock_logs WHERE ingredient_id = ? AND request_id = ?',
    )
      .bind(id, requestId)
      .first<{ balance: number; change: number; mode: string }>();
    if (existingLog) {
      return c.json({
        ok: true,
        balance: Number(existingLog.balance),
        change: Number(existingLog.change),
        mode: existingLog.mode,
        replayed: true,
      });
    }
  }

  const value = round1(Number(body.value ?? 0));
  const reason = (body.reason ?? '').trim() || (mode === 'delta' ? '买菜添置' : '核对余量');
  const now = nowIso();

  if (mode === 'delta') {
    if (value <= 0) return c.json({ error: 'value_invalid' }, 400);
    if (round1(Number(ing.stock) + value) > 1_000_000) {
      return c.json({ error: 'stock_too_large' }, 400);
    }

    // Atomic relative update avoids lost updates under concurrent restocks
    await c.env.DB.prepare(
      'UPDATE ingredients SET stock = ROUND(stock + ?, 1) WHERE id = ?',
    )
      .bind(value, id)
      .run();
    const afterRow = await c.env.DB.prepare('SELECT stock, alert_threshold FROM ingredients WHERE id = ?')
      .bind(id)
      .first<{ stock: number; alert_threshold: number }>();
    const after = round1(Number(afterRow?.stock ?? 0));
    const nextStatus = deriveStockStatusFromNumbers(after, Number(afterRow?.alert_threshold ?? 0));
    await c.env.DB.prepare('UPDATE ingredients SET stock_status = ? WHERE id = ?')
      .bind(nextStatus, id)
      .run();

    await c.env.DB.prepare(
      `INSERT INTO stock_logs (kitchen_id, actor_id, ingredient_id, mode, change, balance, reason, request_id, created_at)
       VALUES (?, ?, ?, 'delta', ?, ?, ?, ?, ?)`,
    )
      .bind(ing.kitchen_id, uid, id, value, after, reason, requestId, now)
      .run();

    return c.json({ ok: true, balance: after, change: value, replayed: false });
  } else {
    if (value < 0) return c.json({ error: 'stock_negative' }, 400);
    if (value > 1_000_000) return c.json({ error: 'stock_too_large' }, 400);
    if (body.expectedStock == null) return c.json({ error: 'expected_stock_required' }, 400);

    const expected = round1(Number(body.expectedStock));
    const change = round1(value - expected);
    if (change === 0) return c.json({ error: 'no_change' }, 400);

    const upd = await c.env.DB.prepare(
      'UPDATE ingredients SET stock = ? WHERE id = ? AND ROUND(stock, 1) = ?',
    )
      .bind(value, id, expected)
      .run();

    if ((upd.meta.changes ?? 0) === 0) {
      const latest = await c.env.DB.prepare('SELECT stock FROM ingredients WHERE id = ?')
        .bind(id)
        .first<{ stock: number }>();
      const current = round1(Number(latest?.stock ?? 0));
      return c.json({ error: `stock_changed:${current}:${expected}` }, 409);
    }

    const alertRow = await c.env.DB.prepare('SELECT alert_threshold FROM ingredients WHERE id = ?')
      .bind(id)
      .first<{ alert_threshold: number }>();
    await c.env.DB.prepare('UPDATE ingredients SET stock_status = ? WHERE id = ?')
      .bind(deriveStockStatusFromNumbers(value, Number(alertRow?.alert_threshold ?? 0)), id)
      .run();

    await c.env.DB.prepare(
      `INSERT INTO stock_logs (kitchen_id, actor_id, ingredient_id, mode, change, balance, reason, request_id, created_at)
       VALUES (?, ?, ?, 'recount', ?, ?, ?, ?, ?)`,
    )
      .bind(ing.kitchen_id, uid, id, change, value, reason, requestId, now)
      .run();

    return c.json({ ok: true, balance: value, change, replayed: false });
  }
});

app.get('/api/ingredients/:id/logs', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const ing = await c.env.DB.prepare('SELECT kitchen_id FROM ingredients WHERE id = ?')
    .bind(id)
    .first<{ kitchen_id: number }>();
  if (!ing) return c.json({ error: 'ingredient_not_found' }, 404);
  const m = await getMembership(c.env.DB, ing.kitchen_id, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const rows = await c.env.DB.prepare(
    'SELECT * FROM stock_logs WHERE ingredient_id = ? ORDER BY id DESC LIMIT 50',
  )
    .bind(id)
    .all();
  return c.json({ logs: rows.results });
});

app.get('/api/recipes', async (c) => {
  const uid = c.get('userId');
  const dishId = c.req.query('dishId') ? Number(c.req.query('dishId')) : null;
  const kitchenId = c.req.query('kitchenId') ? Number(c.req.query('kitchenId')) : null;

  if (dishId != null) {
    const dish = await c.env.DB.prepare('SELECT kitchen_id FROM dishes WHERE id = ?')
      .bind(dishId)
      .first<{ kitchen_id: number }>();
    if (!dish) return c.json({ error: 'not_found' }, 404);
    const m = await getMembership(c.env.DB, dish.kitchen_id, uid);
    if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

    const rows = await c.env.DB.prepare(
      'SELECT * FROM dish_ingredients WHERE dish_id = ? ORDER BY id ASC',
    )
      .bind(dishId)
      .all();
    return c.json({ recipes: rows.results });
  }

  if (kitchenId != null) {
    const m = await getMembership(c.env.DB, kitchenId, uid);
    if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

    const rows = await c.env.DB.prepare(
      'SELECT * FROM dish_ingredients WHERE kitchen_id = ? ORDER BY id ASC',
    )
      .bind(kitchenId)
      .all();
    return c.json({ recipes: rows.results });
  }
  return c.json({ recipes: [] });
});

app.put('/api/dishes/:id/ingredients', async (c) => {
  const uid = c.get('userId');
  const dishId = Number(c.req.param('id'));
  const dish = await c.env.DB.prepare('SELECT kitchen_id FROM dishes WHERE id = ?')
    .bind(dishId)
    .first<{ kitchen_id: number }>();
  if (!dish) return c.json({ error: 'not_found' }, 404);
  const m = await getMembership(c.env.DB, dish.kitchen_id, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{ rows?: { ingredientId: number; amount: number }[] }>();
  const validRows = (body.rows ?? []).filter((r) => Number(r.amount) > 0);
  if (validRows.length > 0) {
    const ingIds = validRows.map((r) => Number(r.ingredientId));
    const check = await c.env.DB.prepare(
      `SELECT id FROM ingredients WHERE kitchen_id = ? AND id IN (${ingIds.map(() => '?').join(',')})`,
    )
      .bind(dish.kitchen_id, ...ingIds)
      .all<{ id: number }>();
    if (check.results.length !== new Set(ingIds).size) {
      return c.json({ error: 'ingredient_not_in_kitchen' }, 400);
    }
  }

  await c.env.DB.batch([
    c.env.DB.prepare('DELETE FROM dish_ingredients WHERE dish_id = ?').bind(dishId),
    ...validRows.map((r) =>
      c.env.DB.prepare(
        `INSERT INTO dish_ingredients (kitchen_id, dish_id, ingredient_id, amount)
         VALUES (?, ?, ?, ?)`,
      ).bind(dish.kitchen_id, dishId, Number(r.ingredientId), round1(Number(r.amount))),
    ),
  ]);
  return c.json({ ok: true });
});

// ---------- Orders ----------

async function hydrateOrders(db: D1Database, rawOrders: Record<string, unknown>[]) {
  if (rawOrders.length === 0) return [];
  const orderIds = rawOrders.map((o) => Number(o.id));
  const kitchenIds = Array.from(new Set(rawOrders.map((o) => Number(o.kitchen_id))));

  const itemRows = await db
    .prepare(
      `SELECT * FROM order_items WHERE order_id IN (${orderIds.map(() => '?').join(',')}) ORDER BY id ASC`,
    )
    .bind(...orderIds)
    .all<Record<string, unknown>>();
  const kitchenRows = await db
    .prepare(
      `SELECT id, name FROM kitchens WHERE id IN (${kitchenIds.map(() => '?').join(',')})`,
    )
    .bind(...kitchenIds)
    .all<{ id: number; name: string }>();

  const itemsByOrder = new Map<number, Record<string, unknown>[]>();
  for (const item of itemRows.results) {
    const oid = Number(item.order_id);
    const list = itemsByOrder.get(oid) ?? [];
    list.push(item);
    itemsByOrder.set(oid, list);
  }
  const kitchenName = new Map<number, string>();
  for (const k of kitchenRows.results) kitchenName.set(Number(k.id), k.name);

  return rawOrders.map((o) => ({
    ...o,
    items: itemsByOrder.get(Number(o.id)) ?? [],
    kitchen_name: kitchenName.get(Number(o.kitchen_id)) ?? '',
  }));
}

async function createOrderInternal(
  env: AppEnv,
  params: {
    uid: string;
    kitchenId: number;
    clientRequestId?: string;
    isManager: boolean;
    items: { dishId: number; dishName?: string; quantity: number }[];
    dinerName: string;
    note: string;
    orderDate: string;
    mealTimeType: string;
    mealTimeStart: string | null;
    mealTimeEnd: string | null;
  },
): Promise<{ ok: true; order: Record<string, unknown> } | { ok: false; error: string; status: 400 | 403 | 404 }> {
  const key = params.clientRequestId ?? crypto.randomUUID();
  if (typeof key !== 'string' || !/^[a-zA-Z0-9_-]{1,100}$/.test(key)) {
    return { ok: false, error: 'invalid_request_id', status: 400 };
  }
  const lookup = () => env.DB.prepare(
    'SELECT * FROM orders WHERE kitchen_id = ? AND diner_id = ? AND client_request_id = ?',
  ).bind(params.kitchenId, params.uid, key).first<Record<string, unknown>>();
  const respond = async (row: Record<string, unknown>) => {
    const [order] = await hydrateOrders(env.DB, [row]);
    return { ok: true as const, order };
  };
  if (params.clientRequestId) {
    const existing = await lookup();
    if (existing) return respond(existing);
  }
  if (!Array.isArray(params.items) || params.items.some(i => !i || !Number.isInteger(i.quantity) || i.quantity < 1)) {
    return { ok: false, error: 'quantity_invalid', status: 400 };
  }
  const cleanItems = params.items.filter((i) => Number.isFinite(Number(i.dishId)) && Number(i.quantity) > 0);
  if (cleanItems.length === 0) return { ok: false, error: 'order_items_required', status: 400 };
  if (cleanItems.length > 50) return { ok: false, error: 'order_too_many_items', status: 400 };

  const schedErr = validateOrderSchedule({
    orderDate: params.orderDate,
    mealTimeType: params.mealTimeType,
    mealTimeStart: params.mealTimeStart,
    mealTimeEnd: params.mealTimeEnd,
  });
  if (schedErr) return { ok: false, error: schedErr, status: 400 };

  const kitchen = await env.DB.prepare('SELECT id, owner_id, name, open_status FROM kitchens WHERE id = ?')
    .bind(params.kitchenId)
    .first<{ id: number; owner_id: string; name: string; open_status: string }>();
  if (!kitchen) return { ok: false, error: 'kitchen_not_found', status: 404 };
  if (!params.isManager && normalizeOpenStatus(kitchen.open_status) === 'closed') {
    return { ok: false, error: 'kitchen_closed', status: 400 };
  }

  // Server-authoritative dish validation (belonging to kitchen, available, visible to diner)
  const dishIds = Array.from(new Set(cleanItems.map((i) => Number(i.dishId))));
  const dishRows = await env.DB.prepare(
    `SELECT id, kitchen_id, name, is_available, is_public FROM dishes
     WHERE id IN (${dishIds.map(() => '?').join(',')})`,
  )
    .bind(...dishIds)
    .all<{ id: number; kitchen_id: number; name: string; is_available: number; is_public: number }>();
  const dishById = new Map(dishRows.results.map((d) => [Number(d.id), d]));

  const validatedItems: { dishId: number; dishName: string; quantity: number }[] = [];
  for (const item of cleanItems) {
    const qty = Math.floor(Number(item.quantity));
    if (qty <= 0 || qty > 99) return { ok: false, error: 'quantity_invalid', status: 400 };
    const dish = dishById.get(Number(item.dishId));
    if (!dish || Number(dish.kitchen_id) !== params.kitchenId) {
      return { ok: false, error: 'dish_not_in_kitchen', status: 400 };
    }
    if (!params.isManager && Number(dish.is_public) === 0) {
      return { ok: false, error: 'dish_not_in_kitchen', status: 403 };
    }
    if (Number(dish.is_available) === 0) {
      return { ok: false, error: `dish_not_orderable:${dish.name}`, status: 400 };
    }
    validatedItems.push({ dishId: dish.id, dishName: dish.name, quantity: qty });
  }

  const now = nowIso();
  const summary = validatedItems.map((i) => `${i.dishName}×${i.quantity}`).join('、');
  const scope = [params.kitchenId, params.uid, key] as const;
  try {
    await env.DB.batch([
      env.DB.prepare(
        `INSERT INTO orders
          (kitchen_id, diner_id, client_request_id, owner_id, diner_name, status, note,
           order_date, meal_time_type, meal_time_start, meal_time_end, created_at)
         VALUES (?, ?, ?, ?, ?, 'pending', ?, ?, ?, ?, ?, ?)`,
      ).bind(...scope, kitchen.owner_id, params.dinerName, params.note, params.orderDate,
        params.mealTimeType, params.mealTimeStart, params.mealTimeEnd, now),
      env.DB.prepare(
        `INSERT INTO order_items (order_id, dish_id, dish_name, quantity)
         SELECT o.id, j.value ->> '$.dishId', j.value ->> '$.dishName', j.value ->> '$.quantity'
         FROM orders o, json_each(?) j
         WHERE o.kitchen_id = ? AND o.diner_id = ? AND o.client_request_id = ?`,
      ).bind(JSON.stringify(validatedItems), ...scope),
      env.DB.prepare(
        `INSERT INTO notifications (user_id, kitchen_id, order_id, title, body, created_at)
         SELECT m.user_id, o.kitchen_id, o.id, ?, ?, ?
         FROM orders o JOIN kitchen_members m ON m.kitchen_id = o.kitchen_id
         WHERE o.kitchen_id = ? AND o.diner_id = ? AND o.client_request_id = ?
           AND m.role IN ('owner','chef','member') AND m.user_id <> o.diner_id`,
      ).bind(`${params.dinerName} 刚点了菜`, summary, now, ...scope),
    ]);
  } catch (error) {
    // Another request with this key may have committed while we validated the menu.
    const winner = await lookup();
    if (winner) return respond(winner);
    throw error;
  }
  return respond((await lookup())!);
}

app.post('/api/orders', async (c) => {
  const uid = c.get('userId');
  const body = await c.req.json<{
    clientRequestId?: string;
    kitchenId?: number;
    items?: { dishId: number; dishName?: string; quantity: number }[];
    dinerName?: string;
    note?: string;
    orderDate?: string;
    mealTimeType?: string;
    mealTimeStart?: string | null;
    mealTimeEnd?: string | null;
  }>();
  const kitchenId = Number(body.kitchenId);
  if (!(await canViewKitchen(c.env, kitchenId, uid))) {
    return c.json({ error: 'forbidden' }, 403);
  }
  const membership = await getMembership(c.env.DB, kitchenId, uid);

  const result = await createOrderInternal(c.env, {
    clientRequestId: body.clientRequestId,
    uid,
    kitchenId,
    isManager: membership?.canManage === true,
    items: body.items ?? [],
    dinerName: (body.dinerName ?? '').trim() || c.get('userName') || '朋友',
    note: (body.note ?? '').trim(),
    orderDate: body.orderDate || todayBeijingDate(),
    mealTimeType: body.mealTimeType || 'asap',
    mealTimeStart: body.mealTimeStart ?? null,
    mealTimeEnd: body.mealTimeEnd ?? null,
  });
  if (!result.ok) return c.json({ error: result.error }, result.status);
  return c.json({ order: result.order }, 201);
});

app.get('/api/orders/mine', async (c) => {
  const uid = c.get('userId');
  const rows = await c.env.DB.prepare(
    'SELECT * FROM orders WHERE diner_id = ? ORDER BY created_at DESC LIMIT 60',
  )
    .bind(uid)
    .all<Record<string, unknown>>();
  return c.json({ orders: await hydrateOrders(c.env.DB, rows.results) });
});

app.get('/api/orders/received', async (c) => {
  const uid = c.get('userId');
  const rawIds = (c.req.query('kitchenIds') ?? '')
    .split(',')
    .map((s) => Number(s.trim()))
    .filter(Number.isFinite);
  if (rawIds.length === 0) return c.json({ orders: [] });

  // Restrict strictly to kitchens the caller manages (owner / chef)
  const memberRows = await c.env.DB.prepare(
    `SELECT kitchen_id FROM kitchen_members
     WHERE user_id = ? AND role IN ('owner', 'chef', 'member')
       AND kitchen_id IN (${rawIds.map(() => '?').join(',')})`,
  )
    .bind(uid, ...rawIds)
    .all<{ kitchen_id: number }>();
  const allowedIds = memberRows.results.map((r) => Number(r.kitchen_id));
  if (allowedIds.length === 0) return c.json({ orders: [] });

  const rows = await c.env.DB.prepare(
    `SELECT * FROM orders WHERE kitchen_id IN (${allowedIds.map(() => '?').join(',')})
     ORDER BY created_at DESC LIMIT 60`,
  )
    .bind(...allowedIds)
    .all<Record<string, unknown>>();
  return c.json({ orders: await hydrateOrders(c.env.DB, rows.results) });
});

app.get('/api/orders/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const order = await c.env.DB.prepare('SELECT * FROM orders WHERE id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  if (!order) return c.json({ error: 'order_not_found' }, 404);
  const isDiner = String(order.diner_id) === uid;
  const m = await getMembership(c.env.DB, Number(order.kitchen_id), uid);
  // Guests cannot inspect other diners' orders
  if (!isDiner && !m?.canManage) return c.json({ error: 'forbidden' }, 403);
  const [hydrated] = await hydrateOrders(c.env.DB, [order]);
  return c.json({ order: hydrated });
});

app.post('/api/orders/:id/ack', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const order = await c.env.DB.prepare(
    'SELECT kitchen_id, diner_id, status, acked_at FROM orders WHERE id = ?',
  )
    .bind(id)
    .first<{ kitchen_id: number; diner_id: string; status: string; acked_at: string | null }>();
  if (!order) return c.json({ error: 'order_not_found' }, 404);
  const m = await getMembership(c.env.DB, order.kitchen_id, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);
  if (order.status !== 'pending') return c.json({ error: 'order_not_pending' }, 400);

  const now = nowIso();
  const stmts: D1PreparedStatement[] = [
    c.env.DB.prepare('UPDATE orders SET acked_at = COALESCE(acked_at, ?) WHERE id = ?').bind(now, id),
  ];
  if (!order.acked_at && order.diner_id !== uid) {
    stmts.push(
      c.env.DB.prepare(
        `INSERT INTO notifications (user_id, kitchen_id, order_id, title, body, created_at)
         VALUES (?, ?, ?, '大厨已看到你的点单', '正在安排中', ?)`,
      ).bind(order.diner_id, order.kitchen_id, id, now),
    );
  }
  await c.env.DB.batch(stmts);
  return c.json({ ok: true });
});

// Concurrency-safe order acceptance supporting Phase 4 inventory modes ('light' | 'smart' | 'exact'):
// - light: accepts directly without stock blocking
// - smart: accepts directly and auto-adds missing/out ingredients to shopping list
// - exact + instant (order_date <= today): checks available stock (stock - reserved) and deducts atomically with rollback
// - exact + future reservation (order_date > today): allows shortage! Reserves available stock in stock_reservations and adds shortfall to shopping_list_items
app.post('/api/orders/:id/accept', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const order = await c.env.DB.prepare('SELECT * FROM orders WHERE id = ?')
    .bind(id)
    .first<{
      id: number;
      kitchen_id: number;
      diner_id: string;
      diner_name: string;
      status: string;
      order_date: string;
      acked_at: string | null;
    }>();
  if (!order) return c.json({ error: 'order_not_found' }, 404);
  const m = await getMembership(c.env.DB, order.kitchen_id, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);
  if (order.status !== 'pending') return c.json({ error: 'order_not_pending' }, 400);

  // Step 1: Atomically claim this pending order so concurrent accept calls cannot double-deduct or double-reserve
  const claim = await c.env.DB.prepare(
    `UPDATE orders SET status = 'accepting' WHERE id = ? AND status = 'pending'`,
  )
    .bind(id)
    .run();
  if ((claim.meta.changes ?? 0) === 0) {
    return c.json({ error: 'order_not_pending' }, 400);
  }

  const restorePending = async () => {
    await c.env.DB.prepare(`UPDATE orders SET status = 'pending' WHERE id = ? AND status = 'accepting'`)
      .bind(id)
      .run();
  };

  try {
    const kitchen = await c.env.DB.prepare(
      'SELECT name, link_ingredients, inventory_mode FROM kitchens WHERE id = ?',
    )
      .bind(order.kitchen_id)
      .first<{ name: string; link_ingredients: number; inventory_mode?: string }>();
    const inventoryMode = normalizeInventoryMode(
      kitchen?.inventory_mode,
      (kitchen?.link_ingredients ?? 1) !== 0,
    );
    const today = todayBeijingDate();
    const isFutureReservation = String(order.order_date ?? '') > today;

    const deductedLogEntries: { ingId: number; need: number; after: number; alertThreshold: number }[] = [];
    const reservationEntries: { ingId: number; amount: number }[] = [];
    const autoShoppingEntries: {
      ingId: number;
      name: string;
      amount: number | null;
      unit: string;
      note: string;
    }[] = [];

    if (inventoryMode !== 'light') {
      const items = await c.env.DB.prepare(
        'SELECT dish_id, dish_name, quantity FROM order_items WHERE order_id = ?',
      )
        .bind(id)
        .all<{ dish_id: number | null; dish_name: string; quantity: number }>();
      const recipes = await c.env.DB.prepare(
        'SELECT dish_id, ingredient_id, amount FROM dish_ingredients WHERE kitchen_id = ?',
      )
        .bind(order.kitchen_id)
        .all<{ dish_id: number; ingredient_id: number; amount: number }>();
      const ings = await c.env.DB.prepare('SELECT * FROM ingredients WHERE kitchen_id = ?')
        .bind(order.kitchen_id)
        .all<{
          id: number;
          name: string;
          unit: string;
          stock: number;
          alert_threshold: number;
          stock_status: string;
          expires_at: string | null;
        }>();

      const wanted = new Map<number, number>();
      const dishNameById = new Map<number, string>();
      for (const item of items.results) {
        if (item.dish_id != null) {
          wanted.set(item.dish_id, (wanted.get(item.dish_id) ?? 0) + item.quantity);
          dishNameById.set(item.dish_id, item.dish_name);
        }
      }

      const needed = new Map<number, number>();
      const dishNames = new Map<number, string[]>();
      for (const r of recipes.results) {
        const qty = wanted.get(r.dish_id) ?? 0;
        if (qty > 0 && r.amount > 0) {
          needed.set(r.ingredient_id, (needed.get(r.ingredient_id) ?? 0) + r.amount * qty);
          const list = dishNames.get(r.ingredient_id) ?? [];
          const dn = dishNameById.get(r.dish_id);
          if (dn && !list.includes(dn)) list.push(dn);
          dishNames.set(r.ingredient_id, list);
        }
      }

      const ingById = new Map(ings.results.map((i) => [i.id, i]));
      const sortedNeeded = Array.from(needed.entries()).sort((a, b) => a[0] - b[0]);

      if (inventoryMode === 'smart') {
        // Smart mode: never block acceptance; queue 'out' or expired ingredients into shopping list
        for (const [ingId] of sortedNeeded) {
          const ing = ingById.get(ingId);
          if (!ing) continue;
          const st = normalizeStockStatus(ing.stock_status);
          const isExpired = ing.expires_at != null && ing.expires_at.slice(0, 10) < today;
          if (st === 'out' || isExpired) {
            autoShoppingEntries.push({
              ingId: ing.id,
              name: ing.name,
              amount: null,
              unit: ing.unit || '适量',
              note: `来自${order.diner_name}的点单（${(dishNames.get(ingId) ?? []).join('、')}）`,
            });
          }
        }
      } else if (inventoryMode === 'exact' && isFutureReservation) {
        // Exact mode + future reservation: allow shortage! Reserve available stock & send shortfall to shopping list
        const reservedMap = await getReservedStockMap(c.env.DB, order.kitchen_id);
        for (const [ingId, rawNeed] of sortedNeeded) {
          const ing = ingById.get(ingId);
          if (!ing) continue;
          const need = round1(rawNeed);
          const alreadyReserved = reservedMap.get(ingId) ?? 0;
          const isExpired = ing.expires_at != null && ing.expires_at.slice(0, 10) < order.order_date;
          const available = isExpired ? 0 : Math.max(0, round1(ing.stock - alreadyReserved));
          const toReserve = round1(Math.min(available, need));
          const shortfall = round1(Math.max(0, need - toReserve));
          if (toReserve > 0) {
            reservationEntries.push({ ingId: ing.id, amount: toReserve });
          }
          if (shortfall > 0) {
            autoShoppingEntries.push({
              ingId: ing.id,
              name: ing.name,
              amount: shortfall,
              unit: ing.unit,
              note: `${order.order_date} 预约备菜（${(dishNames.get(ingId) ?? []).join('、')}）`,
            });
          }
        }
      } else if (inventoryMode === 'exact') {
        // Exact mode + instant order (today): enforce stock + reservations and deduct atomically
        const reservedMap = await getReservedStockMap(c.env.DB, order.kitchen_id);
        const problems: {
          ingredient_id: number;
          ingredient_name: string;
          unit: string;
          needed: number;
          stock: number;
          short: number;
          dishes: string;
        }[] = [];

        for (const [ingId, rawNeed] of sortedNeeded) {
          const ing = ingById.get(ingId);
          if (!ing) continue;
          const need = round1(rawNeed);
          const reserved = reservedMap.get(ingId) ?? 0;
          const available = Math.max(0, round1(ing.stock - reserved));
          const isExpired = ing.expires_at != null && ing.expires_at.slice(0, 10) < today;
          if (isExpired || need > available) {
            problems.push({
              ingredient_id: ing.id,
              ingredient_name: isExpired ? `${ing.name}（已过期）` : ing.name,
              unit: ing.unit,
              needed: need,
              stock: available,
              short: round1(Math.max(0, need - available)),
              dishes: (dishNames.get(ingId) ?? []).join('、'),
            });
          }
        }

        if (problems.length > 0) {
          await restorePending();
          return c.json({ ok: false, problems });
        }

        // Step 2: Conditional atomic deduction per ingredient respecting active reservations; rollback on contention
        for (const [ingId, rawNeed] of sortedNeeded) {
          const ing = ingById.get(ingId);
          if (!ing) continue;
          const need = round1(rawNeed);
          const reserved = reservedMap.get(ingId) ?? 0;
          const minRequiredStock = round1(need + reserved);
          const upd = await c.env.DB.prepare(
            'UPDATE ingredients SET stock = ROUND(stock - ?, 1) WHERE id = ? AND ROUND(stock, 1) >= ?',
          )
            .bind(need, ingId, minRequiredStock)
            .run();

          if ((upd.meta.changes ?? 0) === 0) {
            if (deductedLogEntries.length > 0) {
              await c.env.DB.batch(
                deductedLogEntries.map((d) =>
                  c.env.DB.prepare('UPDATE ingredients SET stock = ROUND(stock + ?, 1) WHERE id = ?').bind(
                    d.need,
                    d.ingId,
                  ),
                ),
              );
            }
            await restorePending();
            const latest = await c.env.DB.prepare('SELECT stock FROM ingredients WHERE id = ?')
              .bind(ingId)
              .first<{ stock: number }>();
            const curAvail = Math.max(0, round1(Number(latest?.stock ?? 0) - reserved));
            return c.json({
              ok: false,
              problems: [
                {
                  ingredient_id: ing.id,
                  ingredient_name: ing.name,
                  unit: ing.unit,
                  needed: need,
                  stock: curAvail,
                  short: round1(Math.max(0, need - curAvail)),
                  dishes: (dishNames.get(ingId) ?? []).join('、'),
                },
              ],
            });
          }

          const afterRow = await c.env.DB.prepare('SELECT stock FROM ingredients WHERE id = ?')
            .bind(ingId)
            .first<{ stock: number }>();
          deductedLogEntries.push({
            ingId,
            need,
            after: round1(Number(afterRow?.stock ?? 0)),
            alertThreshold: Number(ing.alert_threshold ?? 0),
          });
        }
      }
    }

    // Step 3: Finalize accepted order + stock logs / reservations / auto shopping items + diner notification
    const now = nowIso();
    const finalStatements: D1PreparedStatement[] = [
      ...deductedLogEntries.flatMap((d) => [
        c.env.DB.prepare('UPDATE ingredients SET stock_status = ? WHERE id = ?').bind(
          deriveStockStatusFromNumbers(d.after, d.alertThreshold),
          d.ingId,
        ),
        c.env.DB.prepare(
          `INSERT INTO stock_logs (kitchen_id, actor_id, order_id, ingredient_id, mode, change, balance, reason, created_at)
           VALUES (?, ?, ?, ?, 'order', ?, ?, ?, ?)`,
        ).bind(
          order.kitchen_id,
          uid,
          id,
          d.ingId,
          -d.need,
          d.after,
          `做菜用掉（${order.diner_name}点的）`,
          now,
        ),
      ]),
      ...reservationEntries.map((r) =>
        c.env.DB.prepare(
          `INSERT INTO stock_reservations (kitchen_id, order_id, ingredient_id, amount, status, created_at, updated_at)
           VALUES (?, ?, ?, ?, 'reserved', ?, ?)
           ON CONFLICT(order_id, ingredient_id) DO UPDATE SET amount = excluded.amount, status = 'reserved', updated_at = excluded.updated_at`,
        ).bind(order.kitchen_id, id, r.ingId, r.amount, now, now),
      ),
      ...autoShoppingEntries.map((s) =>
        c.env.DB.prepare(
          `INSERT INTO shopping_list_items
             (kitchen_id, ingredient_id, name, amount, unit, source_type, source_order_ids, note, checked, created_by, created_at, updated_at)
           VALUES (?, ?, ?, ?, ?, 'order', ?, ?, 0, ?, ?, ?)`,
        ).bind(
          order.kitchen_id,
          s.ingId,
          s.name,
          s.amount,
          s.unit,
          JSON.stringify([id]),
          s.note,
          uid,
          now,
          now,
        ),
      ),
      c.env.DB.prepare(
        `UPDATE orders SET status = 'accepted', acked_at = COALESCE(acked_at, ?), decided_at = ?
         WHERE id = ? AND status = 'accepting'`,
      ).bind(now, now, id),
    ];
    if (order.diner_id !== uid) {
      finalStatements.push(
        c.env.DB.prepare(
          `INSERT INTO notifications (user_id, kitchen_id, order_id, title, body, created_at)
           VALUES (?, ?, ?, ?, ?, ?)`,
        ).bind(
          order.diner_id,
          order.kitchen_id,
          id,
          isFutureReservation
            ? `${kitchen?.name ?? '厨房'}已确认你的预约`
            : `${kitchen?.name ?? '厨房'}开始做了`,
          isFutureReservation ? `主厨已接下 ${order.order_date} 的预约，会提前备菜` : '主厨已接单，正在准备中',
          now,
        ),
      );
    }
    await c.env.DB.batch(finalStatements);
    return c.json({
      ok: true,
      problems: [],
      is_reservation: isFutureReservation,
      reserved_count: reservationEntries.length,
      shopping_added: autoShoppingEntries.length,
    });
  } catch (err) {
    await restorePending();
    throw err;
  }
});

app.post('/api/orders/:id/finish', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const order = await c.env.DB.prepare('SELECT kitchen_id, diner_id, diner_name, status FROM orders WHERE id = ?')
    .bind(id)
    .first<{ kitchen_id: number; diner_id: string; diner_name: string; status: string }>();
  if (!order) return c.json({ error: 'order_not_found' }, 404);
  const m = await getMembership(c.env.DB, order.kitchen_id, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);
  if (order.status === 'done') return c.json({ ok: true });
  if (order.status !== 'accepted') return c.json({ error: 'order_not_accepted' }, 400);

  const now = nowIso();
  // Idempotently consume any active stock reservations tied to this order upon completion
  const activeRes = await c.env.DB.prepare(
    `SELECT sr.id, sr.ingredient_id, sr.amount, i.stock, i.alert_threshold
     FROM stock_reservations sr
     JOIN ingredients i ON i.id = sr.ingredient_id
     WHERE sr.order_id = ? AND sr.status = 'reserved'`,
  )
    .bind(id)
    .all<{ id: number; ingredient_id: number; amount: number; stock: number; alert_threshold: number }>();

  const stmts: D1PreparedStatement[] = [
    c.env.DB.prepare(`UPDATE orders SET status = 'done', done_at = ? WHERE id = ? AND status = 'accepted'`).bind(
      now,
      id,
    ),
  ];

  for (const r of activeRes.results) {
    const deduct = round1(Math.min(Number(r.stock), Number(r.amount)));
    const nextStock = Math.max(0, round1(Number(r.stock) - deduct));
    const nextStatus = deriveStockStatusFromNumbers(nextStock, Number(r.alert_threshold ?? 0));
    stmts.push(
      c.env.DB.prepare(
        `UPDATE stock_reservations SET status = 'consumed', updated_at = ? WHERE id = ? AND status = 'reserved'`,
      ).bind(now, r.id),
    );
    if (deduct > 0) {
      stmts.push(
        c.env.DB.prepare('UPDATE ingredients SET stock = ?, stock_status = ? WHERE id = ?').bind(
          nextStock,
          nextStatus,
          r.ingredient_id,
        ),
        c.env.DB.prepare(
          `INSERT INTO stock_logs (kitchen_id, actor_id, order_id, ingredient_id, mode, change, balance, reason, created_at)
           VALUES (?, ?, ?, ?, 'order', ?, ?, ?, ?)`,
        ).bind(
          order.kitchen_id,
          uid,
          id,
          r.ingredient_id,
          -deduct,
          nextStock,
          `预约出餐核销（${order.diner_name}）`,
          now,
        ),
      );
    }
  }

  if (order.diner_id !== uid) {
    stmts.push(
      c.env.DB.prepare(
        `INSERT INTO notifications (user_id, kitchen_id, order_id, title, body, created_at)
         VALUES (?, ?, ?, '已出餐，快来开饭！', '大厨已经做好了', ?)`,
      ).bind(order.diner_id, order.kitchen_id, id, now),
    );
  }
  await c.env.DB.batch(stmts);
  return c.json({ ok: true, consumed_reservations: activeRes.results.length });
});

// Phase 4: Manager cancels an accepted (e.g. future reservation) order before finishing and releases stock reservations
app.post('/api/orders/:id/release', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const order = await c.env.DB.prepare('SELECT kitchen_id, diner_id, status FROM orders WHERE id = ?')
    .bind(id)
    .first<{ kitchen_id: number; diner_id: string; status: string }>();
  if (!order) return c.json({ error: 'order_not_found' }, 404);
  const m = await getMembership(c.env.DB, order.kitchen_id, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);
  if (order.status !== 'accepted') return c.json({ error: 'order_not_accepted' }, 400);

  const body = await c.req.json<{ reason?: string }>().catch(() => ({ reason: '' }));
  const reason = (body.reason ?? '').trim();
  const now = nowIso();

  const resCountRow = await c.env.DB.prepare(
    `SELECT COUNT(*) AS cnt FROM stock_reservations WHERE order_id = ? AND status = 'reserved'`,
  )
    .bind(id)
    .first<{ cnt: number }>();

  const stmts: D1PreparedStatement[] = [
    c.env.DB.prepare(
      `UPDATE orders SET status = 'cancelled', reject_reason = ?, cancelled_at = ? WHERE id = ? AND status = 'accepted'`,
    ).bind(reason, now, id),
    c.env.DB.prepare(
      `UPDATE stock_reservations SET status = 'released', updated_at = ? WHERE order_id = ? AND status = 'reserved'`,
    ).bind(now, id),
    c.env.DB.prepare(
      `DELETE FROM shopping_list_items
       WHERE kitchen_id = ? AND source_type = 'order' AND checked = 0 AND source_order_ids = ?`,
    ).bind(order.kitchen_id, JSON.stringify([id])),
  ];
  if (order.diner_id !== uid) {
    stmts.push(
      c.env.DB.prepare(
        `INSERT INTO notifications (user_id, kitchen_id, order_id, title, body, created_at)
         VALUES (?, ?, ?, '预约已取消', ?, ?)`,
      ).bind(order.diner_id, order.kitchen_id, id, reason || '主厨已取消本次预约安排', now),
    );
  }
  await c.env.DB.batch(stmts);
  return c.json({ ok: true, released_reservations: Number(resCountRow?.cnt ?? 0) });
});

app.post('/api/orders/:id/reject', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const order = await c.env.DB.prepare('SELECT kitchen_id, diner_id, status FROM orders WHERE id = ?')
    .bind(id)
    .first<{ kitchen_id: number; diner_id: string; status: string }>();
  if (!order) return c.json({ error: 'order_not_found' }, 404);
  const m = await getMembership(c.env.DB, order.kitchen_id, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);
  if (order.status !== 'pending') return c.json({ error: 'order_not_pending' }, 400);

  const body = await c.req.json<{ reason?: string }>();
  const reason = (body.reason ?? '').trim();
  const now = nowIso();
  const stmts: D1PreparedStatement[] = [
    c.env.DB.prepare(
      `UPDATE orders SET status = 'rejected', reject_reason = ?, decided_at = ? WHERE id = ? AND status = 'pending'`,
    ).bind(reason, now, id),
  ];
  if (order.diner_id !== uid) {
    stmts.push(
      c.env.DB.prepare(
        `INSERT INTO notifications (user_id, kitchen_id, order_id, title, body, created_at)
         VALUES (?, ?, ?, '大厨回复暂时做不了', ?, ?)`,
      ).bind(order.diner_id, order.kitchen_id, id, reason || '可以换一道菜试试看', now),
    );
  }
  await c.env.DB.batch(stmts);
  return c.json({ ok: true });
});

app.post('/api/orders/:id/cancel', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const order = await c.env.DB.prepare('SELECT diner_id, status FROM orders WHERE id = ?')
    .bind(id)
    .first<{ diner_id: string; status: string }>();
  if (!order) return c.json({ error: 'order_not_found' }, 404);
  if (order.diner_id !== uid) return c.json({ error: 'forbidden' }, 403);
  if (order.status === 'accepted') return c.json({ error: 'order_already_accepted' }, 400);
  if (order.status !== 'pending') return c.json({ error: 'order_not_cancelable' }, 400);

  const res = await c.env.DB.prepare(
    `UPDATE orders SET status = 'cancelled', cancelled_at = ? WHERE id = ? AND status = 'pending'`,
  )
    .bind(nowIso(), id)
    .run();
  if ((res.meta.changes ?? 0) === 0) return c.json({ error: 'order_not_cancelable' }, 400);
  return c.json({ ok: true });
});

// ---------- Shortage Alerts & Notifications ----------

app.post('/api/shortages', async (c) => {
  const uid = c.get('userId');
  const body = await c.req.json<{
    kitchenId?: number;
    dinerName?: string;
    problems?: {
      dishes?: string;
      ingredientName?: string;
      needed?: number;
      stock?: number;
    }[];
  }>();
  const kitchenId = Number(body.kitchenId);
  if (!(await canViewKitchen(c.env, kitchenId, uid))) return c.json({ error: 'forbidden' }, 403);

  const problems = (body.problems ?? []).slice(0, 20);
  if (problems.length === 0) return c.json({ ok: true });
  const dinerName = (body.dinerName ?? '').trim() || c.get('userName') || '朋友';
  const now = nowIso();
  await c.env.DB.batch(
    problems.map((p) =>
      c.env.DB.prepare(
        `INSERT INTO shortage_alerts (kitchen_id, diner_name, dish_name, ingredient_name, needed, stock, created_at)
         VALUES (?, ?, ?, ?, ?, ?, ?)`,
      ).bind(
        kitchenId,
        dinerName,
        p.dishes || '菜品',
        p.ingredientName || '食材',
        Number(p.needed ?? 0),
        Number(p.stock ?? 0),
        now,
      ),
    ),
  );
  const firstDish = problems[0]?.dishes || '菜品';
  await notifyKitchenManagers(
    c.env.DB,
    kitchenId,
    uid,
    null,
    `${dinerName} 想点「${firstDish}」，厨房缺料`,
    problems.map((p) => p.ingredientName || '食材').join('、'),
    now,
  );
  return c.json({ ok: true }, 201);
});

app.get('/api/shortages', async (c) => {
  const uid = c.get('userId');
  const kitchenId = c.req.query('kitchenId') ? Number(c.req.query('kitchenId')) : null;
  if (kitchenId != null) {
    const m = await getMembership(c.env.DB, kitchenId, uid);
    if (!m?.canManage) return c.json({ alerts: [] });
    const rows = await c.env.DB.prepare(
      'SELECT * FROM shortage_alerts WHERE kitchen_id = ? AND is_read = 0 ORDER BY id DESC',
    )
      .bind(kitchenId)
      .all();
    return c.json({ alerts: rows.results });
  }
  const rows = await c.env.DB.prepare(
    `SELECT s.* FROM shortage_alerts s
     JOIN kitchen_members m ON m.kitchen_id = s.kitchen_id AND m.user_id = ?
     WHERE m.role IN ('owner', 'chef', 'member') AND s.is_read = 0
     ORDER BY s.id DESC`,
  )
    .bind(uid)
    .all();
  return c.json({ alerts: rows.results });
});

// Restricted strictly to shortage alerts in kitchens managed by caller
app.post('/api/shortages/read', async (c) => {
  const uid = c.get('userId');
  const body = await c.req.json<{ ids?: number[] }>();
  const ids = (body.ids ?? []).map(Number).filter(Number.isFinite);
  if (ids.length === 0) return c.json({ ok: true });
  await c.env.DB.prepare(
    `UPDATE shortage_alerts SET is_read = 1
     WHERE id IN (${ids.map(() => '?').join(',')})
       AND kitchen_id IN (
         SELECT kitchen_id FROM kitchen_members
         WHERE user_id = ? AND role IN ('owner', 'chef', 'member')
       )`,
  )
    .bind(...ids, uid)
    .run();
  return c.json({ ok: true });
});

app.get('/api/notifications/unread', async (c) => {
  const uid = c.get('userId');
  const rows = await c.env.DB.prepare(
    'SELECT * FROM notifications WHERE user_id = ? AND is_read = 0 ORDER BY id DESC LIMIT 40',
  )
    .bind(uid)
    .all();
  return c.json({ notifications: rows.results });
});

app.post('/api/notifications/read', async (c) => {
  const uid = c.get('userId');
  const body = await c.req.json<{ ids?: number[] }>();
  const ids = (body.ids ?? []).map(Number).filter(Number.isFinite);
  if (ids.length > 0) {
    await c.env.DB.prepare(
      `UPDATE notifications SET is_read = 1 WHERE user_id = ? AND id IN (${ids.map(() => '?').join(',')})`,
    )
      .bind(uid, ...ids)
      .run();
  } else {
    await c.env.DB.prepare('UPDATE notifications SET is_read = 1 WHERE user_id = ?').bind(uid).run();
  }
  return c.json({ ok: true });
});

// ---------- Ratings & Statistics ----------

app.post('/api/ratings', async (c) => {
  const uid = c.get('userId');
  const body = await c.req.json<{
    kitchenId?: number;
    dishId?: number;
    orderId?: number | null;
    score?: number;
    comment?: string;
    raterName?: string;
  }>();
  const kitchenId = Number(body.kitchenId);
  const dishId = Number(body.dishId);
  const orderId = body.orderId != null ? Number(body.orderId) : null;
  if (!(await canViewKitchen(c.env, kitchenId, uid))) return c.json({ error: 'forbidden' }, 403);

  const dish = await c.env.DB.prepare('SELECT kitchen_id FROM dishes WHERE id = ?')
    .bind(dishId)
    .first<{ kitchen_id: number }>();
  if (!dish || Number(dish.kitchen_id) !== kitchenId) {
    return c.json({ error: 'dish_not_in_kitchen' }, 400);
  }

  const score = Math.max(1, Math.min(5, Math.round(Number(body.score ?? 5))));
  const raterName = (body.raterName ?? '').trim() || c.get('userName') || '朋友';
  const comment = (body.comment ?? '').trim();
  const now = nowIso();

  const existing =
    orderId != null
      ? await c.env.DB.prepare(
          'SELECT id FROM dish_ratings WHERE user_id = ? AND dish_id = ? AND order_id = ?',
        )
          .bind(uid, dishId, orderId)
          .first<{ id: number }>()
      : await c.env.DB.prepare(
          'SELECT id FROM dish_ratings WHERE user_id = ? AND dish_id = ? AND order_id IS NULL',
        )
          .bind(uid, dishId)
          .first<{ id: number }>();

  let ratingId: number;
  if (existing) {
    ratingId = existing.id;
    await c.env.DB.prepare(
      'UPDATE dish_ratings SET score = ?, comment = ?, rater_name = ?, created_at = ? WHERE id = ?',
    )
      .bind(score, comment, raterName, now, ratingId)
      .run();
  } else {
    const res = await c.env.DB.prepare(
      `INSERT INTO dish_ratings (kitchen_id, dish_id, order_id, user_id, rater_name, score, comment, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
    )
      .bind(kitchenId, dishId, orderId, uid, raterName, score, comment, now)
      .run();
    ratingId = Number(res.meta.last_row_id);
  }

  const row = await c.env.DB.prepare('SELECT * FROM dish_ratings WHERE id = ?').bind(ratingId).first();
  return c.json({ rating: row }, 201);
});

// Scoped strictly to kitchens the caller is authorized to view
app.get('/api/ratings', async (c) => {
  const uid = c.get('userId');
  const kitchenId = c.req.query('kitchenId') ? Number(c.req.query('kitchenId')) : null;
  const dishId = c.req.query('dishId') ? Number(c.req.query('dishId')) : null;
  const orderId = c.req.query('orderId') ? Number(c.req.query('orderId')) : null;

  if (kitchenId != null && !(await canViewKitchen(c.env, kitchenId, uid))) {
    return c.json({ error: 'forbidden' }, 403);
  }
  if (dishId != null) {
    const dish = await c.env.DB.prepare('SELECT kitchen_id FROM dishes WHERE id = ?')
      .bind(dishId)
      .first<{ kitchen_id: number }>();
    if (!dish || !(await canViewKitchen(c.env, Number(dish.kitchen_id), uid))) {
      return c.json({ error: 'forbidden' }, 403);
    }
  }
  if (orderId != null) {
    const ord = await c.env.DB.prepare('SELECT kitchen_id, diner_id FROM orders WHERE id = ?')
      .bind(orderId)
      .first<{ kitchen_id: number; diner_id: string }>();
    if (!ord) return c.json({ ratings: [] });
    const m = await getMembership(c.env.DB, Number(ord.kitchen_id), uid);
    if (ord.diner_id !== uid && !m?.canManage) return c.json({ error: 'forbidden' }, 403);
  }

  const allowPublic = isPublicEnabled(c.env);
  const clauses: string[] = [];
  const params: unknown[] = [];

  if (allowPublic) {
    clauses.push(
      '(k.is_public = 1 OR EXISTS (SELECT 1 FROM kitchen_members m WHERE m.kitchen_id = r.kitchen_id AND m.user_id = ?))',
    );
    params.push(uid);
  } else {
    clauses.push('EXISTS (SELECT 1 FROM kitchen_members m WHERE m.kitchen_id = r.kitchen_id AND m.user_id = ?)');
    params.push(uid);
  }
  if (kitchenId != null) {
    clauses.push('r.kitchen_id = ?');
    params.push(kitchenId);
  }
  if (dishId != null) {
    clauses.push('r.dish_id = ?');
    params.push(dishId);
  }
  if (orderId != null) {
    clauses.push('r.order_id = ?');
    params.push(orderId);
  }

  const rows = await c.env.DB.prepare(
    `SELECT r.* FROM dish_ratings r
     JOIN kitchens k ON k.id = r.kitchen_id
     WHERE ${clauses.join(' AND ')}
     ORDER BY r.created_at DESC LIMIT 100`,
  )
    .bind(...params)
    .all();
  return c.json({ ratings: rows.results });
});

app.get('/api/stats/dishes', async (c) => {
  const uid = c.get('userId');
  const kitchenId = c.req.query('kitchenId') ? Number(c.req.query('kitchenId')) : null;
  const allowPublic = isPublicEnabled(c.env);

  let dishRows: D1Result<{ id: number; kitchen_id: number; name: string; kitchen_name: string }>;
  if (kitchenId != null) {
    if (!(await canViewKitchen(c.env, kitchenId, uid))) return c.json({ stats: [] });
    const m = await getMembership(c.env.DB, kitchenId, uid);
    const canManage = m?.canManage === true;
    dishRows = await c.env.DB.prepare(
      `SELECT d.id, d.kitchen_id, d.name, k.name AS kitchen_name
       FROM dishes d JOIN kitchens k ON k.id = d.kitchen_id
       WHERE d.kitchen_id = ? ${canManage ? '' : 'AND d.is_public = 1'}`,
    )
      .bind(kitchenId)
      .all();
  } else if (allowPublic) {
    dishRows = await c.env.DB.prepare(
      `SELECT d.id, d.kitchen_id, d.name, k.name AS kitchen_name
       FROM dishes d
       JOIN kitchens k ON k.id = d.kitchen_id
       LEFT JOIN kitchen_members m ON m.kitchen_id = d.kitchen_id AND m.user_id = ?
       WHERE (m.role IN ('owner', 'chef', 'member'))
          OR (m.id IS NOT NULL AND d.is_public = 1)
          OR (k.is_public = 1 AND d.is_public = 1)`,
    )
      .bind(uid)
      .all();
  } else {
    dishRows = await c.env.DB.prepare(
      `SELECT d.id, d.kitchen_id, d.name, k.name AS kitchen_name
       FROM dishes d
       JOIN kitchens k ON k.id = d.kitchen_id
       JOIN kitchen_members m ON m.kitchen_id = d.kitchen_id AND m.user_id = ?
       WHERE m.role IN ('owner', 'chef', 'member') OR d.is_public = 1`,
    )
      .bind(uid)
      .all();
  }

  const dishIds = dishRows.results.map((d) => d.id);
  if (dishIds.length === 0) return c.json({ stats: [] });
  const ph = dishIds.map(() => '?').join(',');

  const ratingAgg = await c.env.DB.prepare(
    `SELECT dish_id, AVG(score) AS avg_score, COUNT(*) AS cnt
     FROM dish_ratings WHERE dish_id IN (${ph}) GROUP BY dish_id`,
  )
    .bind(...dishIds)
    .all<{ dish_id: number; avg_score: number; cnt: number }>();

  const orderAgg = await c.env.DB.prepare(
    `SELECT oi.dish_id, SUM(oi.quantity) AS qty
     FROM order_items oi
     JOIN orders o ON o.id = oi.order_id
     WHERE oi.dish_id IN (${ph}) AND o.status NOT IN ('cancelled', 'rejected')
     GROUP BY oi.dish_id`,
  )
    .bind(...dishIds)
    .all<{ dish_id: number; qty: number }>();

  const rMap = new Map(ratingAgg.results.map((r) => [r.dish_id, r]));
  const oMap = new Map(orderAgg.results.map((o) => [o.dish_id, Number(o.qty)]));

  const stats = dishRows.results
    .map((d) => ({
      dish_id: d.id,
      kitchen_id: d.kitchen_id,
      dish_name: d.name,
      kitchen_name: d.kitchen_name,
      avg_score: Number(rMap.get(d.id)?.avg_score ?? 0),
      rating_count: Number(rMap.get(d.id)?.cnt ?? 0),
      order_count: oMap.get(d.id) ?? 0,
    }))
    .sort((a, b) => {
      if (b.avg_score !== a.avg_score) return b.avg_score - a.avg_score;
      if (b.rating_count !== a.rating_count) return b.rating_count - a.rating_count;
      return b.order_count - a.order_count;
    });

  return c.json({ stats });
});

app.get('/api/stats/kitchens', async (c) => {
  const uid = c.get('userId');
  const allowPublic = isPublicEnabled(c.env);

  const kRows = allowPublic
    ? await c.env.DB.prepare(
        `SELECT DISTINCT k.id, k.name FROM kitchens k
         LEFT JOIN kitchen_members m ON m.kitchen_id = k.id AND m.user_id = ?
         WHERE k.is_public = 1 OR m.id IS NOT NULL`,
      )
        .bind(uid)
        .all<{ id: number; name: string }>()
    : await c.env.DB.prepare(
        `SELECT k.id, k.name FROM kitchens k
         JOIN kitchen_members m ON m.kitchen_id = k.id AND m.user_id = ?`,
      )
        .bind(uid)
        .all<{ id: number; name: string }>();

  const ids = kRows.results.map((k) => k.id);
  if (ids.length === 0) return c.json({ stats: [] });
  const ph = ids.map(() => '?').join(',');

  const rAgg = await c.env.DB.prepare(
    `SELECT kitchen_id, AVG(score) AS avg_score, COUNT(*) AS cnt
     FROM dish_ratings WHERE kitchen_id IN (${ph}) GROUP BY kitchen_id`,
  )
    .bind(...ids)
    .all<{ kitchen_id: number; avg_score: number; cnt: number }>();

  const oAgg = await c.env.DB.prepare(
    `SELECT kitchen_id, COUNT(*) AS cnt FROM orders
     WHERE kitchen_id IN (${ph}) AND status NOT IN ('cancelled', 'rejected')
     GROUP BY kitchen_id`,
  )
    .bind(...ids)
    .all<{ kitchen_id: number; cnt: number }>();

  const dAgg = await c.env.DB.prepare(
    `SELECT kitchen_id, COUNT(*) AS cnt FROM dishes
     WHERE kitchen_id IN (${ph}) AND is_public = 1 GROUP BY kitchen_id`,
  )
    .bind(...ids)
    .all<{ kitchen_id: number; cnt: number }>();

  const rMap = new Map(rAgg.results.map((r) => [r.kitchen_id, r]));
  const oMap = new Map(oAgg.results.map((o) => [o.kitchen_id, Number(o.cnt)]));
  const dMap = new Map(dAgg.results.map((d) => [d.kitchen_id, Number(d.cnt)]));

  const stats = kRows.results
    .map((k) => ({
      kitchen_id: k.id,
      kitchen_name: k.name,
      avg_score: Number(rMap.get(k.id)?.avg_score ?? 0),
      rating_count: Number(rMap.get(k.id)?.cnt ?? 0),
      total_orders: oMap.get(k.id) ?? 0,
      dish_count: dMap.get(k.id) ?? 0,
    }))
    .sort((a, b) => {
      if (b.avg_score !== a.avg_score) return b.avg_score - a.avg_score;
      return b.rating_count - a.rating_count;
    });

  return c.json({ stats });
});

// ---------- Phase 3: AI Quick Menu Creation (Staging Drafts + Explicit Confirmation) ----------

function arrayBufferToBase64(buf: ArrayBuffer): string {
  const bytes = new Uint8Array(buf);
  let binary = '';
  const chunkSize = 0x8000;
  for (let i = 0; i < bytes.length; i += chunkSize) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunkSize));
  }
  return btoa(binary);
}

function parseJsonIngredients(raw: unknown): AiSuggestedIngredient[] {
  if (Array.isArray(raw)) return raw as AiSuggestedIngredient[];
  if (typeof raw === 'string' && raw.trim().startsWith('[')) {
    try {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed)) return parsed as AiSuggestedIngredient[];
    } catch {
      return [];
    }
  }
  return [];
}

function mapAiBatchRow(row: Record<string, unknown>) {
  return {
    id: Number(row.id),
    kitchen_id: Number(row.kitchen_id),
    user_id: String(row.user_id ?? ''),
    mode: String(row.mode ?? 'text'),
    provider: String(row.provider ?? 'fallback'),
    model: String(row.model ?? ''),
    degraded: Number(row.degraded ?? 0) !== 0,
    warning: String(row.warning ?? ''),
    source_summary: String(row.source_summary ?? ''),
    status: String(row.status ?? 'draft'),
    created_at: String(row.created_at ?? nowIso()),
    confirmed_at: row.confirmed_at ? String(row.confirmed_at) : null,
  };
}

function mapAiDraftRow(row: Record<string, unknown>) {
  return {
    id: Number(row.id),
    batch_id: Number(row.batch_id),
    kitchen_id: Number(row.kitchen_id),
    name: String(row.name ?? ''),
    category_name: String(row.category_name ?? ''),
    description: String(row.description ?? ''),
    recipe: String(row.recipe ?? ''),
    tags: parseJsonArray(row.tags),
    image_paths: parseJsonArray(row.image_paths),
    suggested_ingredients: parseJsonIngredients(row.suggested_ingredients),
    is_signature: Number(row.is_signature ?? 0) !== 0,
    confidence: Number(row.confidence ?? 0.85),
    status: String(row.status ?? 'pending'),
    created_dish_id: row.created_dish_id != null ? Number(row.created_dish_id) : null,
    created_at: String(row.created_at ?? nowIso()),
    updated_at: String(row.updated_at ?? nowIso()),
  };
}

async function getAiQuotaState(env: AppEnv, userId: string) {
  const cfg = resolveAiConfig(env);
  const ent = await getUserEntitlement(env.DB, userId, cfg.dailyQuota);
  const today = todayBeijingDate();
  const row = await env.DB.prepare(
    'SELECT COUNT(*) AS cnt FROM ai_usage_logs WHERE user_id = ? AND usage_date = ?',
  )
    .bind(userId, today)
    .first<{ cnt: number }>();
  const usedToday = Number(row?.cnt ?? 0);
  return {
    cfg,
    today,
    dailyQuota: ent.aiDailyQuota,
    usedToday,
    remainingToday: Math.max(0, ent.aiDailyQuota - usedToday),
  };
}

async function persistAiBatchAndDrafts(params: {
  db: D1Database;
  kitchenId: number;
  userId: string;
  mode: AiMode;
  provider: string;
  model: string;
  degraded: boolean;
  warning: string;
  sourceSummary: string;
  today: string;
  drafts: ReturnType<typeof validateAiDishDraftList>;
}) {
  const now = nowIso();
  const batchRes = await params.db
    .prepare(
      `INSERT INTO ai_menu_batches
         (kitchen_id, user_id, mode, provider, model, degraded, warning, source_summary, status, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, 'draft', ?)`,
    )
    .bind(
      params.kitchenId,
      params.userId,
      params.mode,
      params.provider,
      params.model,
      params.degraded ? 1 : 0,
      params.warning,
      params.sourceSummary.slice(0, 200),
      now,
    )
    .run();

  const batchId = Number(batchRes.meta.last_row_id);
  const stmts: D1PreparedStatement[] = params.drafts.map((d) =>
    params.db
      .prepare(
        `INSERT INTO ai_dish_drafts
           (batch_id, kitchen_id, name, category_name, description, recipe, tags, image_paths, suggested_ingredients, is_signature, confidence, status, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'pending', ?, ?)`,
      )
      .bind(
        batchId,
        params.kitchenId,
        d.name,
        d.categoryName,
        d.description,
        d.recipe,
        JSON.stringify(d.tags),
        JSON.stringify(d.imagePaths),
        JSON.stringify(d.suggestedIngredients),
        d.isSignature ? 1 : 0,
        d.confidence,
        now,
        now,
      ),
  );
  stmts.push(
    params.db
      .prepare(
        `INSERT INTO ai_usage_logs (user_id, kitchen_id, mode, provider, degraded, draft_count, usage_date, created_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
      )
      .bind(
        params.userId,
        params.kitchenId,
        params.mode,
        params.provider,
        params.degraded ? 1 : 0,
        params.drafts.length,
        params.today,
        now,
      ),
  );
  await params.db.batch(stmts);

  const batchRow = await params.db
    .prepare('SELECT * FROM ai_menu_batches WHERE id = ?')
    .bind(batchId)
    .first<Record<string, unknown>>();
  const draftRows = await params.db
    .prepare('SELECT * FROM ai_dish_drafts WHERE batch_id = ? ORDER BY id ASC')
    .bind(batchId)
    .all<Record<string, unknown>>();

  return {
    batch: mapAiBatchRow(batchRow!),
    drafts: draftRows.results.map(mapAiDraftRow),
  };
}

app.get('/api/ai/status', async (c) => {
  const uid = c.get('userId');
  const q = await getAiQuotaState(c.env, uid);
  return c.json({
    configured: q.cfg.provider === 'openai_compatible',
    provider: q.cfg.provider,
    text_model: q.cfg.provider === 'openai_compatible' ? q.cfg.textModel : 'local-culinary-parser-v1',
    vision_model: q.cfg.provider === 'openai_compatible' ? q.cfg.visionModel : 'local-vision-fallback-v1',
    daily_quota: q.dailyQuota,
    used_today: q.usedToday,
    remaining_today: q.remainingToday,
    modes: ['text', 'photo', 'batch_photo', 'recipe_extract'],
  });
});

app.post('/api/kitchens/:id/ai/parse-text', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{ prompt?: string; maxDishes?: number }>();
  const prompt = (body.prompt ?? '').trim();
  if (!prompt) return c.json({ error: 'ai_prompt_required' }, 400);
  if (prompt.length > 2000) return c.json({ error: 'ai_prompt_too_long' }, 400);

  const allowedBurst = await checkRateLimit(c.env.DB, `ai_burst:${uid}`, 15, 300);
  if (!allowedBurst) return c.json({ error: 'rate_limited' }, 429);

  const quota = await getAiQuotaState(c.env, uid);
  if (quota.remainingToday <= 0) {
    return c.json({ error: 'ai_quota_exceeded', daily_quota: quota.dailyQuota, used_today: quota.usedToday }, 429);
  }

  const catRows = await c.env.DB.prepare(
    'SELECT name FROM categories WHERE kitchen_id = ? ORDER BY sort_order ASC, id ASC',
  )
    .bind(kitchenId)
    .all<{ name: string }>();
  const existingCategories = catRows.results.map((r) => r.name);
  const maxDishes = Math.min(Math.max(Number(body.maxDishes ?? 15) || 15, 1), 20);

  const service = createAiService(quota.cfg);
  const result = await service.parseNaturalLanguageMenu({
    prompt,
    existingCategories,
    maxDishes,
  });

  const saved = await persistAiBatchAndDrafts({
    db: c.env.DB,
    kitchenId,
    userId: uid,
    mode: 'text',
    provider: result.provider,
    model: result.model,
    degraded: result.degraded,
    warning: result.warning,
    sourceSummary: prompt,
    today: quota.today,
    drafts: result.drafts,
  });

  return c.json(
    {
      batch: saved.batch,
      drafts: saved.drafts,
      warning: result.warning,
      quota: {
        daily_quota: quota.dailyQuota,
        used_today: quota.usedToday + 1,
        remaining_today: Math.max(0, quota.remainingToday - 1),
      },
    },
    201,
  );
});

app.post('/api/kitchens/:id/ai/recognize-photos', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{
    imagePaths?: string[];
    hint?: string;
    mode?: string;
    recipeText?: string;
  }>();

  const rawMode = (body.mode ?? 'photo').trim().toLowerCase();
  const mode: AiMode =
    rawMode === 'recipe_extract'
      ? 'recipe_extract'
      : rawMode === 'batch_photo'
        ? 'batch_photo'
        : 'photo';

  const recipeText = (body.recipeText ?? '').trim();
  const hint = (body.hint ?? '').trim().slice(0, 400);
  const rawPaths = Array.isArray(body.imagePaths) ? body.imagePaths : [];
  if (rawPaths.length > 9) return c.json({ error: 'ai_too_many_images' }, 400);

  // Security: every R2 path must be valid and owned by the calling user (prevents cross-user R2 read)
  const validPaths = sanitizeImagePaths(rawPaths).filter((p) => p.startsWith(`${uid}/`));
  if (mode !== 'recipe_extract' && validPaths.length === 0) {
    return c.json({ error: 'ai_images_required' }, 400);
  }
  if (mode === 'recipe_extract' && validPaths.length === 0 && !recipeText) {
    return c.json({ error: 'ai_prompt_required' }, 400);
  }
  if (recipeText.length > 4000) return c.json({ error: 'ai_prompt_too_long' }, 400);

  const allowedBurst = await checkRateLimit(c.env.DB, `ai_burst:${uid}`, 15, 300);
  if (!allowedBurst) return c.json({ error: 'rate_limited' }, 429);

  const quota = await getAiQuotaState(c.env, uid);
  if (quota.remainingToday <= 0) {
    return c.json({ error: 'ai_quota_exceeded', daily_quota: quota.dailyQuota, used_today: quota.usedToday }, 429);
  }

  const images: AiImageInput[] = [];
  for (const path of validPaths) {
    const obj = await c.env.IMAGES.get(path);
    if (!obj) continue;
    const mimeType = obj.httpMetadata?.contentType || 'image/jpeg';
    let base64 = '';
    // Only load bytes into memory when cloud vision model is actually enabled
    if (quota.cfg.provider === 'openai_compatible') {
      const buf = await obj.arrayBuffer();
      if (buf.byteLength <= 5 * 1024 * 1024) {
        base64 = arrayBufferToBase64(buf);
      }
    }
    images.push({
      path,
      mimeType,
      base64,
      filenameHint: path.split('/').pop() ?? '',
    });
  }

  if (mode !== 'recipe_extract' && images.length === 0) {
    return c.json({ error: 'ai_images_not_found' }, 404);
  }

  const catRows = await c.env.DB.prepare(
    'SELECT name FROM categories WHERE kitchen_id = ? ORDER BY sort_order ASC, id ASC',
  )
    .bind(kitchenId)
    .all<{ name: string }>();
  const existingCategories = catRows.results.map((r) => r.name);

  const service = createAiService(quota.cfg);
  const effectiveMode: AiMode =
    mode === 'photo' && images.length > 1 ? 'batch_photo' : mode;
  const result =
    effectiveMode === 'recipe_extract'
      ? await service.extractRecipe({ recipeText, images, existingCategories })
      : await service.recognizeFoodPhotos({ images, hint, existingCategories });

  const saved = await persistAiBatchAndDrafts({
    db: c.env.DB,
    kitchenId,
    userId: uid,
    mode: effectiveMode,
    provider: result.provider,
    model: result.model,
    degraded: result.degraded,
    warning: result.warning,
    sourceSummary:
      effectiveMode === 'recipe_extract'
        ? (recipeText || `菜谱截图 ${images.length} 张`)
        : (hint || `菜品照片 ${images.length} 张`),
    today: quota.today,
    drafts: result.drafts,
  });

  return c.json(
    {
      batch: saved.batch,
      drafts: saved.drafts,
      warning: result.warning,
      quota: {
        daily_quota: quota.dailyQuota,
        used_today: quota.usedToday + 1,
        remaining_today: Math.max(0, quota.remainingToday - 1),
      },
    },
    201,
  );
});

app.get('/api/kitchens/:id/ai/drafts', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const batchRows = await c.env.DB.prepare(
    `SELECT * FROM ai_menu_batches
     WHERE kitchen_id = ? AND status = 'draft'
     ORDER BY id DESC LIMIT 10`,
  )
    .bind(kitchenId)
    .all<Record<string, unknown>>();

  const batches = batchRows.results.map(mapAiBatchRow);
  if (batches.length === 0) return c.json({ batches: [] });

  const ph = batches.map(() => '?').join(',');
  const draftRows = await c.env.DB.prepare(
    `SELECT * FROM ai_dish_drafts
     WHERE batch_id IN (${ph}) AND status = 'pending'
     ORDER BY id ASC`,
  )
    .bind(...batches.map((b) => b.id))
    .all<Record<string, unknown>>();

  const byBatch = new Map<number, ReturnType<typeof mapAiDraftRow>[]>();
  for (const r of draftRows.results) {
    const mapped = mapAiDraftRow(r);
    const list = byBatch.get(mapped.batch_id) ?? [];
    list.push(mapped);
    byBatch.set(mapped.batch_id, list);
  }

  return c.json({
    batches: batches
      .map((b) => ({ ...b, drafts: byBatch.get(b.id) ?? [] }))
      .filter((b) => b.drafts.length > 0),
  });
});

app.patch('/api/ai/drafts/:draftId', async (c) => {
  const uid = c.get('userId');
  const draftId = Number(c.req.param('draftId'));
  const existing = await c.env.DB.prepare('SELECT * FROM ai_dish_drafts WHERE id = ?')
    .bind(draftId)
    .first<Record<string, unknown>>();
  if (!existing) return c.json({ error: 'ai_draft_not_found' }, 404);

  const kitchenId = Number(existing.kitchen_id);
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);
  if (existing.status !== 'pending') return c.json({ error: 'ai_batch_already_confirmed' }, 409);

  const body = await c.req.json<{
    name?: string;
    categoryName?: string;
    description?: string;
    recipe?: string;
    tags?: string[];
    isSignature?: boolean;
    suggestedIngredients?: AiSuggestedIngredient[];
    status?: 'pending' | 'discarded';
  }>();

  const candidate = validateAiDishDraftList([
    {
      name: body.name ?? existing.name,
      categoryName: body.categoryName ?? existing.category_name,
      description: body.description ?? existing.description,
      recipe: body.recipe ?? existing.recipe,
      tags: body.tags ?? parseJsonArray(existing.tags),
      imagePaths: parseJsonArray(existing.image_paths),
      suggestedIngredients: body.suggestedIngredients ?? parseJsonIngredients(existing.suggested_ingredients),
      isSignature: body.isSignature ?? (Number(existing.is_signature ?? 0) !== 0),
      confidence: Number(existing.confidence ?? 0.85),
    },
  ])[0];

  if (!candidate) return c.json({ error: 'name_required' }, 400);
  const nextStatus = body.status === 'discarded' ? 'discarded' : 'pending';
  const now = nowIso();

  await c.env.DB.prepare(
    `UPDATE ai_dish_drafts
     SET name = ?, category_name = ?, description = ?, recipe = ?, tags = ?,
         suggested_ingredients = ?, is_signature = ?, status = ?, updated_at = ?
     WHERE id = ?`,
  )
    .bind(
      candidate.name,
      candidate.categoryName,
      candidate.description,
      candidate.recipe,
      JSON.stringify(candidate.tags),
      JSON.stringify(candidate.suggestedIngredients),
      candidate.isSignature ? 1 : 0,
      nextStatus,
      now,
      draftId,
    )
    .run();

  const updated = await c.env.DB.prepare('SELECT * FROM ai_dish_drafts WHERE id = ?')
    .bind(draftId)
    .first<Record<string, unknown>>();
  return c.json({ draft: mapAiDraftRow(updated!) });
});

app.delete('/api/kitchens/:id/ai/batches/:batchId', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  const batchId = Number(c.req.param('batchId'));
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const batch = await c.env.DB.prepare(
    'SELECT id, status FROM ai_menu_batches WHERE id = ? AND kitchen_id = ?',
  )
    .bind(batchId, kitchenId)
    .first<{ id: number; status: string }>();
  if (!batch) return c.json({ error: 'ai_batch_not_found' }, 404);
  if (batch.status === 'confirmed') return c.json({ error: 'ai_batch_already_confirmed' }, 409);

  const now = nowIso();
  await c.env.DB.batch([
    c.env.DB.prepare("UPDATE ai_menu_batches SET status = 'discarded' WHERE id = ?").bind(batchId),
    c.env.DB.prepare(
      "UPDATE ai_dish_drafts SET status = 'discarded', updated_at = ? WHERE batch_id = ? AND status = 'pending'",
    ).bind(now, batchId),
  ]);
  return c.json({ ok: true });
});

app.post('/api/kitchens/:id/ai/batches/:batchId/confirm', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  const batchId = Number(c.req.param('batchId'));
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const batch = await c.env.DB.prepare(
    'SELECT * FROM ai_menu_batches WHERE id = ? AND kitchen_id = ?',
  )
    .bind(batchId, kitchenId)
    .first<Record<string, unknown>>();
  if (!batch) return c.json({ error: 'ai_batch_not_found' }, 404);
  if (batch.status !== 'draft') return c.json({ error: 'ai_batch_already_confirmed' }, 409);

  const body = await c.req.json<{
    drafts?: Array<{
      draftId?: number;
      name?: string;
      categoryName?: string;
      description?: string;
      recipe?: string;
      tags?: string[];
      imagePaths?: string[];
      suggestedIngredients?: AiSuggestedIngredient[];
      isSignature?: boolean;
      linkIngredients?: boolean;
    }>;
  }>();

  const incoming = Array.isArray(body.drafts) ? body.drafts : [];
  if (incoming.length === 0) return c.json({ error: 'ai_drafts_required' }, 400);
  if (incoming.length > 20) return c.json({ error: 'ai_too_many_drafts' }, 400);

  // Load existing drafts in this batch so imagePaths can only be preserved from the batch or user-owned R2 paths
  const existingDraftRows = await c.env.DB.prepare(
    'SELECT id, image_paths FROM ai_dish_drafts WHERE batch_id = ? AND kitchen_id = ?',
  )
    .bind(batchId, kitchenId)
    .all<{ id: number; image_paths: string }>();
  const allowedBatchImages = new Set<string>();
  const batchDraftIds = new Set<number>();
  for (const r of existingDraftRows.results) {
    batchDraftIds.add(Number(r.id));
    for (const p of parseJsonArray(r.image_paths)) allowedBatchImages.add(p);
  }

  // Load existing categories & ingredients for matching
  const existingCatRows = await c.env.DB.prepare(
    'SELECT id, name, sort_order FROM categories WHERE kitchen_id = ? ORDER BY sort_order ASC, id ASC',
  )
    .bind(kitchenId)
    .all<{ id: number; name: string; sort_order: number }>();
  const catNameToId = new Map<string, number>();
  let nextCatSort = existingCatRows.results.length;
  for (const cat of existingCatRows.results) {
    catNameToId.set(cat.name.trim().toLowerCase(), Number(cat.id));
  }

  const existingIngRows = await c.env.DB.prepare(
    'SELECT id, name FROM ingredients WHERE kitchen_id = ?',
  )
    .bind(kitchenId)
    .all<{ id: number; name: string }>();
  const ingNameToId = new Map<string, number>();
  for (const ing of existingIngRows.results) {
    ingNameToId.set(ing.name.trim().toLowerCase(), Number(ing.id));
  }

  const dishCountRow = await c.env.DB.prepare(
    'SELECT COUNT(*) AS cnt FROM dishes WHERE kitchen_id = ?',
  )
    .bind(kitchenId)
    .first<{ cnt: number }>();
  let nextDishSort = Number(dishCountRow?.cnt ?? 0);

  const now = nowIso();
  const createdDishes: Array<ReturnType<typeof mapDishRow>> = [];
  const createdCategories: Array<ReturnType<typeof mapCategoryRow>> = [];
  let linkedRecipeCount = 0;
  const confirmedDraftIds = new Set<number>();

  for (const rawItem of incoming) {
    const validated = validateAiDishDraftList([rawItem])[0];
    if (!validated) continue;

    // Restrict imagePaths strictly to images from this batch or owned by the caller
    const safeImages = validated.imagePaths.filter(
      (p) => allowedBatchImages.has(p) || p.startsWith(`${uid}/`),
    );

    // Resolve or create category
    let categoryId: number | null = null;
    const catKey = validated.categoryName.trim().toLowerCase();
    if (catKey) {
      const existingCatId = catNameToId.get(catKey);
      if (existingCatId != null) {
        categoryId = existingCatId;
      } else {
        const catRes = await c.env.DB.prepare(
          `INSERT INTO categories (kitchen_id, owner_id, name, is_public, sort_order)
           VALUES (?, ?, ?, 1, ?)`,
        )
          .bind(kitchenId, uid, validated.categoryName.trim(), nextCatSort++)
          .run();
        categoryId = Number(catRes.meta.last_row_id);
        catNameToId.set(catKey, categoryId);
        createdCategories.push({
          id: categoryId,
          kitchen_id: kitchenId,
          name: validated.categoryName.trim(),
          is_public: true,
          sort_order: nextCatSort - 1,
        });
      }
    }

    // Safety rule: if suggestedIngredients exist and user did NOT explicitly request linking to pantry inventory,
    // append them cleanly into recipe text (only if not already mentioned) and NEVER insert into dish_ingredients.
    let finalRecipe = validated.recipe;
    const wantsLink = rawItem.linkIngredients === true;
    if (validated.suggestedIngredients.length > 0 && !wantsLink && !finalRecipe.includes('参考用料')) {
      const ingSummary = validated.suggestedIngredients
        .map((i) => `${i.name} ${i.amount}${i.unit}`)
        .join('、');
      finalRecipe = finalRecipe ? `参考用料：${ingSummary}\n\n${finalRecipe}` : `参考用料：${ingSummary}`;
    }

    const dishRes = await c.env.DB.prepare(
      `INSERT INTO dishes
         (kitchen_id, category_id, owner_id, name, description, recipe, image_path, image_paths, tags,
          is_public, is_recipe_public, is_available, is_signature, sort_order, created_at, updated_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1, 1, 1, ?, ?, ?, ?)`,
    )
      .bind(
        kitchenId,
        categoryId,
        uid,
        validated.name,
        validated.description,
        finalRecipe,
        safeImages[0] ?? null,
        JSON.stringify(safeImages),
        JSON.stringify(validated.tags),
        validated.isSignature ? 1 : 0,
        nextDishSort++,
        now,
        now,
      )
      .run();
    const dishId = Number(dishRes.meta.last_row_id);

    // Optional explicit pantry linking: only links to existing kitchen ingredients matched by name
    if (wantsLink && validated.suggestedIngredients.length > 0) {
      const linkStmts: D1PreparedStatement[] = [];
      const linkedIngIds = new Set<number>();
      for (const ing of validated.suggestedIngredients) {
        const ingId = ingNameToId.get(ing.name.trim().toLowerCase());
        if (ingId == null || linkedIngIds.has(ingId)) continue;
        linkedIngIds.add(ingId);
        linkStmts.push(
          c.env.DB.prepare(
            `INSERT INTO dish_ingredients (kitchen_id, dish_id, ingredient_id, amount)
             VALUES (?, ?, ?, ?)
             ON CONFLICT(dish_id, ingredient_id) DO UPDATE SET amount = excluded.amount`,
          ).bind(kitchenId, dishId, ingId, ing.amount),
        );
      }
      if (linkStmts.length > 0) {
        await c.env.DB.batch(linkStmts);
        linkedRecipeCount += linkStmts.length;
      }
    }

    if (rawItem.draftId != null && batchDraftIds.has(Number(rawItem.draftId))) {
      const did = Number(rawItem.draftId);
      confirmedDraftIds.add(did);
      await c.env.DB.prepare(
        `UPDATE ai_dish_drafts
         SET name = ?, category_name = ?, description = ?, recipe = ?, tags = ?,
             is_signature = ?, status = 'confirmed', created_dish_id = ?, updated_at = ?
         WHERE id = ?`,
      )
        .bind(
          validated.name,
          validated.categoryName,
          validated.description,
          finalRecipe,
          JSON.stringify(validated.tags),
          validated.isSignature ? 1 : 0,
          dishId,
          now,
          did,
        )
        .run();
    }

    const dishRow = await c.env.DB.prepare('SELECT * FROM dishes WHERE id = ?')
      .bind(dishId)
      .first<Record<string, unknown>>();
    if (dishRow) createdDishes.push(mapDishRow(dishRow, { includePrivateRecipe: true }));
  }

  if (createdDishes.length === 0) return c.json({ error: 'ai_drafts_required' }, 400);

  // Mark batch confirmed and any unselected drafts in this batch as discarded
  const cleanupStmts: D1PreparedStatement[] = [
    c.env.DB.prepare(
      "UPDATE ai_menu_batches SET status = 'confirmed', confirmed_at = ? WHERE id = ?",
    ).bind(now, batchId),
  ];
  for (const id of batchDraftIds) {
    if (!confirmedDraftIds.has(id)) {
      cleanupStmts.push(
        c.env.DB.prepare(
          "UPDATE ai_dish_drafts SET status = 'discarded', updated_at = ? WHERE id = ? AND status = 'pending'",
        ).bind(now, id),
      );
    }
  }
  await c.env.DB.batch(cleanupStmts);

  return c.json(
    {
      created_dishes: createdDishes,
      created_categories: createdCategories,
      linked_recipe_count: linkedRecipeCount,
    },
    201,
  );
});

// ---------- Phase 4: Prep Recommendations & Multi-Order Procurement List ----------

function mapShoppingItemRow(row: Record<string, unknown>) {
  return {
    id: Number(row.id),
    kitchen_id: Number(row.kitchen_id),
    ingredient_id: row.ingredient_id != null ? Number(row.ingredient_id) : null,
    name: String(row.name ?? ''),
    amount: row.amount != null ? round1(Number(row.amount)) : null,
    unit: String(row.unit ?? ''),
    source_type: String(row.source_type ?? 'manual'),
    source_order_ids: parseJsonArray(row.source_order_ids)
      .map((x) => Number(x))
      .filter((x) => Number.isFinite(x)),
    note: String(row.note ?? ''),
    checked: Number(row.checked ?? 0) !== 0,
    created_at: String(row.created_at ?? nowIso()),
    updated_at: String(row.updated_at ?? nowIso()),
  };
}

async function computeMultiOrderProcurementNeeds(
  db: D1Database,
  kitchenId: number,
  inventoryMode: InventoryMode,
  filterOrderIds?: number[],
) {
  const today = todayBeijingDate();
  let ordersRows: D1Result<{ id: number; status: string; order_date: string; diner_name: string }>;
  if (filterOrderIds && filterOrderIds.length > 0) {
    const ph = filterOrderIds.map(() => '?').join(',');
    ordersRows = await db
      .prepare(
        `SELECT id, status, order_date, diner_name FROM orders
         WHERE kitchen_id = ? AND id IN (${ph}) AND status IN ('pending', 'accepted')`,
      )
      .bind(kitchenId, ...filterOrderIds)
      .all();
  } else {
    ordersRows = await db
      .prepare(
        `SELECT id, status, order_date, diner_name FROM orders
         WHERE kitchen_id = ? AND status IN ('pending', 'accepted')
         ORDER BY order_date ASC, id ASC`,
      )
      .bind(kitchenId)
      .all();
  }

  const orders = ordersRows.results;
  if (orders.length === 0) {
    return { activeOrders: orders, merged: [] };
  }

  const orderIds = orders.map((o) => Number(o.id));
  const ph = orderIds.map(() => '?').join(',');
  const orderItems = await db
    .prepare(`SELECT order_id, dish_id, dish_name, quantity FROM order_items WHERE order_id IN (${ph})`)
    .bind(...orderIds)
    .all<{ order_id: number; dish_id: number | null; dish_name: string; quantity: number }>();

  const recipes = await db
    .prepare('SELECT dish_id, ingredient_id, amount FROM dish_ingredients WHERE kitchen_id = ?')
    .bind(kitchenId)
    .all<{ dish_id: number; ingredient_id: number; amount: number }>();
  const ings = await db
    .prepare('SELECT id, name, unit, stock, stock_status, expires_at FROM ingredients WHERE kitchen_id = ?')
    .bind(kitchenId)
    .all<{
      id: number;
      name: string;
      unit: string;
      stock: number;
      stock_status: string;
      expires_at: string | null;
    }>();
  const reservations = await db
    .prepare(
      `SELECT order_id, ingredient_id, amount FROM stock_reservations
       WHERE kitchen_id = ? AND status = 'reserved'`,
    )
    .bind(kitchenId)
    .all<{ order_id: number; ingredient_id: number; amount: number }>();

  const ingById = new Map(ings.results.map((i) => [Number(i.id), i]));
  const recipesByDish = new Map<number, { ingredient_id: number; amount: number }[]>();
  for (const r of recipes.results) {
    const list = recipesByDish.get(Number(r.dish_id)) ?? [];
    list.push(r);
    recipesByDish.set(Number(r.dish_id), list);
  }

  // Track already-reserved amount per (orderId, ingId) and total active reservations per ingId
  const reservedByOrderIng = new Map<string, number>();
  const totalReservedByIng = new Map<number, number>();
  for (const r of reservations.results) {
    const amt = round1(Number(r.amount));
    reservedByOrderIng.set(`${r.order_id}:${r.ingredient_id}`, amt);
    totalReservedByIng.set(r.ingredient_id, round1((totalReservedByIng.get(r.ingredient_id) ?? 0) + amt));
  }

  // Track remaining unreserved stock across pending orders so two pending orders don't double-count the same pantry stock
  const freeStockPool = new Map<number, number>();
  for (const ing of ings.results) {
    const isExpired = ing.expires_at != null && ing.expires_at.slice(0, 10) < today;
    const free = isExpired ? 0 : Math.max(0, round1(Number(ing.stock) - (totalReservedByIng.get(ing.id) ?? 0)));
    freeStockPool.set(Number(ing.id), free);
  }

  const orderById = new Map(orders.map((o) => [Number(o.id), o]));
  const rawNeeds: RawProcurementNeed[] = [];

  for (const oid of orderIds) {
    const ord = orderById.get(oid)!;
    const items = orderItems.results.filter((it) => Number(it.order_id) === oid);
    const needByIng = new Map<number, { amount: number; dishes: Set<string> }>();
    for (const it of items) {
      if (it.dish_id == null) continue;
      for (const r of recipesByDish.get(Number(it.dish_id)) ?? []) {
        if (Number(r.amount) <= 0) continue;
        const entry = needByIng.get(Number(r.ingredient_id)) ?? { amount: 0, dishes: new Set<string>() };
        entry.amount = round1(entry.amount + Number(r.amount) * Number(it.quantity));
        entry.dishes.add(it.dish_name);
        needByIng.set(Number(r.ingredient_id), entry);
      }
    }

    for (const [ingId, entry] of needByIng.entries()) {
      const ing = ingById.get(ingId);
      if (!ing) continue;
      if (inventoryMode === 'smart') {
        const st = normalizeStockStatus(ing.stock_status);
        const isExpired = ing.expires_at != null && ing.expires_at.slice(0, 10) < today;
        if (st === 'out' || st === 'low' || isExpired) {
          rawNeeds.push({
            ingredientId: ing.id,
            name: ing.name,
            amount: null,
            unit: ing.unit || '适量',
            orderId: oid,
            dishNames: Array.from(entry.dishes),
          });
        }
      } else if (inventoryMode === 'exact') {
        if (ord.status === 'accepted') {
          // Accepted instant orders already deducted stock; accepted future reservations use stock_reservations
          if (ord.order_date <= today) continue;
          const alreadyCovered = reservedByOrderIng.get(`${oid}:${ingId}`) ?? 0;
          const shortfall = round1(Math.max(0, entry.amount - alreadyCovered));
          if (shortfall > 0) {
            rawNeeds.push({
              ingredientId: ing.id,
              name: ing.name,
              amount: shortfall,
              unit: ing.unit,
              orderId: oid,
              dishNames: Array.from(entry.dishes),
            });
          }
        } else {
          // Pending order: consume from freeStockPool, remainder goes to procurement
          const avail = freeStockPool.get(ingId) ?? 0;
          const used = round1(Math.min(avail, entry.amount));
          freeStockPool.set(ingId, round1(Math.max(0, avail - used)));
          const shortfall = round1(Math.max(0, entry.amount - used));
          if (shortfall > 0) {
            rawNeeds.push({
              ingredientId: ing.id,
              name: ing.name,
              amount: shortfall,
              unit: ing.unit,
              orderId: oid,
              dishNames: Array.from(entry.dishes),
            });
          }
        }
      }
    }
  }

  return {
    activeOrders: orders,
    merged: mergeProcurementNeeds(rawNeeds),
  };
}

app.get('/api/kitchens/:id/prep/recommendations', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const kitchen = await c.env.DB.prepare('SELECT link_ingredients, inventory_mode FROM kitchens WHERE id = ?')
    .bind(kitchenId)
    .first<{ link_ingredients: number; inventory_mode?: string }>();
  if (!kitchen) return c.json({ error: 'kitchen_not_found' }, 404);

  const inventoryMode = normalizeInventoryMode(
    kitchen.inventory_mode,
    Number(kitchen.link_ingredients ?? 1) !== 0,
  );
  const dishes = await c.env.DB.prepare(
    'SELECT id, name, category_id, image_path, is_available, is_signature, prep_status FROM dishes WHERE kitchen_id = ? ORDER BY sort_order ASC, id ASC',
  )
    .bind(kitchenId)
    .all<{
      id: number;
      name: string;
      category_id: number | null;
      image_path: string | null;
      is_available: number;
      is_signature: number;
      prep_status: string;
    }>();
  const ingredients = await c.env.DB.prepare(
    'SELECT id, name, unit, stock, alert_threshold, stock_status, expires_at FROM ingredients WHERE kitchen_id = ?',
  )
    .bind(kitchenId)
    .all<{
      id: number;
      name: string;
      unit: string;
      stock: number;
      alert_threshold: number;
      stock_status: string;
      expires_at: string | null;
    }>();
  const recipes = await c.env.DB.prepare(
    'SELECT dish_id, ingredient_id, amount FROM dish_ingredients WHERE kitchen_id = ?',
  )
    .bind(kitchenId)
    .all<{ dish_id: number; ingredient_id: number; amount: number }>();

  const reservedByIngredient =
    inventoryMode === 'exact' ? await getReservedStockMap(c.env.DB, kitchenId) : new Map<number, number>();
  const today = todayBeijingDate();
  const soonLimit = addDaysIso(today, 2);

  const buckets = computePrepRecommendations({
    inventoryMode,
    dishes: dishes.results,
    ingredients: ingredients.results,
    recipes: recipes.results,
    reservedByIngredient,
    today,
    soonLimit,
  });

  return c.json({
    inventory_mode: inventoryMode,
    ...buckets,
  });
});

app.get('/api/kitchens/:id/shopping-list', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const kitchen = await c.env.DB.prepare('SELECT link_ingredients, inventory_mode FROM kitchens WHERE id = ?')
    .bind(kitchenId)
    .first<{ link_ingredients: number; inventory_mode?: string }>();
  if (!kitchen) return c.json({ error: 'kitchen_not_found' }, 404);
  const inventoryMode = normalizeInventoryMode(
    kitchen.inventory_mode,
    Number(kitchen.link_ingredients ?? 1) !== 0,
  );

  const savedRows = await c.env.DB.prepare(
    'SELECT * FROM shopping_list_items WHERE kitchen_id = ? ORDER BY checked ASC, id DESC LIMIT 200',
  )
    .bind(kitchenId)
    .all<Record<string, unknown>>();

  const computed = await computeMultiOrderProcurementNeeds(c.env.DB, kitchenId, inventoryMode);

  return c.json({
    inventory_mode: inventoryMode,
    active_order_count: computed.activeOrders.length,
    merged_order_needs: computed.merged,
    items: savedRows.results.map(mapShoppingItemRow),
  });
});

app.post('/api/kitchens/:id/shopping-list/generate', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{ orderIds?: number[] }>().catch(() => ({ orderIds: undefined }));
  const filterIds = Array.isArray(body.orderIds)
    ? body.orderIds.map((x) => Number(x)).filter((x) => Number.isFinite(x) && x > 0)
    : undefined;

  const kitchen = await c.env.DB.prepare('SELECT link_ingredients, inventory_mode FROM kitchens WHERE id = ?')
    .bind(kitchenId)
    .first<{ link_ingredients: number; inventory_mode?: string }>();
  if (!kitchen) return c.json({ error: 'kitchen_not_found' }, 404);
  const inventoryMode = normalizeInventoryMode(
    kitchen.inventory_mode,
    Number(kitchen.link_ingredients ?? 1) !== 0,
  );

  const computed = await computeMultiOrderProcurementNeeds(c.env.DB, kitchenId, inventoryMode, filterIds);
  const now = nowIso();

  // Replace previous unchecked auto-generated order items cleanly so regeneration is idempotent
  const stmts: D1PreparedStatement[] = [
    c.env.DB.prepare(
      `DELETE FROM shopping_list_items WHERE kitchen_id = ? AND source_type = 'order' AND checked = 0`,
    ).bind(kitchenId),
  ];

  for (const item of computed.merged) {
    const noteParts: string[] = [];
    if (item.dish_names.length > 0) noteParts.push(`用于：${item.dish_names.join('、')}`);
    if (item.unit_unmerged) noteParts.push('单位不同未强合并');
    stmts.push(
      c.env.DB.prepare(
        `INSERT INTO shopping_list_items
           (kitchen_id, ingredient_id, name, amount, unit, source_type, source_order_ids, note, checked, created_by, created_at, updated_at)
         VALUES (?, ?, ?, ?, ?, 'order', ?, ?, 0, ?, ?, ?)`,
      ).bind(
        kitchenId,
        item.ingredient_id,
        item.name,
        item.amount,
        item.unit,
        JSON.stringify(item.order_ids),
        noteParts.join(' · '),
        uid,
        now,
        now,
      ),
    );
  }
  await c.env.DB.batch(stmts);

  const savedRows = await c.env.DB.prepare(
    'SELECT * FROM shopping_list_items WHERE kitchen_id = ? ORDER BY checked ASC, id DESC LIMIT 200',
  )
    .bind(kitchenId)
    .all<Record<string, unknown>>();

  return c.json(
    {
      generated_count: computed.merged.length,
      merged_order_needs: computed.merged,
      items: savedRows.results.map(mapShoppingItemRow),
    },
    201,
  );
});

app.post('/api/kitchens/:id/shopping-list/items', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{
    name?: string;
    amount?: number | null;
    unit?: string;
    note?: string;
    ingredientId?: number | null;
  }>();
  const name = (body.name ?? '').trim().slice(0, 40);
  if (!name) return c.json({ error: 'name_required' }, 400);
  const amount =
    body.amount != null && Number.isFinite(Number(body.amount)) && Number(body.amount) > 0
      ? round1(Number(body.amount))
      : null;
  const unit = (body.unit ?? '').trim().slice(0, 12);
  const note = (body.note ?? '').trim().slice(0, 120);
  const now = nowIso();

  const res = await c.env.DB.prepare(
    `INSERT INTO shopping_list_items
       (kitchen_id, ingredient_id, name, amount, unit, source_type, source_order_ids, note, checked, created_by, created_at, updated_at)
     VALUES (?, ?, ?, ?, ?, 'manual', '[]', ?, 0, ?, ?, ?)`,
  )
    .bind(kitchenId, body.ingredientId ?? null, name, amount, unit, note, uid, now, now)
    .run();
  const row = await c.env.DB.prepare('SELECT * FROM shopping_list_items WHERE id = ?')
    .bind(res.meta.last_row_id)
    .first<Record<string, unknown>>();
  return c.json({ item: mapShoppingItemRow(row!) }, 201);
});

app.patch('/api/shopping-list/items/:itemId', async (c) => {
  const uid = c.get('userId');
  const itemId = Number(c.req.param('itemId'));
  const existing = await c.env.DB.prepare('SELECT * FROM shopping_list_items WHERE id = ?')
    .bind(itemId)
    .first<Record<string, unknown>>();
  if (!existing) return c.json({ error: 'shopping_item_not_found' }, 404);

  const kitchenId = Number(existing.kitchen_id);
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{
    checked?: boolean;
    amount?: number | null;
    unit?: string;
    note?: string;
    restock?: boolean;
  }>();

  const wasChecked = Number(existing.checked ?? 0) !== 0;
  const nextChecked = body.checked !== undefined ? body.checked : wasChecked;
  const nextAmount =
    body.amount !== undefined
      ? body.amount != null && Number(body.amount) > 0
        ? round1(Number(body.amount))
        : null
      : existing.amount != null
        ? Number(existing.amount)
        : null;
  const nextUnit = body.unit !== undefined ? body.unit.trim().slice(0, 12) : String(existing.unit ?? '');
  const nextNote = body.note !== undefined ? body.note.trim().slice(0, 120) : String(existing.note ?? '');
  const now = nowIso();

  await c.env.DB.prepare(
    `UPDATE shopping_list_items SET checked = ?, amount = ?, unit = ?, note = ?, updated_at = ? WHERE id = ?`,
  )
    .bind(nextChecked ? 1 : 0, nextAmount, nextUnit, nextNote, now, itemId)
    .run();

  // Optional 1-tap restock when checking off an item linked to an existing kitchen ingredient
  let restocked = false;
  if (!wasChecked && nextChecked && body.restock === true && existing.ingredient_id != null) {
    const ingId = Number(existing.ingredient_id);
    const ing = await c.env.DB.prepare('SELECT id, stock, alert_threshold FROM ingredients WHERE id = ? AND kitchen_id = ?')
      .bind(ingId, kitchenId)
      .first<{ id: number; stock: number; alert_threshold: number }>();
    if (ing) {
      if (nextAmount != null && nextAmount > 0) {
        const newStock = round1(Number(ing.stock) + nextAmount);
        await c.env.DB.batch([
          c.env.DB.prepare('UPDATE ingredients SET stock = ?, stock_status = ? WHERE id = ?').bind(
            newStock,
            deriveStockStatusFromNumbers(newStock, Number(ing.alert_threshold ?? 0)),
            ingId,
          ),
          c.env.DB.prepare(
            `INSERT INTO stock_logs (kitchen_id, actor_id, ingredient_id, mode, change, balance, reason, created_at)
             VALUES (?, ?, ?, 'delta', ?, ?, '采购清单入库', ?)`,
          ).bind(kitchenId, uid, ingId, nextAmount, newStock, now),
        ]);
      } else {
        await c.env.DB.prepare("UPDATE ingredients SET stock_status = 'in_stock' WHERE id = ?")
          .bind(ingId)
          .run();
      }
      restocked = true;
    }
  }

  const updated = await c.env.DB.prepare('SELECT * FROM shopping_list_items WHERE id = ?')
    .bind(itemId)
    .first<Record<string, unknown>>();
  return c.json({ item: mapShoppingItemRow(updated!), restocked });
});

app.delete('/api/shopping-list/items/:itemId', async (c) => {
  const uid = c.get('userId');
  const itemId = Number(c.req.param('itemId'));
  const existing = await c.env.DB.prepare('SELECT kitchen_id FROM shopping_list_items WHERE id = ?')
    .bind(itemId)
    .first<{ kitchen_id: number }>();
  if (!existing) return c.json({ error: 'shopping_item_not_found' }, 404);
  const m = await getMembership(c.env.DB, Number(existing.kitchen_id), uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  await c.env.DB.prepare('DELETE FROM shopping_list_items WHERE id = ?').bind(itemId).run();
  return c.json({ ok: true });
});

app.post('/api/kitchens/:id/shopping-list/clear-checked', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const res = await c.env.DB.prepare(
    'DELETE FROM shopping_list_items WHERE kitchen_id = ? AND checked = 1',
  )
    .bind(kitchenId)
    .run();
  return c.json({ ok: true, deleted: Number(res.meta.changes ?? 0) });
});

// ---------- Phase 5: Independent Friends, Blocks/Reports, Wishes, Treat Invitations & Dish Reactions ----------

const VALID_REACTION_KINDS = new Set(['like', 'favorite', 'yummy', 'want']);

function mapWishRow(row: Record<string, unknown>) {
  return {
    id: Number(row.id),
    kitchen_id: Number(row.kitchen_id),
    kitchen_name: row.kitchen_name ? String(row.kitchen_name) : '',
    requester_id: String(row.requester_id ?? ''),
    requester_name: String(row.requester_name ?? '朋友'),
    dish_id: row.dish_id != null ? Number(row.dish_id) : null,
    dish_name: String(row.dish_name ?? ''),
    note: String(row.note ?? ''),
    preferred_date: row.preferred_date ? String(row.preferred_date) : null,
    status: String(row.status ?? 'pending'),
    chef_reply: String(row.chef_reply ?? ''),
    created_dish_id: row.created_dish_id != null ? Number(row.created_dish_id) : null,
    created_order_id: row.created_order_id != null ? Number(row.created_order_id) : null,
    created_at: String(row.created_at ?? nowIso()),
    updated_at: String(row.updated_at ?? nowIso()),
  };
}

function mapTreatInvitationRow(row: Record<string, unknown>) {
  return {
    id: Number(row.id),
    kitchen_id: Number(row.kitchen_id),
    kitchen_name: row.kitchen_name ? String(row.kitchen_name) : '',
    host_id: String(row.host_id ?? ''),
    host_name: String(row.host_name ?? '主厨'),
    invitee_id: row.invitee_id ? String(row.invitee_id) : null,
    invitee_name: String(row.invitee_name ?? ''),
    code: String(row.code ?? ''),
    title: String(row.title ?? ''),
    message: String(row.message ?? ''),
    meal_date: String(row.meal_date ?? ''),
    meal_time: String(row.meal_time ?? '18:30'),
    recommended_dish_ids: parseJsonArray(row.recommended_dish_ids)
      .map((x) => Number(x))
      .filter((x) => Number.isFinite(x)),
    recommended_dish_names: parseJsonArray(row.recommended_dish_names),
    status: String(row.status ?? 'sent'),
    rsvp_note: String(row.rsvp_note ?? ''),
    created_at: String(row.created_at ?? nowIso()),
    responded_at: row.responded_at ? String(row.responded_at) : null,
  };
}

// 1. Personal Friend Code & Friendships
app.get('/api/friends/my-code', async (c) => {
  const uid = c.get('userId');
  const code = await ensureUserFriendCode(c.env.DB, uid);
  return c.json({ friend_code: code });
});

app.get('/api/friends', async (c) => {
  const uid = c.get('userId');
  const myCode = await ensureUserFriendCode(c.env.DB, uid);

  const rows = await c.env.DB.prepare(
    `SELECT f.*,
            u_req.display_name AS req_name, u_req.friend_code AS req_code,
            u_add.display_name AS add_name, u_add.friend_code AS add_code
     FROM friendships f
     JOIN users u_req ON u_req.id = f.requester_id
     JOIN users u_add ON u_add.id = f.addressee_id
     WHERE (f.user_low = ? OR f.user_high = ?) AND f.status IN ('pending', 'accepted')
     ORDER BY f.updated_at DESC`,
  )
    .bind(uid, uid)
    .all<Record<string, unknown>>();

  const friends: Record<string, unknown>[] = [];
  const incoming: Record<string, unknown>[] = [];
  const outgoing: Record<string, unknown>[] = [];

  for (const r of rows.results) {
    const isRequester = String(r.requester_id) === uid;
    const peerId = isRequester ? String(r.addressee_id) : String(r.requester_id);
    const peerName = isRequester ? String(r.add_name ?? '朋友') : String(r.req_name ?? '朋友');
    const peerCode = isRequester ? String(r.add_code ?? '') : String(r.req_code ?? '');
    const mapped = {
      id: Number(r.id),
      friend_user_id: peerId,
      display_name: peerName || '朋友',
      friend_code: peerCode,
      status: String(r.status),
      note: String(r.note ?? ''),
      is_incoming: !isRequester,
      created_at: String(r.created_at ?? nowIso()),
    };
    if (r.status === 'accepted') {
      friends.push(mapped);
    } else if (!isRequester) {
      incoming.push(mapped);
    } else {
      outgoing.push(mapped);
    }
  }

  const blockedRows = await c.env.DB.prepare(
    `SELECT b.blocked_id, b.created_at, u.display_name
     FROM user_blocks b
     JOIN users u ON u.id = b.blocked_id
     WHERE b.blocker_id = ?
     ORDER BY b.created_at DESC`,
  )
    .bind(uid)
    .all<{ blocked_id: string; created_at: string; display_name: string }>();

  return c.json({
    my_friend_code: myCode,
    friends,
    incoming_requests: incoming,
    outgoing_requests: outgoing,
    blocked_users: blockedRows.results.map((b) => ({
      user_id: b.blocked_id,
      display_name: b.display_name || '已屏蔽用户',
      created_at: b.created_at,
    })),
  });
});

app.post('/api/friends/request', async (c) => {
  const uid = c.get('userId');
  const myName = c.get('userName') || '朋友';
  const allowed = await checkRateLimit(c.env.DB, `friend_req:${uid}`, 20, 300);
  if (!allowed) return c.json({ error: 'rate_limited' }, 429);

  const body = await c.req.json<{ friendCode?: string; note?: string }>();
  const code = (body.friendCode ?? '').trim().toUpperCase();
  if (!code) return c.json({ error: 'friend_code_not_found' }, 400);

  const target = await c.env.DB.prepare('SELECT id, display_name FROM users WHERE UPPER(friend_code) = ?')
    .bind(code)
    .first<{ id: string; display_name: string }>();
  if (!target) return c.json({ error: 'friend_code_not_found' }, 404);
  if (target.id === uid) return c.json({ error: 'cannot_friend_self' }, 400);
  if (await isBlockedBetween(c.env.DB, uid, target.id)) {
    return c.json({ error: 'user_blocked' }, 403);
  }

  const [low, high] = friendPair(uid, target.id);
  const existing = await c.env.DB.prepare(
    'SELECT id, status, requester_id FROM friendships WHERE user_low = ? AND user_high = ?',
  )
    .bind(low, high)
    .first<{ id: number; status: string; requester_id: string }>();

  const now = nowIso();
  const note = (body.note ?? '').trim().slice(0, 80);

  if (existing) {
    if (existing.status === 'accepted') return c.json({ error: 'already_friends' }, 409);
    if (existing.status === 'pending' && existing.requester_id === uid) {
      return c.json({ error: 'friend_request_already_sent' }, 409);
    }
    if (existing.status === 'pending' && existing.requester_id === target.id) {
      // Mutual request -> auto-accept!
      await c.env.DB.batch([
        c.env.DB.prepare("UPDATE friendships SET status = 'accepted', updated_at = ? WHERE id = ?").bind(
          now,
          existing.id,
        ),
        c.env.DB.prepare(
          `INSERT INTO notifications (user_id, title, body, created_at)
           VALUES (?, '你们已经成为好友啦', ?, ?)`,
        ).bind(target.id, `${myName} 接受了你的好友申请，现在可以互相串门点菜了`, now),
      ]);
      return c.json({ ok: true, status: 'accepted', id: existing.id }, 200);
    }
    // Previously declined -> re-open pending request
    await c.env.DB.prepare(
      `UPDATE friendships SET requester_id = ?, addressee_id = ?, status = 'pending', note = ?, updated_at = ? WHERE id = ?`,
    )
      .bind(uid, target.id, note, now, existing.id)
      .run();
    return c.json({ ok: true, status: 'pending', id: existing.id }, 201);
  }

  const ins = await c.env.DB.prepare(
    `INSERT INTO friendships (user_low, user_high, requester_id, addressee_id, status, note, created_at, updated_at)
     VALUES (?, ?, ?, ?, 'pending', ?, ?, ?)`,
  )
    .bind(low, high, uid, target.id, note, now, now)
    .run();

  await c.env.DB.prepare(
    `INSERT INTO notifications (user_id, title, body, created_at)
     VALUES (?, '收到新的好友申请', ?, ?)`,
  )
    .bind(target.id, `${myName} 想加你为好友，常来串门蹭饭${note ? `：${note}` : ''}`, now)
    .run();

  return c.json({ ok: true, status: 'pending', id: Number(ins.meta.last_row_id) }, 201);
});

app.post('/api/friends/:id/respond', async (c) => {
  const uid = c.get('userId');
  const myName = c.get('userName') || '朋友';
  const id = Number(c.req.param('id'));
  const row = await c.env.DB.prepare('SELECT * FROM friendships WHERE id = ?')
    .bind(id)
    .first<{ id: number; requester_id: string; addressee_id: string; status: string }>();
  if (!row) return c.json({ error: 'friend_request_not_found' }, 404);
  if (row.addressee_id !== uid) return c.json({ error: 'forbidden' }, 403);
  if (row.status !== 'pending') return c.json({ error: 'friend_request_not_pending' }, 400);

  const body = await c.req.json<{ action?: string }>();
  const action = (body.action ?? '').trim().toLowerCase();
  if (action !== 'accept' && action !== 'decline') {
    return c.json({ error: 'invalid_action' }, 400);
  }
  const nextStatus = action === 'accept' ? 'accepted' : 'declined';
  const now = nowIso();

  const stmts: D1PreparedStatement[] = [
    c.env.DB.prepare('UPDATE friendships SET status = ?, updated_at = ? WHERE id = ?').bind(nextStatus, now, id),
  ];
  if (nextStatus === 'accepted') {
    stmts.push(
      c.env.DB.prepare(
        `INSERT INTO notifications (user_id, title, body, created_at)
         VALUES (?, '好友申请已通过', ?, ?)`,
      ).bind(row.requester_id, `${myName} 通过了你的好友申请，快去逛逛TA的私房小馆吧`, now),
    );
  }
  await c.env.DB.batch(stmts);
  return c.json({ ok: true, status: nextStatus });
});

app.delete('/api/friends/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const row = await c.env.DB.prepare('SELECT user_low, user_high FROM friendships WHERE id = ?')
    .bind(id)
    .first<{ user_low: string; user_high: string }>();
  if (!row) return c.json({ error: 'friend_request_not_found' }, 404);
  if (row.user_low !== uid && row.user_high !== uid) return c.json({ error: 'forbidden' }, 403);

  await c.env.DB.prepare('DELETE FROM friendships WHERE id = ?').bind(id).run();
  return c.json({ ok: true });
});

// 2. Block & Report (Safety & Privacy)
app.post('/api/users/block', async (c) => {
  const uid = c.get('userId');
  const body = await c.req.json<{ userId?: string }>();
  const targetId = (body.userId ?? '').trim();
  if (!targetId || targetId === uid) return c.json({ error: 'invalid_target' }, 400);

  const [low, high] = friendPair(uid, targetId);
  const now = nowIso();
  await c.env.DB.batch([
    c.env.DB.prepare(
      `INSERT OR IGNORE INTO user_blocks (blocker_id, blocked_id, created_at) VALUES (?, ?, ?)`,
    ).bind(uid, targetId, now),
    c.env.DB.prepare('DELETE FROM friendships WHERE user_low = ? AND user_high = ?').bind(low, high),
    c.env.DB.prepare(
      `UPDATE treat_invitations SET status = 'cancelled'
       WHERE ((host_id = ? AND invitee_id = ?) OR (host_id = ? AND invitee_id = ?)) AND status = 'sent'`,
    ).bind(uid, targetId, targetId, uid),
  ]);
  return c.json({ ok: true });
});

app.delete('/api/users/block/:targetUserId', async (c) => {
  const uid = c.get('userId');
  const targetId = c.req.param('targetUserId');
  await c.env.DB.prepare('DELETE FROM user_blocks WHERE blocker_id = ? AND blocked_id = ?')
    .bind(uid, targetId)
    .run();
  return c.json({ ok: true });
});

app.post('/api/users/report', async (c) => {
  const uid = c.get('userId');
  const body = await c.req.json<{
    targetUserId?: string | null;
    kitchenId?: number | null;
    reason?: string;
    detail?: string;
  }>();
  const reason = (body.reason ?? '').trim().slice(0, 60);
  if (!reason) return c.json({ error: 'reason_required' }, 400);
  const detail = (body.detail ?? '').trim().slice(0, 300);

  const res = await c.env.DB.prepare(
    `INSERT INTO user_reports (reporter_id, target_user_id, kitchen_id, reason, detail, status, created_at)
     VALUES (?, ?, ?, ?, ?, 'open', ?)`,
  )
    .bind(uid, body.targetUserId ?? null, body.kitchenId ?? null, reason, detail, nowIso())
    .run();
  return c.json({ ok: true, report_id: Number(res.meta.last_row_id) }, 201);
});

// 3. Visit Friends' Kitchens ("串门") & Bounded Friend Activity Feed
app.get('/api/social/visit-kitchens', async (c) => {
  const uid = c.get('userId');

  // Accepted friend IDs (excluding blocked)
  const friendRows = await c.env.DB.prepare(
    `SELECT CASE WHEN f.user_low = ? THEN f.user_high ELSE f.user_low END AS fid
     FROM friendships f
     WHERE (f.user_low = ? OR f.user_high = ?) AND f.status = 'accepted'`,
  )
    .bind(uid, uid, uid)
    .all<{ fid: string }>();
  const friendIds = friendRows.results.map((r) => r.fid);

  const blockedRows = await c.env.DB.prepare(
    'SELECT blocker_id, blocked_id FROM user_blocks WHERE blocker_id = ? OR blocked_id = ?',
  )
    .bind(uid, uid)
    .all<{ blocker_id: string; blocked_id: string }>();
  const blockedSet = new Set<string>();
  for (const b of blockedRows.results) {
    blockedSet.add(b.blocker_id === uid ? b.blocked_id : b.blocker_id);
  }

  const activeFriends = friendIds.filter((fid) => !blockedSet.has(fid));

  const friendKitchens: ReturnType<typeof mapKitchenRow>[] = [];
  if (activeFriends.length > 0) {
    const ph = activeFriends.map(() => '?').join(',');
    const fkRows = await c.env.DB.prepare(
      `SELECT k.*, m.id AS member_id, m.role AS role, m.nickname AS my_nickname
       FROM kitchens k
       LEFT JOIN kitchen_members m ON m.kitchen_id = k.id AND m.user_id = ?
       WHERE k.owner_id IN (${ph})
       ORDER BY CASE WHEN k.open_status = 'open' THEN 0 WHEN k.open_status = 'reservation' THEN 1 ELSE 2 END, k.id DESC`,
    )
      .bind(uid, ...activeFriends)
      .all<Record<string, unknown>>();
    for (const r of fkRows.results) {
      friendKitchens.push(mapKitchenRow(r));
    }
  }

  const myMemberRows = await c.env.DB.prepare(
    `SELECT k.*, m.id AS member_id, m.role AS role, m.nickname AS my_nickname
     FROM kitchens k
     JOIN kitchen_members m ON m.kitchen_id = k.id AND m.user_id = ?
     ORDER BY k.id DESC`,
  )
    .bind(uid)
    .all<Record<string, unknown>>();

  const friendKitchenIds = new Set(friendKitchens.map((k) => k.id));
  const joinedKitchens: ReturnType<typeof mapKitchenRow>[] = [];
  const myKitchens: ReturnType<typeof mapKitchenRow>[] = [];

  for (const r of myMemberRows.results) {
    const mapped = mapKitchenRow(r);
    if (mapped.owner_id === uid) {
      myKitchens.push(mapped);
    } else if (!blockedSet.has(mapped.owner_id) && !friendKitchenIds.has(mapped.id)) {
      joinedKitchens.push(mapped);
    }
  }

  return c.json({
    friend_kitchens: friendKitchens,
    joined_kitchens: joinedKitchens,
    my_kitchens: myKitchens,
  });
});

// Strictly bounded (max 20) acquaintance-only activity feed — zero strangers, zero infinite scroll
app.get('/api/social/feed', async (c) => {
  const uid = c.get('userId');

  const friendRows = await c.env.DB.prepare(
    `SELECT CASE WHEN f.user_low = ? THEN f.user_high ELSE f.user_low END AS fid
     FROM friendships f
     WHERE (f.user_low = ? OR f.user_high = ?) AND f.status = 'accepted'`,
  )
    .bind(uid, uid, uid)
    .all<{ fid: string }>();
  const blockedRows = await c.env.DB.prepare(
    'SELECT blocker_id, blocked_id FROM user_blocks WHERE blocker_id = ? OR blocked_id = ?',
  )
    .bind(uid, uid)
    .all<{ blocker_id: string; blocked_id: string }>();
  const blockedSet = new Set<string>();
  for (const b of blockedRows.results) {
    blockedSet.add(b.blocker_id === uid ? b.blocked_id : b.blocker_id);
  }
  const friendIds = friendRows.results.map((r) => r.fid).filter((id) => !blockedSet.has(id));

  // Visible kitchen IDs: my kitchens + joined kitchens + friends' kitchens (excluding blocked owners)
  const memKitchenRows = await c.env.DB.prepare(
    `SELECT k.id, k.owner_id FROM kitchens k
     JOIN kitchen_members m ON m.kitchen_id = k.id AND m.user_id = ?`,
  )
    .bind(uid)
    .all<{ id: number; owner_id: string }>();
  const visibleKitchenIds = new Set<number>();
  for (const r of memKitchenRows.results) {
    if (!blockedSet.has(r.owner_id)) visibleKitchenIds.add(Number(r.id));
  }
  if (friendIds.length > 0) {
    const ph = friendIds.map(() => '?').join(',');
    const fk = await c.env.DB.prepare(`SELECT id FROM kitchens WHERE owner_id IN (${ph})`)
      .bind(...friendIds)
      .all<{ id: number }>();
    for (const r of fk.results) visibleKitchenIds.add(Number(r.id));
  }

  const events: {
    id: string;
    kind: 'new_dish' | 'wish' | 'treat_invite' | 'rating';
    kitchen_id: number;
    kitchen_name: string;
    dish_id: number | null;
    actor_name: string;
    title: string;
    subtitle: string;
    created_at: string;
  }[] = [];

  const kIds = Array.from(visibleKitchenIds);
  if (kIds.length > 0) {
    const ph = kIds.map(() => '?').join(',');

    // Recent public dishes in friends'/shared kitchens (excluding caller's own creations unless needed)
    const dishRows = await c.env.DB.prepare(
      `SELECT d.id, d.kitchen_id, d.name, d.is_signature, d.created_at, k.name AS kitchen_name, u.display_name AS chef_name
       FROM dishes d
       JOIN kitchens k ON k.id = d.kitchen_id
       JOIN users u ON u.id = k.owner_id
       WHERE d.kitchen_id IN (${ph}) AND d.is_public = 1 AND d.is_available = 1
       ORDER BY d.created_at DESC LIMIT 8`,
    )
      .bind(...kIds)
      .all<Record<string, unknown>>();
    for (const d of dishRows.results) {
      const sig = Number(d.is_signature ?? 0) !== 0;
      events.push({
        id: `dish-${d.id}`,
        kind: 'new_dish',
        kitchen_id: Number(d.kitchen_id),
        kitchen_name: String(d.kitchen_name ?? ''),
        dish_id: Number(d.id),
        actor_name: String(d.chef_name ?? '主厨'),
        title: `${d.chef_name || '主厨'} 上新了${sig ? '招牌菜' : '新菜'}「${d.name}」`,
        subtitle: `来自「${d.kitchen_name}」· 去尝尝看`,
        created_at: String(d.created_at ?? nowIso()),
      });
    }

    // Recent wishes in visible kitchens
    const wishRows = await c.env.DB.prepare(
      `SELECT w.id, w.kitchen_id, w.dish_id, w.dish_name, w.requester_id, w.requester_name, w.status, w.created_at, k.name AS kitchen_name
       FROM dish_wishes w
       JOIN kitchens k ON k.id = w.kitchen_id
       WHERE w.kitchen_id IN (${ph})
       ORDER BY w.created_at DESC LIMIT 6`,
    )
      .bind(...kIds)
      .all<Record<string, unknown>>();
    for (const w of wishRows.results) {
      if (blockedSet.has(String(w.requester_id))) continue;
      events.push({
        id: `wish-${w.id}`,
        kind: 'wish',
        kitchen_id: Number(w.kitchen_id),
        kitchen_name: String(w.kitchen_name ?? ''),
        dish_id: w.dish_id != null ? Number(w.dish_id) : null,
        actor_name: String(w.requester_name ?? '朋友'),
        title: `${w.requester_name || '朋友'} 许愿想吃「${w.dish_name}」`,
        subtitle: `在「${w.kitchen_name}」许愿池`,
        created_at: String(w.created_at ?? nowIso()),
      });
    }
  }

  // Recent treat invitations sent to/from user
  const invRows = await c.env.DB.prepare(
    `SELECT t.*, k.name AS kitchen_name
     FROM treat_invitations t
     JOIN kitchens k ON k.id = t.kitchen_id
     WHERE (t.invitee_id = ? OR t.host_id = ?) AND t.status IN ('sent', 'accepted')
     ORDER BY t.created_at DESC LIMIT 6`,
  )
    .bind(uid, uid)
    .all<Record<string, unknown>>();
  for (const inv of invRows.results) {
    if (blockedSet.has(String(inv.host_id)) || (inv.invitee_id && blockedSet.has(String(inv.invitee_id)))) {
      continue;
    }
    events.push({
      id: `treat-${inv.id}`,
      kind: 'treat_invite',
      kitchen_id: Number(inv.kitchen_id),
      kitchen_name: String(inv.kitchen_name ?? ''),
      dish_id: null,
      actor_name: String(inv.host_name ?? '主厨'),
      title: `${inv.host_name || '主厨'} 发来请客邀请：${inv.title}`,
      subtitle: `${inv.meal_date} ${inv.meal_time} · ${inv.kitchen_name}`,
      created_at: String(inv.created_at ?? nowIso()),
    });
  }

  events.sort((a, b) => b.created_at.localeCompare(a.created_at));
  return c.json({ events: events.slice(0, 20) });
});

// 4. Dish Wish Pool (美食许愿池)
app.get('/api/kitchens/:id/wishes', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  if (!(await canViewKitchen(c.env, kitchenId, uid))) return c.json({ error: 'forbidden' }, 403);

  const m = await getMembership(c.env.DB, kitchenId, uid);
  const canManage = m?.canManage === true;

  const rows = canManage
    ? await c.env.DB.prepare(
        `SELECT w.*, k.name AS kitchen_name FROM dish_wishes w
         JOIN kitchens k ON k.id = w.kitchen_id
         WHERE w.kitchen_id = ?
         ORDER BY CASE WHEN w.status = 'pending' THEN 0 ELSE 1 END, w.id DESC LIMIT 60`,
      )
        .bind(kitchenId)
        .all<Record<string, unknown>>()
    : await c.env.DB.prepare(
        `SELECT w.*, k.name AS kitchen_name FROM dish_wishes w
         JOIN kitchens k ON k.id = w.kitchen_id
         WHERE w.kitchen_id = ? AND (w.requester_id = ? OR w.status IN ('accepted', 'fulfilled'))
         ORDER BY w.id DESC LIMIT 60`,
      )
        .bind(kitchenId, uid)
        .all<Record<string, unknown>>();

  return c.json({ wishes: rows.results.map(mapWishRow) });
});

app.post('/api/kitchens/:id/wishes', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  if (!(await canViewKitchen(c.env, kitchenId, uid))) return c.json({ error: 'forbidden' }, 403);

  const body = await c.req.json<{
    dishId?: number | null;
    dishName?: string;
    note?: string;
    preferredDate?: string | null;
    requesterName?: string;
  }>();

  let dishId: number | null = body.dishId != null ? Number(body.dishId) : null;
  let dishName = (body.dishName ?? '').trim().slice(0, 40);

  if (dishId != null) {
    const d = await c.env.DB.prepare('SELECT id, name FROM dishes WHERE id = ? AND kitchen_id = ?')
      .bind(dishId, kitchenId)
      .first<{ id: number; name: string }>();
    if (!d) return c.json({ error: 'dish_not_in_kitchen' }, 400);
    dishName = d.name;
  }
  if (!dishName) return c.json({ error: 'wish_dish_required' }, 400);

  const preferredDate = body.preferredDate && /^\d{4}-\d{2}-\d{2}$/.test(body.preferredDate)
    ? body.preferredDate
    : null;
  const note = (body.note ?? '').trim().slice(0, 200);
  const requesterName = (body.requesterName ?? '').trim().slice(0, 20) || c.get('userName') || '朋友';
  const now = nowIso();

  const res = await c.env.DB.prepare(
    `INSERT INTO dish_wishes
       (kitchen_id, requester_id, requester_name, dish_id, dish_name, note, preferred_date, status, created_at, updated_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, 'pending', ?, ?)`,
  )
    .bind(kitchenId, uid, requesterName, dishId, dishName, note, preferredDate, now, now)
    .run();
  const wishId = Number(res.meta.last_row_id);

  await notifyKitchenManagers(
    c.env.DB,
    kitchenId,
    uid,
    null,
    `${requesterName} 在许愿池点名想吃「${dishName}」`,
    note || '去许愿池看看要不要安排上吧',
    now,
  );

  const row = await c.env.DB.prepare(
    `SELECT w.*, k.name AS kitchen_name FROM dish_wishes w JOIN kitchens k ON k.id = w.kitchen_id WHERE w.id = ?`,
  )
    .bind(wishId)
    .first<Record<string, unknown>>();
  return c.json({ wish: mapWishRow(row!) }, 201);
});

app.post('/api/wishes/:wishId/respond', async (c) => {
  const uid = c.get('userId');
  const wishId = Number(c.req.param('wishId'));
  const wish = await c.env.DB.prepare('SELECT * FROM dish_wishes WHERE id = ?')
    .bind(wishId)
    .first<Record<string, unknown>>();
  if (!wish) return c.json({ error: 'wish_not_found' }, 404);

  const kitchenId = Number(wish.kitchen_id);
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{
    action?: string; // 'accept' | 'defer' | 'decline'
    reply?: string;
    convertToDish?: boolean;
    convertToReservation?: boolean;
    orderDate?: string;
    mealTimeStart?: string;
  }>();
  const action = (body.action ?? '').trim().toLowerCase();
  if (!['accept', 'defer', 'decline'].includes(action)) {
    return c.json({ error: 'invalid_action' }, 400);
  }

  const nextStatus = action === 'accept' ? 'accepted' : action === 'defer' ? 'deferred' : 'declined';
  const reply = (body.reply ?? '').trim().slice(0, 200);
  const now = nowIso();
  let createdDishId: number | null = wish.created_dish_id != null ? Number(wish.created_dish_id) : null;
  let createdOrderId: number | null = wish.created_order_id != null ? Number(wish.created_order_id) : null;

  // Optional: convert custom wish into a menu draft dish (unpublished by default so chef can polish it)
  if (action === 'accept' && body.convertToDish === true && wish.dish_id == null && createdDishId == null) {
    const cnt = await c.env.DB.prepare('SELECT COUNT(*) AS cnt FROM dishes WHERE kitchen_id = ?')
      .bind(kitchenId)
      .first<{ cnt: number }>();
    const dRes = await c.env.DB.prepare(
      `INSERT INTO dishes
         (kitchen_id, owner_id, name, description, recipe, image_paths, tags,
          is_public, is_recipe_public, is_available, is_signature, prep_status, sort_order, created_at, updated_at)
       VALUES (?, ?, ?, ?, '', '[]', '["许愿新作"]', 0, 1, 1, 0, 'need_buy', ?, ?, ?)`,
    )
      .bind(
        kitchenId,
        uid,
        String(wish.dish_name),
        `来自 ${wish.requester_name} 的美食许愿${wish.note ? `：${wish.note}` : ''}`,
        Number(cnt?.cnt ?? 0) + 1,
        now,
        now,
      )
      .run();
    createdDishId = Number(dRes.meta.last_row_id);
  }

  // Optional: convert wish into a scheduled reservation order
  if (action === 'accept' && body.convertToReservation === true && createdOrderId == null) {
    const targetDishId = wish.dish_id != null ? Number(wish.dish_id) : createdDishId;
    const orderDate =
      body.orderDate && /^\d{4}-\d{2}-\d{2}$/.test(body.orderDate)
        ? body.orderDate
        : (wish.preferred_date ? String(wish.preferred_date) : addDaysIso(todayBeijingDate(), 1));
    const mealTimeStart =
      body.mealTimeStart && /^([01]\d|2[0-3]):[0-5]\d$/.test(body.mealTimeStart)
        ? body.mealTimeStart
        : '18:30';
    const kitchenRow = await c.env.DB.prepare('SELECT owner_id FROM kitchens WHERE id = ?')
      .bind(kitchenId)
      .first<{ owner_id: string }>();
    const oRes = await c.env.DB.prepare(
      `INSERT INTO orders
         (kitchen_id, owner_id, diner_id, diner_name, status, note, order_date, meal_time_type, meal_time_start, created_at)
       VALUES (?, ?, ?, ?, 'pending', ?, ?, 'point', ?, ?)`,
    )
      .bind(
        kitchenId,
        kitchenRow?.owner_id ?? uid,
        String(wish.requester_id),
        String(wish.requester_name ?? '朋友'),
        `由许愿池转预约${reply ? `：${reply}` : ''}`,
        orderDate,
        mealTimeStart,
        now,
      )
      .run();
    createdOrderId = Number(oRes.meta.last_row_id);
    await c.env.DB.prepare(
      `INSERT INTO order_items (order_id, dish_id, dish_name, quantity) VALUES (?, ?, ?, 1)`,
    )
      .bind(createdOrderId, targetDishId, String(wish.dish_name))
      .run();
  }

  await c.env.DB.prepare(
    `UPDATE dish_wishes
     SET status = ?, chef_reply = ?, created_dish_id = ?, created_order_id = ?, updated_at = ?
     WHERE id = ?`,
  )
    .bind(nextStatus, reply, createdDishId, createdOrderId, now, wishId)
    .run();

  if (String(wish.requester_id) !== uid) {
    const title =
      action === 'accept'
        ? `主厨答应安排你的许愿「${wish.dish_name}」啦！`
        : action === 'defer'
          ? `主厨把「${wish.dish_name}」记到改天清单里了`
          : `主厨婉拒了这次「${wish.dish_name}」许愿`;
    await c.env.DB.prepare(
      `INSERT INTO notifications (user_id, kitchen_id, order_id, title, body, created_at)
       VALUES (?, ?, ?, ?, ?, ?)`,
    )
      .bind(wish.requester_id, kitchenId, createdOrderId, title, reply || '快去看看主厨的留言吧', now)
      .run();
  }

  const updated = await c.env.DB.prepare(
    `SELECT w.*, k.name AS kitchen_name FROM dish_wishes w JOIN kitchens k ON k.id = w.kitchen_id WHERE w.id = ?`,
  )
    .bind(wishId)
    .first<Record<string, unknown>>();
  return c.json({ wish: mapWishRow(updated!) });
});

// 5. Treat Invitations (请客邀请函)
app.get('/api/treat-invitations', async (c) => {
  const uid = c.get('userId');
  const blockedRows = await c.env.DB.prepare(
    'SELECT blocker_id, blocked_id FROM user_blocks WHERE blocker_id = ? OR blocked_id = ?',
  )
    .bind(uid, uid)
    .all<{ blocker_id: string; blocked_id: string }>();
  const blockedSet = new Set<string>();
  for (const b of blockedRows.results) {
    blockedSet.add(b.blocker_id === uid ? b.blocked_id : b.blocker_id);
  }

  const recvRows = await c.env.DB.prepare(
    `SELECT t.*, k.name AS kitchen_name FROM treat_invitations t
     JOIN kitchens k ON k.id = t.kitchen_id
     WHERE t.invitee_id = ? ORDER BY t.id DESC LIMIT 40`,
  )
    .bind(uid)
    .all<Record<string, unknown>>();
  const sentRows = await c.env.DB.prepare(
    `SELECT t.*, k.name AS kitchen_name FROM treat_invitations t
     JOIN kitchens k ON k.id = t.kitchen_id
     WHERE t.host_id = ? ORDER BY t.id DESC LIMIT 40`,
  )
    .bind(uid)
    .all<Record<string, unknown>>();

  return c.json({
    received: recvRows.results.filter((r) => !blockedSet.has(String(r.host_id))).map(mapTreatInvitationRow),
    sent: sentRows.results
      .filter((r) => !r.invitee_id || !blockedSet.has(String(r.invitee_id)))
      .map(mapTreatInvitationRow),
  });
});

app.post('/api/kitchens/:id/treat-invitations', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{
    inviteeId?: string | null;
    inviteeName?: string;
    title?: string;
    message?: string;
    mealDate?: string;
    mealTime?: string;
    recommendedDishIds?: number[];
  }>();

  const inviteeId = body.inviteeId?.trim() || null;
  if (inviteeId) {
    if (await isBlockedBetween(c.env.DB, uid, inviteeId)) {
      return c.json({ error: 'user_blocked' }, 403);
    }
  }

  const title = (body.title ?? '').trim().slice(0, 60) || '请你来我家吃饭！';
  const message = (body.message ?? '').trim().slice(0, 240);
  const mealDate =
    body.mealDate && /^\d{4}-\d{2}-\d{2}$/.test(body.mealDate)
      ? body.mealDate
      : addDaysIso(todayBeijingDate(), 1);
  const mealTime = (body.mealTime ?? '18:30').trim().slice(0, 16) || '18:30';
  const hostName = m.nickname || c.get('userName') || '主厨';

  let inviteeName = (body.inviteeName ?? '').trim().slice(0, 24);
  if (inviteeId && !inviteeName) {
    const u = await c.env.DB.prepare('SELECT display_name FROM users WHERE id = ?')
      .bind(inviteeId)
      .first<{ display_name: string }>();
    inviteeName = u?.display_name || '好朋友';
  }

  const rawDishIds = Array.isArray(body.recommendedDishIds)
    ? body.recommendedDishIds.map((x) => Number(x)).filter((x) => Number.isFinite(x) && x > 0).slice(0, 10)
    : [];
  let validDishIds: number[] = [];
  let dishNames: string[] = [];
  if (rawDishIds.length > 0) {
    const ph = rawDishIds.map(() => '?').join(',');
    const dRows = await c.env.DB.prepare(
      `SELECT id, name FROM dishes WHERE kitchen_id = ? AND id IN (${ph})`,
    )
      .bind(kitchenId, ...rawDishIds)
      .all<{ id: number; name: string }>();
    validDishIds = dRows.results.map((d) => Number(d.id));
    dishNames = dRows.results.map((d) => d.name);
  }

  const code = `INV${generateInviteCode(6)}`;
  const now = nowIso();

  const res = await c.env.DB.prepare(
    `INSERT INTO treat_invitations
       (kitchen_id, host_id, host_name, invitee_id, invitee_name, code, title, message, meal_date, meal_time,
        recommended_dish_ids, recommended_dish_names, status, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 'sent', ?)`,
  )
    .bind(
      kitchenId,
      uid,
      hostName,
      inviteeId,
      inviteeName || '好朋友',
      code,
      title,
      message,
      mealDate,
      mealTime,
      JSON.stringify(validDishIds),
      JSON.stringify(dishNames),
      now,
    )
    .run();
  const invId = Number(res.meta.last_row_id);

  if (inviteeId && inviteeId !== uid) {
    await c.env.DB.prepare(
      `INSERT INTO notifications (user_id, kitchen_id, title, body, created_at)
       VALUES (?, ?, ?, ?, ?)`,
    )
      .bind(
        inviteeId,
        kitchenId,
        `${hostName} 发来一张请客邀请函`,
        `${title}（${mealDate} ${mealTime}）`,
        now,
      )
      .run();
  }

  const row = await c.env.DB.prepare(
    `SELECT t.*, k.name AS kitchen_name FROM treat_invitations t JOIN kitchens k ON k.id = t.kitchen_id WHERE t.id = ?`,
  )
    .bind(invId)
    .first<Record<string, unknown>>();
  return c.json({ invitation: mapTreatInvitationRow(row!) }, 201);
});

app.post('/api/treat-invitations/:id/rsvp', async (c) => {
  const uid = c.get('userId');
  const myName = c.get('userName') || '朋友';
  const id = Number(c.req.param('id'));
  const inv = await c.env.DB.prepare('SELECT * FROM treat_invitations WHERE id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  if (!inv) return c.json({ error: 'invitation_not_found' }, 404);
  if (inv.invitee_id && String(inv.invitee_id) !== uid) {
    return c.json({ error: 'forbidden' }, 403);
  }
  if (await isBlockedBetween(c.env.DB, uid, String(inv.host_id))) {
    return c.json({ error: 'user_blocked' }, 403);
  }
  if (inv.status === 'cancelled') return c.json({ error: 'invitation_cancelled' }, 400);

  const body = await c.req.json<{ status?: string; note?: string }>();
  const status = (body.status ?? '').trim().toLowerCase();
  if (status !== 'accepted' && status !== 'declined') {
    return c.json({ error: 'invalid_action' }, 400);
  }
  const note = (body.note ?? '').trim().slice(0, 160);
  const now = nowIso();

  const stmts: D1PreparedStatement[] = [
    c.env.DB.prepare(
      `UPDATE treat_invitations
       SET invitee_id = COALESCE(invitee_id, ?), status = ?, rsvp_note = ?, responded_at = ?
       WHERE id = ?`,
    ).bind(uid, status, note, now, id),
  ];

  // Auto-grant guest membership when accepting a treat invitation so friend can immediately browse & order
  if (status === 'accepted') {
    stmts.push(
      c.env.DB.prepare(
        `INSERT OR IGNORE INTO kitchen_members (kitchen_id, user_id, role, nickname, created_at)
         VALUES (?, ?, 'guest', ?, ?)`,
      ).bind(Number(inv.kitchen_id), uid, myName, now),
    );
  }
  if (String(inv.host_id) !== uid) {
    stmts.push(
      c.env.DB.prepare(
        `INSERT INTO notifications (user_id, kitchen_id, title, body, created_at)
         VALUES (?, ?, ?, ?, ?)`,
      ).bind(
        inv.host_id,
        Number(inv.kitchen_id),
        status === 'accepted' ? `${myName} 接受了你的请客邀请！` : `${myName} 这次暂时来不了`,
        note || (status === 'accepted' ? '不见不散，期待开饭！' : '下次再约～'),
        now,
      ),
    );
  }
  await c.env.DB.batch(stmts);

  const updated = await c.env.DB.prepare(
    `SELECT t.*, k.name AS kitchen_name FROM treat_invitations t JOIN kitchens k ON k.id = t.kitchen_id WHERE t.id = ?`,
  )
    .bind(id)
    .first<Record<string, unknown>>();
  return c.json({ invitation: mapTreatInvitationRow(updated!) });
});

app.post('/api/treat-invitations/:id/cancel', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const inv = await c.env.DB.prepare('SELECT host_id FROM treat_invitations WHERE id = ?')
    .bind(id)
    .first<{ host_id: string }>();
  if (!inv) return c.json({ error: 'invitation_not_found' }, 404);
  if (inv.host_id !== uid) return c.json({ error: 'forbidden' }, 403);
  await c.env.DB.prepare("UPDATE treat_invitations SET status = 'cancelled' WHERE id = ?").bind(id).run();
  return c.json({ ok: true });
});

// 6. Dish Reactions (like / favorite / yummy / want) & My Favorites
app.get('/api/dishes/:id/reactions', async (c) => {
  const uid = c.get('userId');
  const dishId = Number(c.req.param('id'));
  const dish = await c.env.DB.prepare('SELECT id, kitchen_id, is_public FROM dishes WHERE id = ?')
    .bind(dishId)
    .first<{ id: number; kitchen_id: number; is_public: number }>();
  if (!dish) return c.json({ error: 'not_found' }, 404);
  if (!(await canViewKitchen(c.env, dish.kitchen_id, uid))) return c.json({ error: 'forbidden' }, 403);

  const countRows = await c.env.DB.prepare(
    'SELECT kind, COUNT(*) AS cnt FROM dish_reactions WHERE dish_id = ? GROUP BY kind',
  )
    .bind(dishId)
    .all<{ kind: string; cnt: number }>();
  const myRows = await c.env.DB.prepare(
    'SELECT kind FROM dish_reactions WHERE dish_id = ? AND user_id = ?',
  )
    .bind(dishId, uid)
    .all<{ kind: string }>();

  const counts: Record<string, number> = { like: 0, favorite: 0, yummy: 0, want: 0 };
  for (const r of countRows.results) counts[r.kind] = Number(r.cnt);
  return c.json({
    dish_id: dishId,
    counts,
    my_reactions: myRows.results.map((r) => r.kind),
  });
});

app.post('/api/dishes/:id/reactions/toggle', async (c) => {
  const uid = c.get('userId');
  const dishId = Number(c.req.param('id'));
  const dish = await c.env.DB.prepare('SELECT id, kitchen_id, is_public FROM dishes WHERE id = ?')
    .bind(dishId)
    .first<{ id: number; kitchen_id: number; is_public: number }>();
  if (!dish) return c.json({ error: 'not_found' }, 404);
  if (!(await canViewKitchen(c.env, dish.kitchen_id, uid))) return c.json({ error: 'forbidden' }, 403);

  const body = await c.req.json<{ kind?: string }>();
  const kind = (body.kind ?? '').trim().toLowerCase();
  if (!VALID_REACTION_KINDS.has(kind)) return c.json({ error: 'invalid_reaction_kind' }, 400);

  const existing = await c.env.DB.prepare(
    'SELECT id FROM dish_reactions WHERE dish_id = ? AND user_id = ? AND kind = ?',
  )
    .bind(dishId, uid, kind)
    .first<{ id: number }>();

  let active = false;
  if (existing) {
    await c.env.DB.prepare('DELETE FROM dish_reactions WHERE id = ?').bind(existing.id).run();
    active = false;
  } else {
    await c.env.DB.prepare(
      `INSERT INTO dish_reactions (kitchen_id, dish_id, user_id, kind, created_at) VALUES (?, ?, ?, ?, ?)`,
    )
      .bind(dish.kitchen_id, dishId, uid, kind, nowIso())
      .run();
    active = true;
  }

  const countRows = await c.env.DB.prepare(
    'SELECT kind, COUNT(*) AS cnt FROM dish_reactions WHERE dish_id = ? GROUP BY kind',
  )
    .bind(dishId)
    .all<{ kind: string; cnt: number }>();
  const myRows = await c.env.DB.prepare(
    'SELECT kind FROM dish_reactions WHERE dish_id = ? AND user_id = ?',
  )
    .bind(dishId, uid)
    .all<{ kind: string }>();

  const counts: Record<string, number> = { like: 0, favorite: 0, yummy: 0, want: 0 };
  for (const r of countRows.results) counts[r.kind] = Number(r.cnt);
  return c.json({
    dish_id: dishId,
    kind,
    active,
    counts,
    my_reactions: myRows.results.map((r) => r.kind),
  });
});

app.get('/api/social/favorites', async (c) => {
  const uid = c.get('userId');
  const rows = await c.env.DB.prepare(
    `SELECT d.*, k.name AS kitchen_name, k.owner_id AS kitchen_owner_id
     FROM dish_reactions dr
     JOIN dishes d ON d.id = dr.dish_id
     JOIN kitchens k ON k.id = d.kitchen_id
     WHERE dr.user_id = ? AND dr.kind = 'favorite' AND d.is_public = 1
     ORDER BY dr.id DESC LIMIT 60`,
  )
    .bind(uid)
    .all<Record<string, unknown>>();

  const results: Record<string, unknown>[] = [];
  for (const r of rows.results) {
    if (await canViewKitchen(c.env, Number(r.kitchen_id), uid)) {
      results.push({
        ...mapDishRow(r, { includePrivateRecipe: false }),
        kitchen_name: String(r.kitchen_name ?? ''),
      });
    }
  }
  return c.json({ dishes: results });
});

// ---------- Phase 6: Multi-Person Meal Events & Collaborative Dining ----------

const VALID_TASK_KINDS = new Set(['bring_dish', 'buy_ingredient', 'bring_drink', 'prep']);
const VALID_RSVP_STATUSES = new Set(['going', 'maybe', 'declined']);

function mapMealEventRow(row: Record<string, unknown>) {
  return {
    id: Number(row.id),
    kitchen_id: Number(row.kitchen_id),
    kitchen_name: row.kitchen_name ? String(row.kitchen_name) : '',
    host_id: String(row.host_id ?? ''),
    host_name: String(row.host_name ?? '主厨'),
    code: String(row.code ?? ''),
    title: String(row.title ?? ''),
    description: String(row.description ?? ''),
    event_date: String(row.event_date ?? ''),
    event_time: String(row.event_time ?? '18:30'),
    location_note: String(row.location_note ?? ''),
    status: String(row.status ?? 'planning'),
    linked_order_id: row.linked_order_id != null ? Number(row.linked_order_id) : null,
    participant_count: row.participant_count != null ? Number(row.participant_count) : undefined,
    created_at: String(row.created_at ?? nowIso()),
    confirmed_at: row.confirmed_at ? String(row.confirmed_at) : null,
    completed_at: row.completed_at ? String(row.completed_at) : null,
    cancelled_at: row.cancelled_at ? String(row.cancelled_at) : null,
  };
}

async function getMealEventAccess(db: D1Database, eventId: number, userId: string) {
  const event = await db
    .prepare(
      `SELECT e.*, k.name AS kitchen_name, k.owner_id AS kitchen_owner_id,
              k.inventory_mode AS kitchen_inventory_mode, k.link_ingredients AS kitchen_link_ingredients
       FROM meal_events e
       JOIN kitchens k ON k.id = e.kitchen_id
       WHERE e.id = ?`,
    )
    .bind(eventId)
    .first<Record<string, unknown>>();
  if (!event) return null;

  const participant = await db
    .prepare('SELECT * FROM meal_participants WHERE event_id = ? AND user_id = ?')
    .bind(eventId, userId)
    .first<{ id: number; role: string; rsvp_status: string; display_name: string }>();
  const membership = await getMembership(db, Number(event.kitchen_id), userId);
  const canManage =
    String(event.host_id) === userId ||
    participant?.role === 'host' ||
    participant?.role === 'co_host' ||
    membership?.canManage === true;
  const canView = canManage || participant != null;

  return { event, participant, membership, canManage, canView };
}

async function loadMealEventDetail(db: D1Database, eventId: number, userId: string) {
  const access = await getMealEventAccess(db, eventId, userId);
  if (!access || !access.canView) return null;

  const [participantsRows, candidatesRows, votesRows, menuRows, tasksRows] = await Promise.all([
    db
      .prepare('SELECT * FROM meal_participants WHERE event_id = ? ORDER BY id ASC')
      .bind(eventId)
      .all<Record<string, unknown>>(),
    db
      .prepare('SELECT * FROM meal_candidate_dishes WHERE event_id = ? ORDER BY id ASC')
      .bind(eventId)
      .all<Record<string, unknown>>(),
    db
      .prepare('SELECT candidate_id, user_id FROM meal_votes WHERE event_id = ?')
      .bind(eventId)
      .all<{ candidate_id: number; user_id: string }>(),
    db
      .prepare('SELECT * FROM meal_menu_items WHERE event_id = ? ORDER BY id ASC')
      .bind(eventId)
      .all<Record<string, unknown>>(),
    db
      .prepare('SELECT * FROM meal_tasks WHERE event_id = ? ORDER BY id ASC')
      .bind(eventId)
      .all<Record<string, unknown>>(),
  ]);

  const voteCountByCand = new Map<number, number>();
  const myVotedCands = new Set<number>();
  for (const v of votesRows.results) {
    const cid = Number(v.candidate_id);
    voteCountByCand.set(cid, (voteCountByCand.get(cid) ?? 0) + 1);
    if (v.user_id === userId) myVotedCands.add(cid);
  }

  const candidates = candidatesRows.results
    .map((r) => {
      const cid = Number(r.id);
      return {
        id: cid,
        event_id: eventId,
        dish_id: r.dish_id != null ? Number(r.dish_id) : null,
        dish_name: String(r.dish_name ?? ''),
        suggested_by: String(r.suggested_by ?? ''),
        suggested_by_name: String(r.suggested_by_name ?? '朋友'),
        note: String(r.note ?? ''),
        vote_count: voteCountByCand.get(cid) ?? 0,
        my_voted: myVotedCands.has(cid),
        created_at: String(r.created_at ?? nowIso()),
      };
    })
    .sort((a, b) => (b.vote_count !== a.vote_count ? b.vote_count - a.vote_count : a.id - b.id));

  return {
    event: {
      ...mapMealEventRow(access.event),
      participant_count: participantsRows.results.filter((p) => p.rsvp_status !== 'declined').length,
    },
    can_manage: access.canManage,
    participants: participantsRows.results.map((p) => ({
      id: Number(p.id),
      event_id: eventId,
      user_id: String(p.user_id ?? ''),
      display_name: String(p.display_name ?? '朋友'),
      role: String(p.role ?? 'guest'),
      rsvp_status: String(p.rsvp_status ?? 'going'),
      dietary_note: String(p.dietary_note ?? ''),
      joined_at: String(p.joined_at ?? nowIso()),
    })),
    candidates,
    menu_items: menuRows.results.map((m) => ({
      id: Number(m.id),
      event_id: eventId,
      dish_id: m.dish_id != null ? Number(m.dish_id) : null,
      dish_name: String(m.dish_name ?? ''),
      portions: Number(m.portions ?? 1),
      assigned_to_user_id: m.assigned_to_user_id ? String(m.assigned_to_user_id) : null,
      assigned_to_name: String(m.assigned_to_name ?? ''),
      note: String(m.note ?? ''),
    })),
    tasks: tasksRows.results.map((t) => ({
      id: Number(t.id),
      event_id: eventId,
      kind: String(t.kind ?? 'bring_dish'),
      title: String(t.title ?? ''),
      detail: String(t.detail ?? ''),
      assignee_id: t.assignee_id ? String(t.assignee_id) : null,
      assignee_name: String(t.assignee_name ?? ''),
      status: String(t.status ?? 'open'),
      created_by: String(t.created_by ?? ''),
    })),
  };
}

app.get('/api/meal-events', async (c) => {
  const uid = c.get('userId');
  const rows = await c.env.DB.prepare(
    `SELECT DISTINCT e.*, k.name AS kitchen_name,
            (SELECT COUNT(*) FROM meal_participants mp WHERE mp.event_id = e.id AND mp.rsvp_status != 'declined') AS participant_count
     FROM meal_events e
     JOIN kitchens k ON k.id = e.kitchen_id
     LEFT JOIN meal_participants p ON p.event_id = e.id AND p.user_id = ?
     LEFT JOIN kitchen_members m ON m.kitchen_id = e.kitchen_id AND m.user_id = ? AND m.role IN ('owner', 'chef', 'member')
     WHERE e.host_id = ? OR p.id IS NOT NULL OR m.id IS NOT NULL
     ORDER BY CASE WHEN e.status IN ('planning', 'voting', 'confirmed') THEN 0 ELSE 1 END,
              e.event_date ASC, e.id DESC
     LIMIT 60`,
  )
    .bind(uid, uid, uid)
    .all<Record<string, unknown>>();
  return c.json({ events: rows.results.map(mapMealEventRow) });
});

app.post('/api/kitchens/:id/meal-events', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  const m = await getMembership(c.env.DB, kitchenId, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{
    title?: string;
    description?: string;
    eventDate?: string;
    eventTime?: string;
    locationNote?: string;
    inviteFriendIds?: string[];
    initialDishIds?: number[];
  }>();

  const title = (body.title ?? '').trim().slice(0, 60);
  if (!title) return c.json({ error: 'meal_event_title_required' }, 400);
  const eventDate =
    body.eventDate && /^\d{4}-\d{2}-\d{2}$/.test(body.eventDate)
      ? body.eventDate
      : addDaysIso(todayBeijingDate(), 2);
  const eventTime = (body.eventTime ?? '18:30').trim().slice(0, 16) || '18:30';
  const description = (body.description ?? '').trim().slice(0, 240);
  const locationNote = (body.locationNote ?? '').trim().slice(0, 100);
  const hostName = m.nickname || c.get('userName') || '主厨';
  const code = `EVT${generateInviteCode(5)}`;
  const now = nowIso();

  const rawInitialDishIds = Array.isArray(body.initialDishIds)
    ? body.initialDishIds.map((x) => Number(x)).filter((x) => Number.isFinite(x) && x > 0).slice(0, 15)
    : [];
  const initialStatus = rawInitialDishIds.length > 0 ? 'voting' : 'planning';

  const ins = await c.env.DB.prepare(
    `INSERT INTO meal_events
       (kitchen_id, host_id, host_name, code, title, description, event_date, event_time, location_note, status, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
  )
    .bind(kitchenId, uid, hostName, code, title, description, eventDate, eventTime, locationNote, initialStatus, now)
    .run();
  const eventId = Number(ins.meta.last_row_id);

  const stmts: D1PreparedStatement[] = [
    c.env.DB.prepare(
      `INSERT INTO meal_participants (event_id, user_id, display_name, role, rsvp_status, joined_at)
       VALUES (?, ?, ?, 'host', 'going', ?)`,
    ).bind(eventId, uid, hostName, now),
  ];

  // Seed initial candidate dishes from kitchen menu
  if (rawInitialDishIds.length > 0) {
    const ph = rawInitialDishIds.map(() => '?').join(',');
    const dRows = await c.env.DB.prepare(
      `SELECT id, name FROM dishes WHERE kitchen_id = ? AND id IN (${ph})`,
    )
      .bind(kitchenId, ...rawInitialDishIds)
      .all<{ id: number; name: string }>();
    for (const d of dRows.results) {
      stmts.push(
        c.env.DB.prepare(
          `INSERT INTO meal_candidate_dishes (event_id, dish_id, dish_name, suggested_by, suggested_by_name, note, created_at)
           VALUES (?, ?, ?, ?, ?, '', ?)`,
        ).bind(eventId, d.id, d.name, uid, hostName, now),
      );
    }
  }

  // Invite friends directly (skipping blocked users)
  const inviteIds = Array.isArray(body.inviteFriendIds)
    ? Array.from(new Set(body.inviteFriendIds.map((x) => String(x).trim()).filter((x) => x && x !== uid))).slice(0, 20)
    : [];
  for (const fid of inviteIds) {
    if (await isBlockedBetween(c.env.DB, uid, fid)) continue;
    const u = await c.env.DB.prepare('SELECT id, display_name FROM users WHERE id = ?')
      .bind(fid)
      .first<{ id: string; display_name: string }>();
    if (!u) continue;
    stmts.push(
      c.env.DB.prepare(
        `INSERT OR IGNORE INTO meal_participants (event_id, user_id, display_name, role, rsvp_status, joined_at)
         VALUES (?, ?, ?, 'guest', 'maybe', ?)`,
      ).bind(eventId, u.id, u.display_name || '朋友', now),
      c.env.DB.prepare(
        `INSERT INTO notifications (user_id, kitchen_id, title, body, created_at)
         VALUES (?, ?, ?, ?, ?)`,
      ).bind(u.id, kitchenId, `${hostName} 邀请你加入饭局「${title}」`, `${eventDate} ${eventTime} · 快来投票选菜`, now),
    );
  }

  await c.env.DB.batch(stmts);
  const detail = await loadMealEventDetail(c.env.DB, eventId, uid);
  return c.json(detail!, 201);
});

app.post('/api/meal-events/join', async (c) => {
  const uid = c.get('userId');
  const myName = c.get('userName') || '朋友';
  const body = await c.req.json<{ code?: string; displayName?: string }>();
  const code = (body.code ?? '').trim().toUpperCase();
  if (!code) return c.json({ error: 'meal_event_not_found' }, 404);

  const event = await c.env.DB.prepare('SELECT * FROM meal_events WHERE UPPER(code) = ?')
    .bind(code)
    .first<{ id: number; kitchen_id: number; host_id: string; status: string }>();
  if (!event) return c.json({ error: 'meal_event_not_found' }, 404);
  if (event.status === 'cancelled') return c.json({ error: 'meal_event_cancelled' }, 400);
  if (await isBlockedBetween(c.env.DB, uid, event.host_id)) {
    return c.json({ error: 'user_blocked' }, 403);
  }

  const nick = (body.displayName ?? '').trim().slice(0, 20) || myName;
  const now = nowIso();
  await c.env.DB.batch([
    c.env.DB.prepare(
      `INSERT INTO meal_participants (event_id, user_id, display_name, role, rsvp_status, joined_at)
       VALUES (?, ?, ?, 'guest', 'going', ?)
       ON CONFLICT(event_id, user_id) DO UPDATE SET rsvp_status = 'going'`,
    ).bind(event.id, uid, nick, now),
    c.env.DB.prepare(
      `INSERT OR IGNORE INTO kitchen_members (kitchen_id, user_id, role, nickname, created_at)
       VALUES (?, ?, 'guest', ?, ?)`,
    ).bind(event.kitchen_id, uid, nick, now),
  ]);

  const detail = await loadMealEventDetail(c.env.DB, event.id, uid);
  return c.json(detail!);
});

app.get('/api/meal-events/:id', async (c) => {
  const uid = c.get('userId');
  const eventId = Number(c.req.param('id'));
  const detail = await loadMealEventDetail(c.env.DB, eventId, uid);
  if (!detail) return c.json({ error: 'forbidden' }, 403);
  return c.json(detail);
});

app.post('/api/meal-events/:id/rsvp', async (c) => {
  const uid = c.get('userId');
  const eventId = Number(c.req.param('id'));
  const access = await getMealEventAccess(c.env.DB, eventId, uid);
  if (!access || !access.canView) return c.json({ error: 'forbidden' }, 403);

  const body = await c.req.json<{ rsvpStatus?: string; dietaryNote?: string }>();
  const rsvp = (body.rsvpStatus ?? 'going').trim().toLowerCase();
  if (!VALID_RSVP_STATUSES.has(rsvp)) return c.json({ error: 'invalid_action' }, 400);
  const dietary = (body.dietaryNote ?? '').trim().slice(0, 80);

  await c.env.DB.prepare(
    `INSERT INTO meal_participants (event_id, user_id, display_name, role, rsvp_status, dietary_note, joined_at)
     VALUES (?, ?, ?, ?, ?, ?, ?)
     ON CONFLICT(event_id, user_id) DO UPDATE SET rsvp_status = excluded.rsvp_status, dietary_note = excluded.dietary_note`,
  )
    .bind(
      eventId,
      uid,
      access.participant?.display_name || c.get('userName') || '朋友',
      access.canManage ? 'host' : 'guest',
      rsvp,
      dietary,
      nowIso(),
    )
    .run();
  return c.json({ ok: true, rsvp_status: rsvp });
});

app.post('/api/meal-events/:id/candidates', async (c) => {
  const uid = c.get('userId');
  const eventId = Number(c.req.param('id'));
  const access = await getMealEventAccess(c.env.DB, eventId, uid);
  if (!access || !access.canView) return c.json({ error: 'forbidden' }, 403);
  const status = String(access.event.status);
  if (status !== 'planning' && status !== 'voting') {
    return c.json({ error: 'meal_event_locked' }, 400);
  }

  const body = await c.req.json<{ dishId?: number | null; dishName?: string; note?: string }>();
  let dishId: number | null = body.dishId != null ? Number(body.dishId) : null;
  let dishName = (body.dishName ?? '').trim().slice(0, 40);
  if (dishId != null) {
    const d = await c.env.DB.prepare('SELECT id, name FROM dishes WHERE id = ? AND kitchen_id = ?')
      .bind(dishId, Number(access.event.kitchen_id))
      .first<{ id: number; name: string }>();
    if (!d) return c.json({ error: 'dish_not_in_kitchen' }, 400);
    dishName = d.name;
  }
  if (!dishName) return c.json({ error: 'dish_name_required' }, 400);

  const note = (body.note ?? '').trim().slice(0, 120);
  const suggesterName = access.participant?.display_name || c.get('userName') || '朋友';
  const now = nowIso();

  const ins = await c.env.DB.prepare(
    `INSERT INTO meal_candidate_dishes (event_id, dish_id, dish_name, suggested_by, suggested_by_name, note, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?)`,
  )
    .bind(eventId, dishId, dishName, uid, suggesterName, note, now)
    .run();
  const candId = Number(ins.meta.last_row_id);

  // Auto-transition planning -> voting and cast proposer's initial vote
  const stmts: D1PreparedStatement[] = [
    c.env.DB.prepare(
      `INSERT OR IGNORE INTO meal_votes (event_id, candidate_id, user_id, created_at) VALUES (?, ?, ?, ?)`,
    ).bind(eventId, candId, uid, now),
  ];
  if (status === 'planning') {
    stmts.push(
      c.env.DB.prepare("UPDATE meal_events SET status = 'voting' WHERE id = ? AND status = 'planning'").bind(eventId),
    );
  }
  await c.env.DB.batch(stmts);
  return c.json({
    candidate: {
      id: candId,
      event_id: eventId,
      dish_id: dishId,
      dish_name: dishName,
      suggested_by: uid,
      suggested_by_name: suggesterName,
      note,
      vote_count: 1,
      my_voted: true,
      created_at: now,
    },
  }, 201);
});

app.delete('/api/meal-events/:id/candidates/:candidateId', async (c) => {
  const uid = c.get('userId');
  const eventId = Number(c.req.param('id'));
  const candId = Number(c.req.param('candidateId'));
  const access = await getMealEventAccess(c.env.DB, eventId, uid);
  if (!access || !access.canView) return c.json({ error: 'forbidden' }, 403);
  if (!['planning', 'voting'].includes(String(access.event.status))) {
    return c.json({ error: 'meal_event_locked' }, 400);
  }

  const cand = await c.env.DB.prepare(
    'SELECT id, suggested_by FROM meal_candidate_dishes WHERE id = ? AND event_id = ?',
  )
    .bind(candId, eventId)
    .first<{ id: number; suggested_by: string }>();
  if (!cand) return c.json({ error: 'not_found' }, 404);
  if (!access.canManage && cand.suggested_by !== uid) return c.json({ error: 'forbidden' }, 403);

  await c.env.DB.prepare('DELETE FROM meal_candidate_dishes WHERE id = ?').bind(candId).run();
  return c.json({ ok: true });
});

app.post('/api/meal-events/:id/candidates/:candidateId/vote', async (c) => {
  const uid = c.get('userId');
  const eventId = Number(c.req.param('id'));
  const candId = Number(c.req.param('candidateId'));
  const access = await getMealEventAccess(c.env.DB, eventId, uid);
  if (!access || !access.canView) return c.json({ error: 'forbidden' }, 403);
  if (!['planning', 'voting'].includes(String(access.event.status))) {
    return c.json({ error: 'meal_event_locked' }, 400);
  }

  const cand = await c.env.DB.prepare(
    'SELECT id FROM meal_candidate_dishes WHERE id = ? AND event_id = ?',
  )
    .bind(candId, eventId)
    .first<{ id: number }>();
  if (!cand) return c.json({ error: 'not_found' }, 404);

  const existing = await c.env.DB.prepare(
    'SELECT id FROM meal_votes WHERE candidate_id = ? AND user_id = ?',
  )
    .bind(candId, uid)
    .first<{ id: number }>();

  let voted = false;
  if (existing) {
    await c.env.DB.prepare('DELETE FROM meal_votes WHERE id = ?').bind(existing.id).run();
    voted = false;
  } else {
    await c.env.DB.prepare(
      'INSERT INTO meal_votes (event_id, candidate_id, user_id, created_at) VALUES (?, ?, ?, ?)',
    )
      .bind(eventId, candId, uid, nowIso())
      .run();
    voted = true;
  }

  const cntRow = await c.env.DB.prepare('SELECT COUNT(*) AS cnt FROM meal_votes WHERE candidate_id = ?')
    .bind(candId)
    .first<{ cnt: number }>();
  return c.json({ voted, vote_count: Number(cntRow?.cnt ?? 0) });
});

// Host/chef confirms final meal menu & portions — atomically creates ONE linked order, reuses Phase 4 stock reservations & shopping list idempotently!
app.post('/api/meal-events/:id/confirm-menu', async (c) => {
  const uid = c.get('userId');
  const eventId = Number(c.req.param('id'));
  const access = await getMealEventAccess(c.env.DB, eventId, uid);
  if (!access) return c.json({ error: 'meal_event_not_found' }, 404);
  if (!access.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const prevStatus = String(access.event.status);
  if (prevStatus === 'confirming' || prevStatus === 'confirmed' || prevStatus === 'completed') {
    return c.json({ error: 'meal_event_already_confirmed' }, 409);
  }
  if (prevStatus !== 'planning' && prevStatus !== 'voting') {
    return c.json({ error: 'meal_event_locked' }, 400);
  }

  const body = await c.req.json<{
    items?: Array<{
      dishId?: number | null;
      dishName?: string;
      portions?: number;
      assignedToName?: string;
      note?: string;
    }>;
  }>();
  const rawItems = Array.isArray(body.items) ? body.items : [];
  const cleanItems = rawItems
    .map((it) => ({
      dishId: it.dishId != null ? Number(it.dishId) : null,
      dishName: String(it.dishName ?? '').trim().slice(0, 40),
      portions: Math.min(Math.max(Math.round(Number(it.portions ?? 1) || 1), 1), 20),
      assignedToName: String(it.assignedToName ?? '').trim().slice(0, 24),
      note: String(it.note ?? '').trim().slice(0, 100),
    }))
    .filter((it) => it.dishName.length > 0)
    .slice(0, 25);

  if (cleanItems.length === 0) {
    return c.json({ error: 'meal_menu_items_required' }, 400);
  }

  // Atomic claim so concurrent confirm-menu calls can NEVER create duplicate orders or double-reserve stock
  const claim = await c.env.DB.prepare(
    `UPDATE meal_events SET status = 'confirming' WHERE id = ? AND status IN ('planning', 'voting')`,
  )
    .bind(eventId)
    .run();
  if ((claim.meta.changes ?? 0) === 0) {
    return c.json({ error: 'meal_event_already_confirmed' }, 409);
  }

  const rollbackClaim = async () => {
    await c.env.DB.prepare(`UPDATE meal_events SET status = ? WHERE id = ? AND status = 'confirming'`)
      .bind(prevStatus, eventId)
      .run();
  };

  try {
    const kitchenId = Number(access.event.kitchen_id);
    const eventDate = String(access.event.event_date);
    const eventTime = String(access.event.event_time ?? '18:30');
    const inventoryMode = normalizeInventoryMode(
      access.event.kitchen_inventory_mode,
      Number(access.event.kitchen_link_ingredients ?? 1) !== 0,
    );
    const now = nowIso();

    // 1. Create the single linked order (enforced unique via idx_orders_meal_event)
    const ordRes = await c.env.DB.prepare(
      `INSERT INTO orders
         (kitchen_id, owner_id, diner_id, diner_name, status, note, order_date, meal_time_type, meal_time_start,
          acked_at, decided_at, meal_event_id, created_at)
       VALUES (?, ?, ?, ?, 'accepted', ?, ?, 'point', ?, ?, ?, ?, ?)`,
    )
      .bind(
        kitchenId,
        String(access.event.kitchen_owner_id),
        uid,
        `饭局·${String(access.event.title).slice(0, 16)}`,
        `多人饭局最终菜单（共 ${cleanItems.length} 道菜）`,
        eventDate,
        eventTime,
        now,
        now,
        eventId,
        now,
      )
      .run();
    const linkedOrderId = Number(ordRes.meta.last_row_id);

    const stmts: D1PreparedStatement[] = [];
    for (const it of cleanItems) {
      stmts.push(
        c.env.DB.prepare(
          `INSERT INTO meal_menu_items (event_id, dish_id, dish_name, portions, assigned_to_name, note, created_at)
           VALUES (?, ?, ?, ?, ?, ?, ?)`,
        ).bind(eventId, it.dishId, it.dishName, it.portions, it.assignedToName, it.note, now),
        c.env.DB.prepare(
          `INSERT INTO order_items (order_id, dish_id, dish_name, quantity) VALUES (?, ?, ?, ?)`,
        ).bind(linkedOrderId, it.dishId, it.dishName, it.portions),
      );
    }

    // 2. Reuse Phase 4 stock reservation & procurement logic (zero duplicate deduction!)
    let reservedCount = 0;
    let shoppingAdded = 0;
    if (inventoryMode !== 'light') {
      const wanted = new Map<number, number>();
      const dishNameById = new Map<number, string>();
      for (const it of cleanItems) {
        if (it.dishId != null) {
          wanted.set(it.dishId, (wanted.get(it.dishId) ?? 0) + it.portions);
          dishNameById.set(it.dishId, it.dishName);
        }
      }

      if (wanted.size > 0) {
        const recipes = await c.env.DB.prepare(
          'SELECT dish_id, ingredient_id, amount FROM dish_ingredients WHERE kitchen_id = ?',
        )
          .bind(kitchenId)
          .all<{ dish_id: number; ingredient_id: number; amount: number }>();
        const ings = await c.env.DB.prepare('SELECT * FROM ingredients WHERE kitchen_id = ?')
          .bind(kitchenId)
          .all<{
            id: number;
            name: string;
            unit: string;
            stock: number;
            stock_status: string;
            expires_at: string | null;
          }>();
        const ingById = new Map(ings.results.map((i) => [i.id, i]));
        const needed = new Map<number, { amount: number; dishes: Set<string> }>();
        for (const r of recipes.results) {
          const qty = wanted.get(r.dish_id) ?? 0;
          if (qty > 0 && r.amount > 0) {
            const cur = needed.get(r.ingredient_id) ?? { amount: 0, dishes: new Set<string>() };
            cur.amount = round1(cur.amount + r.amount * qty);
            const dn = dishNameById.get(r.dish_id);
            if (dn) cur.dishes.add(dn);
            needed.set(r.ingredient_id, cur);
          }
        }

        const today = todayBeijingDate();
        if (inventoryMode === 'smart') {
          for (const [ingId, entry] of needed.entries()) {
            const ing = ingById.get(ingId);
            if (!ing) continue;
            const st = normalizeStockStatus(ing.stock_status);
            const isExp = ing.expires_at != null && ing.expires_at.slice(0, 10) < today;
            if (st === 'out' || isExp) {
              stmts.push(
                c.env.DB.prepare(
                  `INSERT INTO shopping_list_items
                     (kitchen_id, ingredient_id, name, amount, unit, source_type, source_order_ids, note, checked, created_by, created_at, updated_at)
                   VALUES (?, ?, ?, NULL, ?, 'order', ?, ?, 0, ?, ?, ?)`,
                ).bind(
                  kitchenId,
                  ing.id,
                  ing.name,
                  ing.unit || '适量',
                  JSON.stringify([linkedOrderId]),
                  `饭局「${access.event.title}」备菜（${Array.from(entry.dishes).join('、')}）`,
                  uid,
                  now,
                  now,
                ),
              );
              shoppingAdded++;
            }
          }
        } else if (inventoryMode === 'exact') {
          // Reserve available stock in stock_reservations (consumed idempotently on event complete; released on cancel)
          const reservedMap = await getReservedStockMap(c.env.DB, kitchenId);
          for (const [ingId, entry] of needed.entries()) {
            const ing = ingById.get(ingId);
            if (!ing) continue;
            const alreadyRes = reservedMap.get(ingId) ?? 0;
            const isExp = ing.expires_at != null && ing.expires_at.slice(0, 10) < eventDate;
            const avail = isExp ? 0 : Math.max(0, round1(ing.stock - alreadyRes));
            const toReserve = round1(Math.min(avail, entry.amount));
            const shortfall = round1(Math.max(0, entry.amount - toReserve));
            if (toReserve > 0) {
              stmts.push(
                c.env.DB.prepare(
                  `INSERT INTO stock_reservations (kitchen_id, order_id, ingredient_id, amount, status, created_at, updated_at)
                   VALUES (?, ?, ?, ?, 'reserved', ?, ?)
                   ON CONFLICT(order_id, ingredient_id) DO UPDATE SET amount = excluded.amount, status = 'reserved', updated_at = excluded.updated_at`,
                ).bind(kitchenId, linkedOrderId, ing.id, toReserve, now, now),
              );
              reservedCount++;
            }
            if (shortfall > 0) {
              stmts.push(
                c.env.DB.prepare(
                  `INSERT INTO shopping_list_items
                     (kitchen_id, ingredient_id, name, amount, unit, source_type, source_order_ids, note, checked, created_by, created_at, updated_at)
                   VALUES (?, ?, ?, ?, ?, 'order', ?, ?, 0, ?, ?, ?)`,
                ).bind(
                  kitchenId,
                  ing.id,
                  ing.name,
                  shortfall,
                  ing.unit,
                  JSON.stringify([linkedOrderId]),
                  `饭局「${access.event.title}」采购（${Array.from(entry.dishes).join('、')}）`,
                  uid,
                  now,
                  now,
                ),
              );
              shoppingAdded++;
            }
          }
        }
      }
    }

    // 3. Finalize meal_events status and notify participants
    stmts.push(
      c.env.DB.prepare(
        `UPDATE meal_events SET status = 'confirmed', linked_order_id = ?, confirmed_at = ? WHERE id = ? AND status = 'confirming'`,
      ).bind(linkedOrderId, now, eventId),
    );
    const parts = await c.env.DB.prepare(
      `SELECT user_id FROM meal_participants WHERE event_id = ? AND user_id <> ? AND rsvp_status != 'declined'`,
    )
      .bind(eventId, uid)
      .all<{ user_id: string }>();
    for (const p of parts.results) {
      stmts.push(
        c.env.DB.prepare(
          `INSERT INTO notifications (user_id, kitchen_id, order_id, title, body, created_at)
           VALUES (?, ?, ?, ?, ?, ?)`,
        ).bind(
          p.user_id,
          kitchenId,
          linkedOrderId,
          `饭局「${access.event.title}」菜单已敲定！`,
          `共确认 ${cleanItems.length} 道菜，${eventDate} ${eventTime} 不见不散`,
          now,
        ),
      );
    }

    await c.env.DB.batch(stmts);
    const detail = await loadMealEventDetail(c.env.DB, eventId, uid);
    return c.json({
      ...detail!,
      linked_order_id: linkedOrderId,
      reserved_count: reservedCount,
      shopping_added: shoppingAdded,
    });
  } catch (err) {
    await rollbackClaim();
    throw err;
  }
});

// Complete meal event — idempotently consumes linked order's stock reservations once!
app.post('/api/meal-events/:id/complete', async (c) => {
  const uid = c.get('userId');
  const eventId = Number(c.req.param('id'));
  const access = await getMealEventAccess(c.env.DB, eventId, uid);
  if (!access) return c.json({ error: 'meal_event_not_found' }, 404);
  if (!access.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);
  if (access.event.status === 'completed') return c.json({ ok: true, consumed_reservations: 0 });
  if (access.event.status !== 'confirmed') return c.json({ error: 'meal_event_not_confirmed' }, 400);

  const now = nowIso();
  const linkedOrderId = access.event.linked_order_id != null ? Number(access.event.linked_order_id) : null;
  const stmts: D1PreparedStatement[] = [
    c.env.DB.prepare(
      `UPDATE meal_events SET status = 'completed', completed_at = ? WHERE id = ? AND status = 'confirmed'`,
    ).bind(now, eventId),
  ];

  let consumedCount = 0;
  if (linkedOrderId != null) {
    stmts.push(
      c.env.DB.prepare(`UPDATE orders SET status = 'done', done_at = ? WHERE id = ? AND status = 'accepted'`).bind(
        now,
        linkedOrderId,
      ),
    );
    const activeRes = await c.env.DB.prepare(
      `SELECT sr.id, sr.ingredient_id, sr.amount, i.stock, i.alert_threshold
       FROM stock_reservations sr
       JOIN ingredients i ON i.id = sr.ingredient_id
       WHERE sr.order_id = ? AND sr.status = 'reserved'`,
    )
      .bind(linkedOrderId)
      .all<{ id: number; ingredient_id: number; amount: number; stock: number; alert_threshold: number }>();

    for (const r of activeRes.results) {
      const deduct = round1(Math.min(Number(r.stock), Number(r.amount)));
      const nextStock = Math.max(0, round1(Number(r.stock) - deduct));
      const nextStatus = deriveStockStatusFromNumbers(nextStock, Number(r.alert_threshold ?? 0));
      stmts.push(
        c.env.DB.prepare(
          `UPDATE stock_reservations SET status = 'consumed', updated_at = ? WHERE id = ? AND status = 'reserved'`,
        ).bind(now, r.id),
      );
      if (deduct > 0) {
        stmts.push(
          c.env.DB.prepare('UPDATE ingredients SET stock = ?, stock_status = ? WHERE id = ?').bind(
            nextStock,
            nextStatus,
            r.ingredient_id,
          ),
          c.env.DB.prepare(
            `INSERT INTO stock_logs (kitchen_id, actor_id, order_id, ingredient_id, mode, change, balance, reason, created_at)
             VALUES (?, ?, ?, ?, 'order', ?, ?, ?, ?)`,
          ).bind(
            Number(access.event.kitchen_id),
            uid,
            linkedOrderId,
            r.ingredient_id,
            -deduct,
            nextStock,
            `饭局出餐核销（${access.event.title}）`,
            now,
          ),
        );
      }
      consumedCount++;
    }
  }

  await c.env.DB.batch(stmts);
  return c.json({ ok: true, consumed_reservations: consumedCount });
});

// Cancel meal event — releases any active stock reservations & cleans up single-event auto shopping items
app.post('/api/meal-events/:id/cancel', async (c) => {
  const uid = c.get('userId');
  const eventId = Number(c.req.param('id'));
  const access = await getMealEventAccess(c.env.DB, eventId, uid);
  if (!access) return c.json({ error: 'meal_event_not_found' }, 404);
  if (!access.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);
  if (access.event.status === 'cancelled') return c.json({ ok: true, released_reservations: 0 });
  if (access.event.status === 'completed') return c.json({ error: 'meal_event_locked' }, 400);

  const now = nowIso();
  const linkedOrderId = access.event.linked_order_id != null ? Number(access.event.linked_order_id) : null;
  let releasedCount = 0;

  const stmts: D1PreparedStatement[] = [
    c.env.DB.prepare(
      `UPDATE meal_events SET status = 'cancelled', cancelled_at = ? WHERE id = ?`,
    ).bind(now, eventId),
  ];

  if (linkedOrderId != null) {
    const cnt = await c.env.DB.prepare(
      `SELECT COUNT(*) AS cnt FROM stock_reservations WHERE order_id = ? AND status = 'reserved'`,
    )
      .bind(linkedOrderId)
      .first<{ cnt: number }>();
    releasedCount = Number(cnt?.cnt ?? 0);

    stmts.push(
      c.env.DB.prepare(
        `UPDATE orders SET status = 'cancelled', cancelled_at = ? WHERE id = ? AND status IN ('pending', 'accepted')`,
      ).bind(now, linkedOrderId),
      c.env.DB.prepare(
        `UPDATE stock_reservations SET status = 'released', updated_at = ? WHERE order_id = ? AND status = 'reserved'`,
      ).bind(now, linkedOrderId),
      c.env.DB.prepare(
        `DELETE FROM shopping_list_items
         WHERE kitchen_id = ? AND source_type = 'order' AND checked = 0 AND source_order_ids = ?`,
      ).bind(Number(access.event.kitchen_id), JSON.stringify([linkedOrderId])),
    );
  }

  await c.env.DB.batch(stmts);
  return c.json({ ok: true, released_reservations: releasedCount });
});

// Collaborative Potluck / Prep Tasks (no payments, no AA)
app.post('/api/meal-events/:id/tasks', async (c) => {
  const uid = c.get('userId');
  const eventId = Number(c.req.param('id'));
  const access = await getMealEventAccess(c.env.DB, eventId, uid);
  if (!access || !access.canView) return c.json({ error: 'forbidden' }, 403);
  if (access.event.status === 'cancelled' || access.event.status === 'completed') {
    return c.json({ error: 'meal_event_locked' }, 400);
  }

  const body = await c.req.json<{
    kind?: string;
    title?: string;
    detail?: string;
    claimImmediately?: boolean;
  }>();
  const kind = VALID_TASK_KINDS.has(String(body.kind ?? '').trim())
    ? String(body.kind).trim()
    : 'bring_dish';
  const title = (body.title ?? '').trim().slice(0, 60);
  if (!title) return c.json({ error: 'task_title_required' }, 400);
  const detail = (body.detail ?? '').trim().slice(0, 160);
  const claim = body.claimImmediately === true;
  const myName = access.participant?.display_name || c.get('userName') || '朋友';
  const now = nowIso();

  const ins = await c.env.DB.prepare(
    `INSERT INTO meal_tasks (event_id, kind, title, detail, assignee_id, assignee_name, status, created_by, created_at, updated_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
  )
    .bind(
      eventId,
      kind,
      title,
      detail,
      claim ? uid : null,
      claim ? myName : '',
      claim ? 'claimed' : 'open',
      uid,
      now,
      now,
    )
    .run();

  return c.json(
    {
      task: {
        id: Number(ins.meta.last_row_id),
        event_id: eventId,
        kind,
        title,
        detail,
        assignee_id: claim ? uid : null,
        assignee_name: claim ? myName : '',
        status: claim ? 'claimed' : 'open',
        created_by: uid,
      },
    },
    201,
  );
});

app.post('/api/meal-events/:id/tasks/:taskId/claim', async (c) => {
  const uid = c.get('userId');
  const eventId = Number(c.req.param('id'));
  const taskId = Number(c.req.param('taskId'));
  const access = await getMealEventAccess(c.env.DB, eventId, uid);
  if (!access || !access.canView) return c.json({ error: 'forbidden' }, 403);

  const task = await c.env.DB.prepare('SELECT * FROM meal_tasks WHERE id = ? AND event_id = ?')
    .bind(taskId, eventId)
    .first<{ id: number; assignee_id: string | null; status: string }>();
  if (!task) return c.json({ error: 'not_found' }, 404);

  const body = await c.req.json<{ unclaim?: boolean }>().catch(() => ({ unclaim: false }));
  const now = nowIso();
  if (body.unclaim) {
    if (task.assignee_id !== uid && !access.canManage) return c.json({ error: 'forbidden' }, 403);
    await c.env.DB.prepare(
      `UPDATE meal_tasks SET assignee_id = NULL, assignee_name = '', status = 'open', updated_at = ? WHERE id = ?`,
    )
      .bind(now, taskId)
      .run();
    return c.json({ ok: true, status: 'open', assignee_id: null, assignee_name: '' });
  }

  const myName = access.participant?.display_name || c.get('userName') || '朋友';
  await c.env.DB.prepare(
    `UPDATE meal_tasks SET assignee_id = ?, assignee_name = ?, status = 'claimed', updated_at = ? WHERE id = ?`,
  )
    .bind(uid, myName, now, taskId)
    .run();
  return c.json({ ok: true, status: 'claimed', assignee_id: uid, assignee_name: myName });
});

app.post('/api/meal-events/:id/tasks/:taskId/toggle-done', async (c) => {
  const uid = c.get('userId');
  const eventId = Number(c.req.param('id'));
  const taskId = Number(c.req.param('taskId'));
  const access = await getMealEventAccess(c.env.DB, eventId, uid);
  if (!access || !access.canView) return c.json({ error: 'forbidden' }, 403);

  const task = await c.env.DB.prepare('SELECT * FROM meal_tasks WHERE id = ? AND event_id = ?')
    .bind(taskId, eventId)
    .first<{ id: number; assignee_id: string | null; status: string }>();
  if (!task) return c.json({ error: 'not_found' }, 404);
  if (task.assignee_id && task.assignee_id !== uid && !access.canManage) {
    return c.json({ error: 'forbidden' }, 403);
  }

  const nextStatus = task.status === 'done' ? (task.assignee_id ? 'claimed' : 'open') : 'done';
  await c.env.DB.prepare('UPDATE meal_tasks SET status = ?, updated_at = ? WHERE id = ?')
    .bind(nextStatus, nowIso(), taskId)
    .run();
  return c.json({ ok: true, status: nextStatus });
});

app.delete('/api/meal-events/:id/tasks/:taskId', async (c) => {
  const uid = c.get('userId');
  const eventId = Number(c.req.param('id'));
  const taskId = Number(c.req.param('taskId'));
  const access = await getMealEventAccess(c.env.DB, eventId, uid);
  if (!access || !access.canView) return c.json({ error: 'forbidden' }, 403);

  const task = await c.env.DB.prepare('SELECT created_by FROM meal_tasks WHERE id = ? AND event_id = ?')
    .bind(taskId, eventId)
    .first<{ created_by: string }>();
  if (!task) return c.json({ error: 'not_found' }, 404);
  if (task.created_by !== uid && !access.canManage) return c.json({ error: 'forbidden' }, 403);

  await c.env.DB.prepare('DELETE FROM meal_tasks WHERE id = ?').bind(taskId).run();
  return c.json({ ok: true });
});

// ============================================================================
// Phase 7: Food Memoir & Dining Life Log (美食回忆录与生活记录)
// ============================================================================

const VALID_MEMORY_VISIBILITIES = new Set(['private', 'participants', 'friends']);

function normalizeMemoryVisibility(raw: unknown): 'private' | 'participants' | 'friends' {
  const s = String(raw ?? '').trim().toLowerCase();
  if (s === 'participants') return 'participants';
  if (s === 'friends') return 'friends';
  return 'private';
}

async function getMemoryAccess(
  db: D1Database,
  memory: { id: number; author_id: string; visibility: string },
  uid: string,
): Promise<{ canView: boolean; isAuthor: boolean; isParticipant: boolean; canContribute: boolean }> {
  if (memory.author_id === uid) {
    return { canView: true, isAuthor: true, isParticipant: true, canContribute: true };
  }
  if (await isBlockedBetween(db, uid, memory.author_id)) {
    return { canView: false, isAuthor: false, isParticipant: false, canContribute: false };
  }
  const vis = normalizeMemoryVisibility(memory.visibility);
  if (vis === 'private') {
    return { canView: false, isAuthor: false, isParticipant: false, canContribute: false };
  }
  const part = await db
    .prepare('SELECT id FROM memory_participants WHERE memory_id = ? AND user_id = ?')
    .bind(memory.id, uid)
    .first<{ id: number }>();
  const isParticipant = Boolean(part);
  if (vis === 'participants') {
    return {
      canView: isParticipant,
      isAuthor: false,
      isParticipant,
      canContribute: isParticipant,
    };
  }
  // vis === 'friends'
  const friend = isParticipant ? true : await areFriends(db, uid, memory.author_id);
  return {
    canView: friend,
    isAuthor: false,
    isParticipant,
    canContribute: friend,
  };
}

async function hydrateMemories(
  db: D1Database,
  rows: Record<string, unknown>[],
  uid: string,
) {
  if (rows.length === 0) return [];
  const memIds = rows.map((r) => Number(r.id));
  const ph = memIds.map(() => '?').join(',');

  const kitchenIds = Array.from(
    new Set(rows.map((r) => (r.kitchen_id != null ? Number(r.kitchen_id) : 0)).filter((id) => id > 0)),
  );
  const authorIds = Array.from(new Set(rows.map((r) => String(r.author_id ?? '')).filter(Boolean)));

  const [kitchenRows, authorRows, dishRows, partRows, photoRows, noteRows] = await Promise.all([
    kitchenIds.length > 0
      ? db
          .prepare(`SELECT id, name FROM kitchens WHERE id IN (${kitchenIds.map(() => '?').join(',')})`)
          .bind(...kitchenIds)
          .all<{ id: number; name: string }>()
      : Promise.resolve({ results: [] as { id: number; name: string }[] }),
    authorIds.length > 0
      ? db
          .prepare(`SELECT id, display_name FROM users WHERE id IN (${authorIds.map(() => '?').join(',')})`)
          .bind(...authorIds)
          .all<{ id: string; display_name: string }>()
      : Promise.resolve({ results: [] as { id: string; display_name: string }[] }),
    db
      .prepare(`SELECT * FROM memory_dishes WHERE memory_id IN (${ph}) ORDER BY id ASC`)
      .bind(...memIds)
      .all<Record<string, unknown>>(),
    db
      .prepare(`SELECT * FROM memory_participants WHERE memory_id IN (${ph}) ORDER BY id ASC`)
      .bind(...memIds)
      .all<Record<string, unknown>>(),
    db
      .prepare(`SELECT * FROM memory_photos WHERE memory_id IN (${ph}) ORDER BY created_at ASC, id ASC`)
      .bind(...memIds)
      .all<Record<string, unknown>>(),
    db
      .prepare(`SELECT * FROM memory_notes WHERE memory_id IN (${ph}) ORDER BY created_at ASC, id ASC`)
      .bind(...memIds)
      .all<Record<string, unknown>>(),
  ]);

  const kitchenNameMap = new Map(kitchenRows.results.map((k) => [Number(k.id), k.name]));
  const authorNameMap = new Map(authorRows.results.map((u) => [u.id, u.display_name || '朋友']));

  const dishesByMem = new Map<number, Record<string, unknown>[]>();
  for (const d of dishRows.results) {
    const mid = Number(d.memory_id);
    const arr = dishesByMem.get(mid) ?? [];
    arr.push({
      id: Number(d.id),
      memory_id: mid,
      dish_id: d.dish_id != null ? Number(d.dish_id) : null,
      dish_name: String(d.dish_name ?? ''),
      rating: d.rating != null ? Number(d.rating) : null,
      note: String(d.note ?? ''),
    });
    dishesByMem.set(mid, arr);
  }

  const partsByMem = new Map<number, Record<string, unknown>[]>();
  for (const p of partRows.results) {
    const mid = Number(p.memory_id);
    const arr = partsByMem.get(mid) ?? [];
    arr.push({
      id: Number(p.id),
      memory_id: mid,
      user_id: p.user_id != null ? String(p.user_id) : null,
      display_name: String(p.display_name ?? '朋友'),
      role: String(p.role ?? 'diner'),
    });
    partsByMem.set(mid, arr);
  }

  const photosByMem = new Map<number, Record<string, unknown>[]>();
  for (const phRow of photoRows.results) {
    const mid = Number(phRow.memory_id);
    const arr = photosByMem.get(mid) ?? [];
    arr.push({
      id: Number(phRow.id),
      memory_id: mid,
      uploader_id: String(phRow.uploader_id ?? ''),
      uploader_name: String(phRow.uploader_name ?? '朋友'),
      image_path: String(phRow.image_path ?? ''),
      caption: String(phRow.caption ?? ''),
      dish_id: phRow.dish_id != null ? Number(phRow.dish_id) : null,
      created_at: String(phRow.created_at ?? nowIso()),
    });
    photosByMem.set(mid, arr);
  }

  const notesByMem = new Map<number, Record<string, unknown>[]>();
  for (const n of noteRows.results) {
    const mid = Number(n.memory_id);
    const arr = notesByMem.get(mid) ?? [];
    arr.push({
      id: Number(n.id),
      memory_id: mid,
      author_id: String(n.author_id ?? ''),
      author_name: String(n.author_name ?? '朋友'),
      content: String(n.content ?? ''),
      created_at: String(n.created_at ?? nowIso()),
    });
    notesByMem.set(mid, arr);
  }

  return rows.map((r) => {
    const mid = Number(r.id);
    const authorId = String(r.author_id ?? '');
    const kid = r.kitchen_id != null ? Number(r.kitchen_id) : null;
    const isAuthor = authorId === uid;
    return {
      id: mid,
      author_id: authorId,
      author_name: authorNameMap.get(authorId) ?? '朋友',
      kitchen_id: kid,
      kitchen_name: kid != null ? kitchenNameMap.get(kid) ?? '' : '',
      order_id: r.order_id != null ? Number(r.order_id) : null,
      meal_event_id: r.meal_event_id != null ? Number(r.meal_event_id) : null,
      title: String(r.title ?? ''),
      story: String(r.story ?? ''),
      mood: String(r.mood ?? ''),
      memory_date: String(r.memory_date ?? ''),
      visibility: normalizeMemoryVisibility(r.visibility),
      is_author: isAuthor,
      can_contribute: true,
      dishes: dishesByMem.get(mid) ?? [],
      participants: partsByMem.get(mid) ?? [],
      photos: photosByMem.get(mid) ?? [],
      notes: notesByMem.get(mid) ?? [],
      created_at: String(r.created_at ?? nowIso()),
      updated_at: String(r.updated_at ?? nowIso()),
    };
  });
}

async function getAcceptedFriendIds(db: D1Database, uid: string): Promise<string[]> {
  const rows = await db
    .prepare(
      `SELECT CASE WHEN user_low = ? THEN user_high ELSE user_low END AS friend_id
       FROM friendships
       WHERE status = 'accepted' AND (user_low = ? OR user_high = ?)`,
    )
    .bind(uid, uid, uid)
    .all<{ friend_id: string }>();
  return rows.results.map((r) => String(r.friend_id));
}

async function fetchVisibleMemoryRows(
  db: D1Database,
  uid: string,
  opts?: {
    kitchenId?: number;
    dishId?: number;
    participantId?: string;
    month?: string;
    year?: string;
    scope?: string;
    ownOrParticipatingOnly?: boolean;
  },
) {
  const friendIds = opts?.ownOrParticipatingOnly ? [] : await getAcceptedFriendIds(db, uid);
  const friendList = friendIds.filter((f) => f !== uid);
  let sql = `
    SELECT DISTINCT m.*
    FROM meal_memories m
    LEFT JOIN memory_participants mp ON mp.memory_id = m.id
    WHERE (
      m.author_id = ?
      OR (mp.user_id = ? AND m.visibility IN ('participants', 'friends'))
  `;
  const params: unknown[] = [uid, uid];
  if (friendList.length > 0 && opts?.scope !== 'mine') {
    sql += ` OR (m.visibility = 'friends' AND m.author_id IN (${friendList.map(() => '?').join(',')}))`;
    params.push(...friendList);
  }
  sql += ')';

  if (opts?.scope === 'mine') {
    sql += ' AND m.author_id = ?';
    params.push(uid);
  } else if (opts?.scope === 'shared') {
    sql += ' AND m.author_id <> ?';
    params.push(uid);
  }
  if (opts?.kitchenId && Number.isFinite(opts.kitchenId)) {
    sql += ' AND m.kitchen_id = ?';
    params.push(opts.kitchenId);
  }
  if (opts?.dishId && Number.isFinite(opts.dishId)) {
    sql += ' AND EXISTS (SELECT 1 FROM memory_dishes md WHERE md.memory_id = m.id AND md.dish_id = ?)';
    params.push(opts.dishId);
  }
  if (opts?.participantId) {
    sql += ' AND EXISTS (SELECT 1 FROM memory_participants mp2 WHERE mp2.memory_id = m.id AND mp2.user_id = ?)';
    params.push(opts.participantId);
  }
  if (opts?.month && /^\d{4}-\d{2}$/.test(opts.month)) {
    sql += ' AND m.memory_date LIKE ?';
    params.push(`${opts.month}%`);
  } else if (opts?.year && /^\d{4}$/.test(opts.year)) {
    sql += ' AND m.memory_date LIKE ?';
    params.push(`${opts.year}%`);
  }

  sql += ' ORDER BY m.memory_date DESC, m.created_at DESC LIMIT 120';
  const raw = await db.prepare(sql).bind(...params).all<Record<string, unknown>>();

  const visible: Record<string, unknown>[] = [];
  for (const row of raw.results) {
    const access = await getMemoryAccess(
      db,
      {
        id: Number(row.id),
        author_id: String(row.author_id ?? ''),
        visibility: String(row.visibility ?? 'private'),
      },
      uid,
    );
    if (access.canView) visible.push(row);
  }
  return visible;
}

app.get('/api/memories', async (c) => {
  const uid = c.get('userId');
  const kitchenId = c.req.query('kitchenId') ? Number(c.req.query('kitchenId')) : undefined;
  const dishId = c.req.query('dishId') ? Number(c.req.query('dishId')) : undefined;
  const participantId = c.req.query('participantId')?.trim() || undefined;
  const month = c.req.query('month')?.trim() || undefined;
  const year = c.req.query('year')?.trim() || undefined;
  const scope = c.req.query('scope')?.trim() || 'all';

  const rows = await fetchVisibleMemoryRows(c.env.DB, uid, {
    kitchenId,
    dishId,
    participantId,
    month,
    year,
    scope,
  });
  const memories = await hydrateMemories(c.env.DB, rows, uid);
  return c.json({ memories });
});

app.get('/api/memories/summary', async (c) => {
  const uid = c.get('userId');
  const today = todayBeijingDate();
  const rawYear = c.req.query('year')?.trim() || today.slice(0, 4);
  const year = /^\d{4}$/.test(rawYear) ? rawYear : today.slice(0, 4);
  const rawMonth = c.req.query('month')?.trim() || '';
  const monthNum = /^(0[1-9]|1[0-2])$/.test(rawMonth) ? rawMonth : '';
  const monthFilter = monthNum ? `${year}-${monthNum}` : undefined;

  // Summary reflects memories authored by or participated in by the user (real personal dining log)
  const rows = await fetchVisibleMemoryRows(c.env.DB, uid, {
    year,
    month: monthFilter,
    ownOrParticipatingOnly: true,
  });
  const memories = await hydrateMemories(c.env.DB, rows, uid);

  const dishCounts = new Map<string, { dish_id: number | null; dish_name: string; count: number }>();
  const companionCounts = new Map<string, { user_id: string | null; display_name: string; count: number }>();
  const moodCounts = new Map<string, number>();
  const kitchenCounts = new Map<number, { kitchen_id: number; kitchen_name: string; count: number }>();
  const activeDaysSet = new Set<string>();
  let totalPhotos = 0;
  let totalNotes = 0;

  for (const m of memories) {
    if (m.memory_date) activeDaysSet.add(m.memory_date);
    totalPhotos += m.photos.length;
    totalNotes += m.notes.length;
    if (m.mood) {
      moodCounts.set(m.mood, (moodCounts.get(m.mood) ?? 0) + 1);
    }
    if (m.kitchen_id != null && m.kitchen_name) {
      const prev = kitchenCounts.get(m.kitchen_id) ?? {
        kitchen_id: m.kitchen_id,
        kitchen_name: m.kitchen_name,
        count: 0,
      };
      prev.count += 1;
      kitchenCounts.set(m.kitchen_id, prev);
    }
    for (const d of m.dishes) {
      const name = String(d.dish_name ?? '').trim();
      if (!name) continue;
      const key = d.dish_id != null ? `id:${d.dish_id}` : `name:${name}`;
      const prev = dishCounts.get(key) ?? {
        dish_id: d.dish_id != null ? Number(d.dish_id) : null,
        dish_name: name,
        count: 0,
      };
      prev.count += 1;
      dishCounts.set(key, prev);
    }
    for (const p of m.participants) {
      const pUid = p.user_id ? String(p.user_id) : null;
      if (pUid === uid) continue;
      const name = String(p.display_name ?? '').trim();
      if (!name) continue;
      const key = pUid ? `u:${pUid}` : `n:${name}`;
      const prev = companionCounts.get(key) ?? { user_id: pUid, display_name: name, count: 0 };
      prev.count += 1;
      companionCounts.set(key, prev);
    }
  }

  const topDishes = Array.from(dishCounts.values())
    .sort((a, b) => b.count - a.count || a.dish_name.localeCompare(b.dish_name))
    .slice(0, 6);
  const topCompanions = Array.from(companionCounts.values())
    .sort((a, b) => b.count - a.count || a.display_name.localeCompare(b.display_name))
    .slice(0, 6);
  const topMoods = Array.from(moodCounts.entries())
    .map(([mood, count]) => ({ mood, count }))
    .sort((a, b) => b.count - a.count)
    .slice(0, 5);
  const kitchenBreakdown = Array.from(kitchenCounts.values()).sort((a, b) => b.count - a.count);
  const activeDays = Array.from(activeDaysSet).sort();

  const periodLabel = monthNum ? `${year}年${Number(monthNum)}月` : `${year}年度`;
  return c.json({
    summary: {
      year,
      month: monthNum || null,
      period_label: periodLabel,
      total_meals: memories.length,
      total_photos: totalPhotos,
      total_notes: totalNotes,
      unique_dishes_count: dishCounts.size,
      top_dishes: topDishes,
      top_companions: topCompanions,
      top_moods: topMoods,
      kitchen_breakdown: kitchenBreakdown,
      active_days: activeDays,
    },
  });
});

app.post('/api/memories', async (c) => {
  const uid = c.get('userId');
  const myName = c.get('userName') || '我';
  const body = await c.req.json<{
    title?: string;
    story?: string;
    mood?: string;
    memoryDate?: string;
    kitchenId?: number | null;
    visibility?: string;
    dishes?: { dishId?: number | null; dishName?: string; rating?: number | null; note?: string }[];
    participants?: { userId?: string | null; displayName?: string; role?: string }[];
    photoPaths?: string[];
  }>();

  const title = (body.title ?? '').trim().slice(0, 80);
  if (!title) return c.json({ error: 'memory_title_required' }, 400);
  const story = (body.story ?? '').trim().slice(0, 1200);
  const mood = (body.mood ?? '').trim().slice(0, 24);
  const rawDate = (body.memoryDate ?? '').trim();
  const memoryDate = /^\d{4}-\d{2}-\d{2}$/.test(rawDate) ? rawDate : todayBeijingDate();
  const visibility = normalizeMemoryVisibility(body.visibility); // defaults to 'private'
  const kitchenId = body.kitchenId != null && Number(body.kitchenId) > 0 ? Number(body.kitchenId) : null;

  if (kitchenId != null) {
    const canSee = await canViewKitchen(c.env, kitchenId, uid);
    if (!canSee) return c.json({ error: 'forbidden' }, 403);
  }

  const photoPaths = (body.photoPaths ?? []).map((p) => String(p ?? '').trim()).filter(Boolean).slice(0, 9);
  for (const p of photoPaths) {
    if (!p.startsWith(`${uid}/`)) {
      return c.json({ error: 'invalid_image_path' }, 403);
    }
  }

  const now = nowIso();
  const ins = await c.env.DB.prepare(
    `INSERT INTO meal_memories (author_id, kitchen_id, title, story, mood, memory_date, visibility, created_at, updated_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)`,
  )
    .bind(uid, kitchenId, title, story, mood, memoryDate, visibility, now, now)
    .run();
  const memId = Number(ins.meta.last_row_id);

  const stmts: D1PreparedStatement[] = [];
  // Always include author in participants
  stmts.push(
    c.env.DB.prepare(
      `INSERT OR IGNORE INTO memory_participants (memory_id, user_id, display_name, role)
       VALUES (?, ?, ?, 'host')`,
    ).bind(memId, uid, myName),
  );

  for (const p of (body.participants ?? []).slice(0, 20)) {
    const pUid = p.userId ? String(p.userId).trim() : null;
    if (pUid === uid) continue;
    const pName = (p.displayName ?? '').trim().slice(0, 40);
    if (!pName && !pUid) continue;
    stmts.push(
      c.env.DB.prepare(
        `INSERT OR IGNORE INTO memory_participants (memory_id, user_id, display_name, role)
         VALUES (?, ?, ?, ?)`,
      ).bind(memId, pUid, pName || '朋友', p.role === 'host' ? 'host' : 'diner'),
    );
  }

  for (const d of (body.dishes ?? []).slice(0, 30)) {
    const dName = (d.dishName ?? '').trim().slice(0, 80);
    if (!dName) continue;
    const dId = d.dishId != null && Number(d.dishId) > 0 ? Number(d.dishId) : null;
    const rating = d.rating != null && Number(d.rating) >= 1 && Number(d.rating) <= 5 ? Number(d.rating) : null;
    stmts.push(
      c.env.DB.prepare(
        `INSERT INTO memory_dishes (memory_id, dish_id, dish_name, rating, note)
         VALUES (?, ?, ?, ?, ?)`,
      ).bind(memId, dId, dName, rating, (d.note ?? '').trim().slice(0, 200)),
    );
  }

  for (const p of photoPaths) {
    stmts.push(
      c.env.DB.prepare(
        `INSERT INTO memory_photos (memory_id, uploader_id, uploader_name, image_path, caption, created_at)
         VALUES (?, ?, ?, ?, '', ?)`,
      ).bind(memId, uid, myName, p, now),
    );
  }

  if (stmts.length > 0) await c.env.DB.batch(stmts);
  const row = await c.env.DB.prepare('SELECT * FROM meal_memories WHERE id = ?')
    .bind(memId)
    .first<Record<string, unknown>>();
  const [hydrated] = await hydrateMemories(c.env.DB, [row!], uid);
  return c.json({ memory: hydrated }, 201);
});

app.post('/api/memories/from-order/:orderId', async (c) => {
  const uid = c.get('userId');
  const myName = c.get('userName') || '我';
  const orderId = Number(c.req.param('orderId'));
  const order = await c.env.DB.prepare('SELECT * FROM orders WHERE id = ?')
    .bind(orderId)
    .first<{
      id: number;
      kitchen_id: number;
      owner_id: string;
      diner_id: string;
      diner_name: string;
      status: string;
      order_date: string;
      note: string;
    }>();
  if (!order) return c.json({ error: 'order_not_found' }, 404);

  const isDiner = order.diner_id === uid;
  const m = await getMembership(c.env.DB, order.kitchen_id, uid);
  if (!isDiner && !m?.canManage) return c.json({ error: 'forbidden' }, 403);

  const existing = await c.env.DB.prepare('SELECT * FROM meal_memories WHERE order_id = ?')
    .bind(orderId)
    .first<Record<string, unknown>>();
  if (existing) {
    const access = await getMemoryAccess(
      c.env.DB,
      {
        id: Number(existing.id),
        author_id: String(existing.author_id ?? ''),
        visibility: String(existing.visibility ?? 'private'),
      },
      uid,
    );
    if (!access.canView) return c.json({ error: 'memory_already_exists_private' }, 409);
    const [hydrated] = await hydrateMemories(c.env.DB, [existing], uid);
    return c.json({ memory: hydrated, already_exists: true });
  }

  const body = await c.req
    .json<{ title?: string; story?: string; mood?: string; visibility?: string }>()
    .catch(() => ({} as { title?: string; story?: string; mood?: string; visibility?: string }));

  const kitchen = await c.env.DB.prepare('SELECT name, owner_id FROM kitchens WHERE id = ?')
    .bind(order.kitchen_id)
    .first<{ name: string; owner_id: string }>();
  const ownerUser = kitchen
    ? await c.env.DB.prepare('SELECT display_name FROM users WHERE id = ?')
        .bind(kitchen.owner_id)
        .first<{ display_name: string }>()
    : null;
  const items = await c.env.DB.prepare('SELECT dish_id, dish_name FROM order_items WHERE order_id = ?')
    .bind(orderId)
    .all<{ dish_id: number | null; dish_name: string }>();

  const title =
    (body.title ?? '').trim().slice(0, 80) ||
    `${kitchen?.name ?? '私房小馆'}的一顿饭`;
  const story = (body.story ?? '').trim().slice(0, 1200) || order.note || '';
  const mood = (body.mood ?? '').trim().slice(0, 24) || '暖胃';
  const visibility = normalizeMemoryVisibility(body.visibility); // defaults to 'private'
  const memoryDate = /^\d{4}-\d{2}-\d{2}$/.test(order.order_date) ? order.order_date : todayBeijingDate();
  const now = nowIso();

  let memId = 0;
  try {
    const ins = await c.env.DB.prepare(
      `INSERT INTO meal_memories (author_id, kitchen_id, order_id, title, story, mood, memory_date, visibility, created_at, updated_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    )
      .bind(uid, order.kitchen_id, orderId, title, story, mood, memoryDate, visibility, now, now)
      .run();
    memId = Number(ins.meta.last_row_id);
  } catch {
    // Handle race on UNIQUE(order_id)
    const raced = await c.env.DB.prepare('SELECT * FROM meal_memories WHERE order_id = ?')
      .bind(orderId)
      .first<Record<string, unknown>>();
    if (raced) {
      const [hydrated] = await hydrateMemories(c.env.DB, [raced], uid);
      return c.json({ memory: hydrated, already_exists: true });
    }
    throw new Error('memory_create_failed');
  }

  const stmts: D1PreparedStatement[] = [
    c.env.DB.prepare(
      `INSERT OR IGNORE INTO memory_participants (memory_id, user_id, display_name, role)
       VALUES (?, ?, ?, 'host')`,
    ).bind(memId, uid, myName),
  ];
  if (kitchen && kitchen.owner_id !== uid) {
    stmts.push(
      c.env.DB.prepare(
        `INSERT OR IGNORE INTO memory_participants (memory_id, user_id, display_name, role)
         VALUES (?, ?, ?, 'host')`,
      ).bind(memId, kitchen.owner_id, ownerUser?.display_name || '主厨'),
    );
  }
  if (order.diner_id && order.diner_id !== uid && !order.diner_id.startsWith('guest:')) {
    stmts.push(
      c.env.DB.prepare(
        `INSERT OR IGNORE INTO memory_participants (memory_id, user_id, display_name, role)
         VALUES (?, ?, ?, 'diner')`,
      ).bind(memId, order.diner_id, order.diner_name || '食客'),
    );
  } else if (order.diner_id.startsWith('guest:') && order.diner_name) {
    stmts.push(
      c.env.DB.prepare(
        `INSERT INTO memory_participants (memory_id, user_id, display_name, role)
         VALUES (?, NULL, ?, 'diner')`,
      ).bind(memId, order.diner_name),
    );
  }
  for (const it of items.results) {
    stmts.push(
      c.env.DB.prepare(
        `INSERT INTO memory_dishes (memory_id, dish_id, dish_name, note)
         VALUES (?, ?, ?, '')`,
      ).bind(memId, it.dish_id ?? null, it.dish_name),
    );
  }
  await c.env.DB.batch(stmts);

  const row = await c.env.DB.prepare('SELECT * FROM meal_memories WHERE id = ?')
    .bind(memId)
    .first<Record<string, unknown>>();
  const [hydrated] = await hydrateMemories(c.env.DB, [row!], uid);
  return c.json({ memory: hydrated, already_exists: false }, 201);
});

app.post('/api/memories/from-meal-event/:eventId', async (c) => {
  const uid = c.get('userId');
  const myName = c.get('userName') || '我';
  const eventId = Number(c.req.param('eventId'));
  const access = await getMealEventAccess(c.env.DB, eventId, uid);
  if (!access || !access.canView) return c.json({ error: 'forbidden' }, 403);

  const existing = await c.env.DB.prepare('SELECT * FROM meal_memories WHERE meal_event_id = ?')
    .bind(eventId)
    .first<Record<string, unknown>>();
  if (existing) {
    const mAccess = await getMemoryAccess(
      c.env.DB,
      {
        id: Number(existing.id),
        author_id: String(existing.author_id ?? ''),
        visibility: String(existing.visibility ?? 'private'),
      },
      uid,
    );
    if (!mAccess.canView) return c.json({ error: 'memory_already_exists_private' }, 409);
    const [hydrated] = await hydrateMemories(c.env.DB, [existing], uid);
    return c.json({ memory: hydrated, already_exists: true });
  }

  const body = await c.req
    .json<{ title?: string; story?: string; mood?: string; visibility?: string }>()
    .catch(() => ({} as { title?: string; story?: string; mood?: string; visibility?: string }));

  const ev = access.event;
  const title = (body.title ?? '').trim().slice(0, 80) || String(ev.title ?? '好友小聚');
  const story = (body.story ?? '').trim().slice(0, 1200) || String(ev.description ?? '');
  const mood = (body.mood ?? '').trim().slice(0, 24) || '欢聚';
  const visibility = normalizeMemoryVisibility(body.visibility); // defaults to 'private'
  const rawEvDate = String(ev.event_date ?? '');
  const memoryDate = /^\d{4}-\d{2}-\d{2}$/.test(rawEvDate) ? rawEvDate : todayBeijingDate();
  const now = nowIso();

  let memId = 0;
  try {
    const ins = await c.env.DB.prepare(
      `INSERT INTO meal_memories (author_id, kitchen_id, meal_event_id, title, story, mood, memory_date, visibility, created_at, updated_at)
       VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
    )
      .bind(uid, Number(ev.kitchen_id), eventId, title, story, mood, memoryDate, visibility, now, now)
      .run();
    memId = Number(ins.meta.last_row_id);
  } catch {
    const raced = await c.env.DB.prepare('SELECT * FROM meal_memories WHERE meal_event_id = ?')
      .bind(eventId)
      .first<Record<string, unknown>>();
    if (raced) {
      const [hydrated] = await hydrateMemories(c.env.DB, [raced], uid);
      return c.json({ memory: hydrated, already_exists: true });
    }
    throw new Error('memory_create_failed');
  }

  const [menuItems, candidates, participants] = await Promise.all([
    c.env.DB.prepare('SELECT dish_id, dish_name, note FROM meal_menu_items WHERE event_id = ? ORDER BY id ASC')
      .bind(eventId)
      .all<{ dish_id: number | null; dish_name: string; note: string }>(),
    c.env.DB.prepare('SELECT dish_id, dish_name, note FROM meal_candidate_dishes WHERE event_id = ? ORDER BY id ASC')
      .bind(eventId)
      .all<{ dish_id: number | null; dish_name: string; note: string }>(),
    c.env.DB.prepare(
      `SELECT user_id, display_name, role FROM meal_participants WHERE event_id = ? AND rsvp_status <> 'declined'`,
    )
      .bind(eventId)
      .all<{ user_id: string; display_name: string; role: string }>(),
  ]);

  const dishSource = menuItems.results.length > 0 ? menuItems.results : candidates.results;
  const stmts: D1PreparedStatement[] = [
    c.env.DB.prepare(
      `INSERT OR IGNORE INTO memory_participants (memory_id, user_id, display_name, role)
       VALUES (?, ?, ?, 'host')`,
    ).bind(memId, uid, myName),
  ];
  for (const p of participants.results) {
    stmts.push(
      c.env.DB.prepare(
        `INSERT OR IGNORE INTO memory_participants (memory_id, user_id, display_name, role)
         VALUES (?, ?, ?, ?)`,
      ).bind(memId, p.user_id, p.display_name || '朋友', p.role === 'host' ? 'host' : 'diner'),
    );
  }
  for (const d of dishSource) {
    stmts.push(
      c.env.DB.prepare(
        `INSERT INTO memory_dishes (memory_id, dish_id, dish_name, note)
         VALUES (?, ?, ?, ?)`,
      ).bind(memId, d.dish_id ?? null, d.dish_name, d.note || ''),
    );
  }
  await c.env.DB.batch(stmts);

  const row = await c.env.DB.prepare('SELECT * FROM meal_memories WHERE id = ?')
    .bind(memId)
    .first<Record<string, unknown>>();
  const [hydrated] = await hydrateMemories(c.env.DB, [row!], uid);
  return c.json({ memory: hydrated, already_exists: false }, 201);
});

app.get('/api/memories/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const row = await c.env.DB.prepare('SELECT * FROM meal_memories WHERE id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  if (!row) return c.json({ error: 'memory_not_found' }, 404);
  const access = await getMemoryAccess(
    c.env.DB,
    {
      id,
      author_id: String(row.author_id ?? ''),
      visibility: String(row.visibility ?? 'private'),
    },
    uid,
  );
  if (!access.canView) return c.json({ error: 'forbidden' }, 403);
  const [hydrated] = await hydrateMemories(c.env.DB, [row], uid);
  return c.json({ memory: { ...hydrated, can_contribute: access.canContribute } });
});

app.patch('/api/memories/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const row = await c.env.DB.prepare('SELECT * FROM meal_memories WHERE id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  if (!row) return c.json({ error: 'memory_not_found' }, 404);
  if (String(row.author_id) !== uid) return c.json({ error: 'forbidden' }, 403);

  const body = await c.req.json<{
    title?: string;
    story?: string;
    mood?: string;
    memoryDate?: string;
    visibility?: string;
  }>();

  const title = body.title !== undefined ? body.title.trim().slice(0, 80) : String(row.title ?? '');
  if (!title) return c.json({ error: 'memory_title_required' }, 400);
  const story = body.story !== undefined ? body.story.trim().slice(0, 1200) : String(row.story ?? '');
  const mood = body.mood !== undefined ? body.mood.trim().slice(0, 24) : String(row.mood ?? '');
  const memoryDate =
    body.memoryDate !== undefined && /^\d{4}-\d{2}-\d{2}$/.test(body.memoryDate.trim())
      ? body.memoryDate.trim()
      : String(row.memory_date ?? todayBeijingDate());
  const visibility =
    body.visibility !== undefined
      ? VALID_MEMORY_VISIBILITIES.has(body.visibility.trim().toLowerCase())
        ? normalizeMemoryVisibility(body.visibility)
        : normalizeMemoryVisibility(row.visibility)
      : normalizeMemoryVisibility(row.visibility);

  await c.env.DB.prepare(
    `UPDATE meal_memories SET title = ?, story = ?, mood = ?, memory_date = ?, visibility = ?, updated_at = ? WHERE id = ?`,
  )
    .bind(title, story, mood, memoryDate, visibility, nowIso(), id)
    .run();

  const updated = await c.env.DB.prepare('SELECT * FROM meal_memories WHERE id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  const [hydrated] = await hydrateMemories(c.env.DB, [updated!], uid);
  return c.json({ memory: hydrated });
});

app.delete('/api/memories/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const row = await c.env.DB.prepare('SELECT author_id FROM meal_memories WHERE id = ?')
    .bind(id)
    .first<{ author_id: string }>();
  if (!row) return c.json({ error: 'memory_not_found' }, 404);
  if (row.author_id !== uid) return c.json({ error: 'forbidden' }, 403);

  await c.env.DB.prepare('PRAGMA foreign_keys = ON').run();
  await c.env.DB.prepare('DELETE FROM meal_memories WHERE id = ?').bind(id).run();
  return c.json({ ok: true });
});

app.post('/api/memories/:id/photos', async (c) => {
  const uid = c.get('userId');
  const myName = c.get('userName') || '朋友';
  const id = Number(c.req.param('id'));
  const row = await c.env.DB.prepare('SELECT id, author_id, visibility FROM meal_memories WHERE id = ?')
    .bind(id)
    .first<{ id: number; author_id: string; visibility: string }>();
  if (!row) return c.json({ error: 'memory_not_found' }, 404);

  const access = await getMemoryAccess(c.env.DB, row, uid);
  if (!access.canContribute) return c.json({ error: 'forbidden' }, 403);

  const body = await c.req.json<{ imagePath?: string; caption?: string; dishId?: number | null }>();
  const imagePath = (body.imagePath ?? '').trim();
  if (!imagePath || !imagePath.startsWith(`${uid}/`)) {
    return c.json({ error: 'invalid_image_path' }, 403);
  }
  const caption = (body.caption ?? '').trim().slice(0, 140);
  const dishId = body.dishId != null && Number(body.dishId) > 0 ? Number(body.dishId) : null;
  const now = nowIso();

  const ins = await c.env.DB.prepare(
    `INSERT INTO memory_photos (memory_id, uploader_id, uploader_name, image_path, caption, dish_id, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?)`,
  )
    .bind(id, uid, myName, imagePath, caption, dishId, now)
    .run();

  return c.json(
    {
      photo: {
        id: Number(ins.meta.last_row_id),
        memory_id: id,
        uploader_id: uid,
        uploader_name: myName,
        image_path: imagePath,
        caption,
        dish_id: dishId,
        created_at: now,
      },
    },
    201,
  );
});

app.delete('/api/memories/:id/photos/:photoId', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const photoId = Number(c.req.param('photoId'));
  const mem = await c.env.DB.prepare('SELECT author_id FROM meal_memories WHERE id = ?')
    .bind(id)
    .first<{ author_id: string }>();
  if (!mem) return c.json({ error: 'memory_not_found' }, 404);
  const photo = await c.env.DB.prepare('SELECT uploader_id FROM memory_photos WHERE id = ? AND memory_id = ?')
    .bind(photoId, id)
    .first<{ uploader_id: string }>();
  if (!photo) return c.json({ error: 'not_found' }, 404);
  if (photo.uploader_id !== uid && mem.author_id !== uid) return c.json({ error: 'forbidden' }, 403);

  await c.env.DB.prepare('DELETE FROM memory_photos WHERE id = ?').bind(photoId).run();
  return c.json({ ok: true });
});

app.post('/api/memories/:id/notes', async (c) => {
  const uid = c.get('userId');
  const myName = c.get('userName') || '朋友';
  const id = Number(c.req.param('id'));
  const row = await c.env.DB.prepare('SELECT id, author_id, visibility FROM meal_memories WHERE id = ?')
    .bind(id)
    .first<{ id: number; author_id: string; visibility: string }>();
  if (!row) return c.json({ error: 'memory_not_found' }, 404);

  const access = await getMemoryAccess(c.env.DB, row, uid);
  if (!access.canContribute) return c.json({ error: 'forbidden' }, 403);

  const body = await c.req.json<{ content?: string }>();
  const content = (body.content ?? '').trim().slice(0, 400);
  if (!content) return c.json({ error: 'note_content_required' }, 400);
  const now = nowIso();

  const ins = await c.env.DB.prepare(
    `INSERT INTO memory_notes (memory_id, author_id, author_name, content, created_at)
     VALUES (?, ?, ?, ?, ?)`,
  )
    .bind(id, uid, myName, content, now)
    .run();

  return c.json(
    {
      note: {
        id: Number(ins.meta.last_row_id),
        memory_id: id,
        author_id: uid,
        author_name: myName,
        content,
        created_at: now,
      },
    },
    201,
  );
});

app.delete('/api/memories/:id/notes/:noteId', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const noteId = Number(c.req.param('noteId'));
  const mem = await c.env.DB.prepare('SELECT author_id FROM meal_memories WHERE id = ?')
    .bind(id)
    .first<{ author_id: string }>();
  if (!mem) return c.json({ error: 'memory_not_found' }, 404);
  const note = await c.env.DB.prepare('SELECT author_id FROM memory_notes WHERE id = ? AND memory_id = ?')
    .bind(noteId, id)
    .first<{ author_id: string }>();
  if (!note) return c.json({ error: 'not_found' }, 404);
  if (note.author_id !== uid && mem.author_id !== uid) return c.json({ error: 'forbidden' }, 403);

  await c.env.DB.prepare('DELETE FROM memory_notes WHERE id = ?').bind(noteId).run();
  return c.json({ ok: true });
});

app.get('/api/dishes/:id/story', async (c) => {
  const uid = c.get('userId');
  const dishId = Number(c.req.param('id'));
  const dish = await c.env.DB.prepare('SELECT id, kitchen_id, name, story, image_paths FROM dishes WHERE id = ?')
    .bind(dishId)
    .first<{ id: number; kitchen_id: number; name: string; story: string; image_paths: string }>();
  if (!dish) return c.json({ error: 'not_found' }, 404);
  if (!(await canViewKitchen(c.env, dish.kitchen_id, uid))) {
    return c.json({ error: 'forbidden' }, 403);
  }

  // Real order stats (completed orders containing this dish)
  const [orderStat, ratingStat, visibleMemRows] = await Promise.all([
    c.env.DB.prepare(
      `SELECT COUNT(DISTINCT o.id) AS cooked_count, MAX(o.order_date) AS last_cooked_date
       FROM orders o
       JOIN order_items oi ON oi.order_id = o.id
       WHERE oi.dish_id = ? AND o.status = 'done'`,
    )
      .bind(dishId)
      .first<{ cooked_count: number; last_cooked_date: string | null }>(),
    c.env.DB.prepare(
      `SELECT COUNT(*) AS rating_count, AVG(score) AS avg_score
       FROM dish_ratings WHERE dish_id = ?`,
    )
      .bind(dishId)
      .first<{ rating_count: number; avg_score: number | null }>(),
    fetchVisibleMemoryRows(c.env.DB, uid, { dishId }),
  ]);

  const memories = await hydrateMemories(c.env.DB, visibleMemRows, uid);
  const photoPaths: string[] = [];
  const history = memories.map((m) => {
    const matchedDish = m.dishes.find((d) => Number(d.dish_id) === dishId);
    const dishPhotos = m.photos
      .filter((p) => p.dish_id == null || Number(p.dish_id) === dishId)
      .map((p) => String(p.image_path));
    for (const p of dishPhotos) {
      if (!photoPaths.includes(p)) photoPaths.push(p);
    }
    return {
      memory_id: m.id,
      title: m.title,
      memory_date: m.memory_date,
      mood: m.mood,
      story: m.story,
      dish_note: String(matchedDish?.note ?? ''),
      dish_rating: matchedDish?.rating != null ? Number(matchedDish.rating) : null,
      participant_names: m.participants.map((p) => String(p.display_name)),
      photo_paths: dishPhotos,
      visibility: m.visibility,
    };
  });

  const lastDateFromMem = memories.length > 0 ? memories[0].memory_date : null;
  const lastOrderDate = orderStat?.last_cooked_date ?? null;
  const lastCookedDate =
    lastDateFromMem && lastOrderDate
      ? lastDateFromMem > lastOrderDate
        ? lastDateFromMem
        : lastOrderDate
      : lastDateFromMem ?? lastOrderDate;

  return c.json({
    dish_story: {
      dish_id: dishId,
      dish_name: dish.name,
      story: String(dish.story ?? ''),
      cooked_order_count: Number(orderStat?.cooked_count ?? 0),
      memory_count: memories.length,
      avg_rating: ratingStat?.avg_score != null ? Number(Number(ratingStat.avg_score).toFixed(1)) : 0,
      rating_count: Number(ratingStat?.rating_count ?? 0),
      last_cooked_date: lastCookedDate,
      photo_paths: photoPaths.slice(0, 12),
      history,
    },
  });
});

app.patch('/api/dishes/:id/story', async (c) => {
  const uid = c.get('userId');
  const dishId = Number(c.req.param('id'));
  const dish = await c.env.DB.prepare('SELECT kitchen_id FROM dishes WHERE id = ?')
    .bind(dishId)
    .first<{ kitchen_id: number }>();
  if (!dish) return c.json({ error: 'not_found' }, 404);
  const m = await getMembership(c.env.DB, dish.kitchen_id, uid);
  if (!m?.canManage) return c.json({ error: 'not_kitchen_manager' }, 403);

  const body = await c.req.json<{ story?: string }>();
  const story = (body.story ?? '').trim().slice(0, 1000);
  await c.env.DB.prepare('UPDATE dishes SET story = ?, updated_at = ? WHERE id = ?')
    .bind(story, nowIso(), dishId)
    .run();
  return c.json({ ok: true, story });
});

// ============================================================================
// Phase 8: Theme Engine, Server-Side Entitlements & Privacy-Safe Telemetry
// ============================================================================

app.get('/api/themes', async (c) => {
  const uid = c.get('userId');
  const ent = await getUserEntitlement(c.env.DB, uid, resolveAiConfig(c.env).dailyQuota);
  return c.json({
    is_plus: ent.isPlus,
    themes: THEME_CATALOG.map((t) => ({
      ...t,
      unlocked: t.tier === 'free' || ent.isPlus,
    })),
  });
});

app.get('/api/entitlements/me', async (c) => {
  const uid = c.get('userId');
  const ent = await getUserEntitlement(c.env.DB, uid, resolveAiConfig(c.env).dailyQuota);
  return c.json({
    entitlement: {
      plan: ent.plan,
      is_plus: ent.isPlus,
      status: ent.status,
      provider: ent.provider,
      expires_at: ent.expiresAt,
      ai_daily_quota: ent.aiDailyQuota,
      unlocked_theme_ids: ent.unlockedThemeIds,
      features: {
        plus_themes: ent.features.plusThemes,
        expanded_ai_quota: ent.features.expandedAiQuota,
        custom_share_card_styles: ent.features.customShareCardStyles,
        core_features_always_free: ent.features.coreFeaturesAlwaysFree,
      },
    },
    products: PLUS_PRODUCTS,
    billing_sandbox_enabled: String(c.env.ALLOW_SANDBOX_BILLING) === 'true',
  });
});

app.post('/api/entitlements/verify-receipt', async (c) => {
  const uid = c.get('userId');
  const body = await c.req.json<{
    platform?: string;
    productId?: string;
    transactionId?: string;
    receiptData?: string;
  }>();

  const platform = (body.platform ?? '').trim().toLowerCase();
  const productId = (body.productId ?? '').trim();
  const transactionId = (body.transactionId ?? '').trim().slice(0, 120);

  const product = PLUS_PRODUCT_BY_ID.get(productId);
  if (!product) return c.json({ error: 'invalid_product_id' }, 400);
  if (!transactionId) return c.json({ error: 'transaction_id_required' }, 400);

  const sandboxAllowed = String(c.env.ALLOW_SANDBOX_BILLING) === 'true';
  if (!(platform === 'sandbox_dev' && sandboxAllowed)) {
    // Fail closed in production until official Apple StoreKit / Google Play / WeChat Pay server credentials are verified
    return c.json(
      {
        error: 'billing_provider_not_configured',
        message: 'App Store / 微信支付正式票据验签尚未配置，暂不扣费',
      },
      503,
    );
  }

  // Idempotent receipt verification: prevent transaction replay across accounts
  const existingTx = await c.env.DB.prepare(
    'SELECT user_id, product_id, expires_at FROM purchase_receipts WHERE transaction_id = ?',
  )
    .bind(transactionId)
    .first<{ user_id: string; product_id: string; expires_at: string | null }>();
  if (existingTx) {
    if (existingTx.user_id !== uid) {
      return c.json({ error: 'transaction_already_claimed' }, 409);
    }
    const ent = await getUserEntitlement(c.env.DB, uid, resolveAiConfig(c.env).dailyQuota);
    return c.json({
      ok: true,
      already_verified: true,
      entitlement: {
        plan: ent.plan,
        is_plus: ent.isPlus,
        status: ent.status,
        provider: ent.provider,
        expires_at: ent.expiresAt,
        ai_daily_quota: ent.aiDailyQuota,
        unlocked_theme_ids: ent.unlockedThemeIds,
      },
    });
  }

  const now = nowIso();
  const expiresAt = new Date(Date.now() + product.duration_days * 86400 * 1000).toISOString();

  await c.env.DB.batch([
    c.env.DB.prepare(
      `INSERT INTO purchase_receipts (user_id, platform, product_id, transaction_id, status, expires_at, created_at)
       VALUES (?, ?, ?, ?, 'verified', ?, ?)`,
    ).bind(uid, 'sandbox_dev', product.product_id, transactionId, expiresAt, now),
    c.env.DB.prepare(
      `INSERT INTO user_entitlements (user_id, plan, status, provider, external_subscription_id, expires_at, created_at, updated_at)
       VALUES (?, ?, 'active', 'sandbox_dev', ?, ?, ?, ?)
       ON CONFLICT(user_id) DO UPDATE SET
         plan = excluded.plan,
         status = 'active',
         provider = excluded.provider,
         external_subscription_id = excluded.external_subscription_id,
         expires_at = excluded.expires_at,
         updated_at = excluded.updated_at`,
    ).bind(uid, product.plan, transactionId, expiresAt, now, now),
  ]);

  const ent = await getUserEntitlement(c.env.DB, uid, resolveAiConfig(c.env).dailyQuota);
  return c.json({
    ok: true,
    already_verified: false,
    entitlement: {
      plan: ent.plan,
      is_plus: ent.isPlus,
      status: ent.status,
      provider: ent.provider,
      expires_at: ent.expiresAt,
      ai_daily_quota: ent.aiDailyQuota,
      unlocked_theme_ids: ent.unlockedThemeIds,
    },
  });
});

app.post('/api/entitlements/restore', async (c) => {
  const uid = c.get('userId');
  const now = nowIso();
  const latestValid = await c.env.DB.prepare(
    `SELECT product_id, platform, transaction_id, expires_at
     FROM purchase_receipts
     WHERE user_id = ? AND status = 'verified' AND (expires_at IS NULL OR expires_at > ?)
     ORDER BY expires_at DESC LIMIT 1`,
  )
    .bind(uid, now)
    .first<{ product_id: string; platform: string; transaction_id: string; expires_at: string | null }>();

  let restored = false;
  if (latestValid) {
    const product = PLUS_PRODUCT_BY_ID.get(latestValid.product_id);
    if (product) {
      await c.env.DB.prepare(
        `INSERT INTO user_entitlements (user_id, plan, status, provider, external_subscription_id, expires_at, created_at, updated_at)
         VALUES (?, ?, 'active', ?, ?, ?, ?, ?)
         ON CONFLICT(user_id) DO UPDATE SET
           plan = excluded.plan,
           status = 'active',
           provider = excluded.provider,
           external_subscription_id = excluded.external_subscription_id,
           expires_at = excluded.expires_at,
           updated_at = excluded.updated_at`,
      )
        .bind(uid, product.plan, latestValid.platform, latestValid.transaction_id, latestValid.expires_at, now, now)
        .run();
      restored = true;
    }
  }

  const ent = await getUserEntitlement(c.env.DB, uid, resolveAiConfig(c.env).dailyQuota);
  return c.json({
    restored,
    entitlement: {
      plan: ent.plan,
      is_plus: ent.isPlus,
      status: ent.status,
      provider: ent.provider,
      expires_at: ent.expiresAt,
      ai_daily_quota: ent.aiDailyQuota,
      unlocked_theme_ids: ent.unlockedThemeIds,
    },
  });
});

app.post('/api/analytics/events', async (c) => {
  const uid = c.get('userId');
  const allowed = await checkRateLimit(c.env.DB, `analytics:${uid}`, 60, 60);
  if (!allowed) return c.json({ error: 'rate_limited' }, 429);

  const body = await c.req.json<{
    eventName?: string;
    properties?: Record<string, unknown>;
    platform?: string;
    appVersion?: string;
    events?: {
      eventName?: string;
      properties?: Record<string, unknown>;
      platform?: string;
      appVersion?: string;
    }[];
  }>();

  const rawList = Array.isArray(body.events) && body.events.length > 0
    ? body.events.slice(0, 20)
    : [{ eventName: body.eventName, properties: body.properties, platform: body.platform, appVersion: body.appVersion }];

  const userHash = await hashAnalyticsUserId(uid, c.env.JWT_SECRET);
  const now = nowIso();
  const stmts: D1PreparedStatement[] = [];
  let accepted = 0;

  for (const item of rawList) {
    const name = String(item.eventName ?? '').trim();
    if (!ALLOWED_ANALYTICS_EVENTS.has(name)) {
      if (rawList.length === 1) {
        return c.json({ error: 'invalid_event_name' }, 400);
      }
      continue;
    }
    const safeProps = sanitizeAnalyticsProperties(item.properties);
    const plat = ['ios', 'android', 'wechat', 'web'].includes(String(item.platform ?? '').toLowerCase())
      ? String(item.platform).toLowerCase()
      : 'unknown';
    const ver = String(item.appVersion ?? '').trim().slice(0, 20);
    stmts.push(
      c.env.DB.prepare(
        `INSERT INTO analytics_events (user_id_hash, event_name, properties_json, platform, app_version, created_at)
         VALUES (?, ?, ?, ?, ?, ?)`,
      ).bind(userHash, name, JSON.stringify(safeProps), plat, ver, now),
    );
    accepted += 1;
  }

  if (stmts.length > 0) await c.env.DB.batch(stmts);
  return c.json({ ok: true, accepted }, 201);
});

app.get('/api/analytics/funnel', async (c) => {
  const uid = c.get('userId');
  const userHash = await hashAnalyticsUserId(uid, c.env.JWT_SECRET);
  const since = new Date(Date.now() - 30 * 86400 * 1000).toISOString();
  const rows = await c.env.DB.prepare(
    `SELECT event_name, COUNT(*) AS cnt
     FROM analytics_events
     WHERE user_id_hash = ? AND created_at >= ?
     GROUP BY event_name`,
  )
    .bind(userHash, since)
    .all<{ event_name: string; cnt: number }>();

  const counts: Record<string, number> = {};
  for (const r of rows.results) {
    counts[r.event_name] = Number(r.cnt ?? 0);
  }
  return c.json({ window_days: 30, events: counts });
});

app.onError((err, c) => {
  console.error(JSON.stringify({ message: 'unhandled error', error: err.message, path: c.req.path }));
  return c.json({ error: 'internal_error' }, 500);
});

export default {
  fetch: app.fetch,
} satisfies ExportedHandler<AppEnv>;
