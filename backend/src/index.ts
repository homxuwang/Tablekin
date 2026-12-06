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

type AppVariables = {
  userId: string;
  userEmail: string;
  userName: string;
};

const app = new Hono<{ Bindings: Env; Variables: AppVariables }>();

app.use('*', cors());

function isPublicEnabled(env: Env): boolean {
  return String(env.ENABLE_PUBLIC_KITCHENS) === 'true';
}

function nowIso(): string {
  return new Date().toISOString();
}

function todayIsoDate(): string {
  const d = new Date();
  const m = String(d.getUTCMonth() + 1).padStart(2, '0');
  const day = String(d.getUTCDate()).padStart(2, '0');
  return `${d.getUTCFullYear()}-${m}-${day}`;
}

function round1(n: number): number {
  return Math.round(n * 10) / 10;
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

function mapKitchenRow(row: Record<string, unknown>) {
  return {
    id: Number(row.id),
    owner_id: String(row.owner_id ?? ''),
    name: String(row.name ?? ''),
    description: String(row.description ?? ''),
    cover_path: row.cover_path ? String(row.cover_path) : null,
    is_public: Number(row.is_public ?? 0) !== 0,
    link_ingredients: Number(row.link_ingredients ?? 1) !== 0,
    created_at: String(row.created_at ?? nowIso()),
    member_id: row.member_id != null ? Number(row.member_id) : null,
    role: row.role != null ? String(row.role) : null,
    my_nickname: row.my_nickname != null ? String(row.my_nickname) : null,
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

function mapDishRow(row: Record<string, unknown>) {
  const paths = parseJsonArray(row.image_paths);
  const single = row.image_path ? String(row.image_path) : null;
  if (paths.length === 0 && single) paths.push(single);
  return {
    id: Number(row.id),
    kitchen_id: Number(row.kitchen_id),
    category_id: row.category_id != null ? Number(row.category_id) : null,
    name: String(row.name ?? ''),
    description: String(row.description ?? ''),
    recipe: String(row.recipe ?? ''),
    image_path: paths[0] ?? null,
    image_paths: paths,
    tags: parseJsonArray(row.tags),
    is_public: Number(row.is_public ?? 1) !== 0,
    is_recipe_public: Number(row.is_recipe_public ?? 1) !== 0,
    is_available: Number(row.is_available ?? 1) !== 0,
    sort_order: Number(row.sort_order ?? 0),
    created_at: row.created_at ? String(row.created_at) : null,
    updated_at: row.updated_at ? String(row.updated_at) : null,
  };
}

function mapIngredientRow(row: Record<string, unknown>) {
  return {
    id: Number(row.id),
    kitchen_id: Number(row.kitchen_id),
    name: String(row.name ?? ''),
    unit: String(row.unit ?? '份'),
    stock: Number(row.stock ?? 0),
    alert_threshold: Number(row.alert_threshold ?? 0),
    expires_at: row.expires_at ? String(row.expires_at) : null,
    sort_order: Number(row.sort_order ?? 0),
  };
}

async function getMembership(db: D1Database, kitchenId: number, userId: string) {
  return db
    .prepare('SELECT id, role, nickname FROM kitchen_members WHERE kitchen_id = ? AND user_id = ?')
    .bind(kitchenId, userId)
    .first<{ id: number; role: string; nickname: string }>();
}

async function canViewKitchen(env: Env, kitchenId: number, userId: string): Promise<boolean> {
  const m = await getMembership(env.DB, kitchenId, userId);
  if (m) return true;
  if (!isPublicEnabled(env)) return false;
  const k = await env.DB.prepare('SELECT is_public FROM kitchens WHERE id = ?')
    .bind(kitchenId)
    .first<{ is_public: number }>();
  return k != null && k.is_public !== 0;
}

async function issueAuthResponse(
  env: Env,
  user: { id: string; email: string | null; display_name: string },
) {
  const email = user.email ?? '';
  const displayName = user.display_name || (email ? email.split('@')[0] : '朋友');
  const token = await signJwt({ sub: user.id, email, name: displayName }, env.JWT_SECRET);
  return {
    token,
    user: { id: user.id, email, displayName },
  };
}

// ---------- Public Health & Config ----------

app.get('/health', (c) => c.json({ ok: true, time: nowIso() }));

app.get('/config', (c) =>
  c.json({
    enablePublicKitchens: isPublicEnabled(c.env),
  }),
);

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
    'INSERT INTO users (id, email, password_hash, display_name, created_at) VALUES (?, ?, ?, ?, ?)',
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
    'SELECT id, email, password_hash, display_name FROM users WHERE email = ?',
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

  let claims: { sub: string; email?: string };
  try {
    claims = await verifyAppleIdentityToken(idToken, c.env.APPLE_BUNDLE_ID || '');
  } catch (e) {
    console.error(JSON.stringify({ message: 'apple auth failed', error: String(e) }));
    return c.json({ error: 'apple_token_invalid' }, 401);
  }

  let user = await c.env.DB.prepare('SELECT id, email, display_name FROM users WHERE apple_sub = ?')
    .bind(claims.sub)
    .first<{ id: string; email: string | null; display_name: string }>();

  const email = (claims.email ?? body.email ?? '').trim().toLowerCase() || null;
  if (!user && email) {
    user = await c.env.DB.prepare('SELECT id, email, display_name FROM users WHERE email = ?')
      .bind(email)
      .first<{ id: string; email: string | null; display_name: string }>();
    if (user) {
      await c.env.DB.prepare('UPDATE users SET apple_sub = ? WHERE id = ?')
        .bind(claims.sub, user.id)
        .run();
    }
  }

  if (!user) {
    const id = crypto.randomUUID();
    const displayName = (body.displayName ?? '').trim() || (email ? email.split('@')[0] : '苹果用户');
    await c.env.DB.prepare(
      'INSERT INTO users (id, email, display_name, apple_sub, created_at) VALUES (?, ?, ?, ?, ?)',
    )
      .bind(id, email, displayName, claims.sub, nowIso())
      .run();
    user = { id, email, display_name: displayName };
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

  let claims: { sub: string; email?: string; name?: string };
  try {
    claims = await verifyGoogleIdentityToken(idToken, c.env.GOOGLE_CLIENT_IDS || '');
  } catch (e) {
    console.error(JSON.stringify({ message: 'google auth failed', error: String(e) }));
    return c.json({ error: 'google_token_invalid' }, 401);
  }

  let user = await c.env.DB.prepare('SELECT id, email, display_name FROM users WHERE google_sub = ?')
    .bind(claims.sub)
    .first<{ id: string; email: string | null; display_name: string }>();

  const email = (claims.email ?? body.email ?? '').trim().toLowerCase() || null;
  if (!user && email) {
    user = await c.env.DB.prepare('SELECT id, email, display_name FROM users WHERE email = ?')
      .bind(email)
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
      (body.displayName ?? claims.name ?? '').trim() || (email ? email.split('@')[0] : 'Google 用户');
    await c.env.DB.prepare(
      'INSERT INTO users (id, email, display_name, google_sub, created_at) VALUES (?, ?, ?, ?, ?)',
    )
      .bind(id, email, displayName, claims.sub, nowIso())
      .run();
    user = { id, email, display_name: displayName };
  }

  return c.json(await issueAuthResponse(c.env, user));
});

// ---------- Auth Middleware for Protected Routes ----------

app.use('/api/*', async (c, next) => {
  const auth = c.req.header('Authorization') ?? '';
  const token = auth.startsWith('Bearer ') ? auth.slice(7).trim() : '';
  if (!token) return c.json({ error: 'not_signed_in' }, 401);
  const payload = await verifyJwt(token, c.env.JWT_SECRET);
  if (!payload) return c.json({ error: 'session_expired' }, 401);
  c.set('userId', payload.sub);
  c.set('userEmail', payload.email);
  c.set('userName', payload.name);
  await next();
});

app.get('/api/auth/me', async (c) => {
  const uid = c.get('userId');
  const row = await c.env.DB.prepare('SELECT id, email, display_name FROM users WHERE id = ?')
    .bind(uid)
    .first<{ id: string; email: string | null; display_name: string }>();
  if (!row) return c.json({ error: 'not_signed_in' }, 401);
  return c.json({
    user: { id: row.id, email: row.email ?? '', displayName: row.display_name },
  });
});

// App Store Guideline 5.1.1(v): self-service account & associated data deletion
app.delete('/api/auth/account', async (c) => {
  const uid = c.get('userId');

  // Collect owned R2 image keys to delete
  const coverRows = await c.env.DB.prepare(
    'SELECT cover_path FROM kitchens WHERE owner_id = ? AND cover_path IS NOT NULL',
  )
    .bind(uid)
    .all<{ cover_path: string }>();
  const dishRows = await c.env.DB.prepare(
    'SELECT image_paths FROM dishes WHERE owner_id = ?',
  )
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
    c.executionCtx.waitUntil(
      Promise.allSettled(keysToDelete.map((k) => c.env.IMAGES.delete(k))),
    );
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
    // Friends-only mode: strictly limit to kitchens the user belongs to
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

  const placeholders = ids.map(() => '?').join(',');
  const rows = await c.env.DB.prepare(
    `SELECT d.kitchen_id, COUNT(*) AS cnt
     FROM dishes d
     LEFT JOIN kitchen_members m ON m.kitchen_id = d.kitchen_id AND m.user_id = ?
     WHERE d.kitchen_id IN (${placeholders})
       AND d.is_available = 1
       AND (d.is_public = 1 OR m.id IS NOT NULL)
     GROUP BY d.kitchen_id`,
  )
    .bind(uid, ...ids)
    .all<{ kitchen_id: number; cnt: number }>();

  const counts: Record<string, number> = {};
  for (const id of ids) counts[String(id)] = 0;
  for (const r of rows.results) counts[String(r.kitchen_id)] = Number(r.cnt);
  return c.json({ counts });
});

app.get('/api/kitchens/badges', async (c) => {
  const rawIds = (c.req.query('kitchenIds') ?? '')
    .split(',')
    .map((s) => Number(s.trim()))
    .filter(Number.isFinite);
  if (rawIds.length === 0) return c.json({ badges: {} });

  const placeholders = rawIds.map(() => '?').join(',');
  const pendingRows = await c.env.DB.prepare(
    `SELECT kitchen_id, COUNT(*) AS cnt FROM orders
     WHERE kitchen_id IN (${placeholders}) AND status = 'pending'
     GROUP BY kitchen_id`,
  )
    .bind(...rawIds)
    .all<{ kitchen_id: number; cnt: number }>();

  const alertRows = await c.env.DB.prepare(
    `SELECT kitchen_id, COUNT(*) AS cnt FROM shortage_alerts
     WHERE kitchen_id IN (${placeholders}) AND is_read = 0
     GROUP BY kitchen_id`,
  )
    .bind(...rawIds)
    .all<{ kitchen_id: number; cnt: number }>();

  const badges: Record<string, { pending: number; alerts: number }> = {};
  for (const id of rawIds) badges[String(id)] = { pending: 0, alerts: 0 };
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

app.post('/api/kitchens', async (c) => {
  const uid = c.get('userId');
  const body = await c.req.json<{
    name?: string;
    description?: string;
    coverPath?: string | null;
    isPublic?: boolean;
    linkIngredients?: boolean;
    nickname?: string;
  }>();
  const name = (body.name ?? '').trim();
  if (!name) return c.json({ error: 'kitchen_name_required' }, 400);

  const isPublic = isPublicEnabled(c.env) ? (body.isPublic ?? false) : false;
  const linkIngredients = body.linkIngredients ?? true;
  const now = nowIso();
  const nick = (body.nickname ?? '').trim() || c.get('userName') || '主厨';

  const insertRes = await c.env.DB.prepare(
    `INSERT INTO kitchens (owner_id, name, description, cover_path, is_public, link_ingredients, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?)`,
  )
    .bind(
      uid,
      name,
      (body.description ?? '').trim(),
      body.coverPath && body.coverPath.trim() ? body.coverPath.trim() : null,
      isPublic ? 1 : 0,
      linkIngredients ? 1 : 0,
      now,
    )
    .run();
  const kitchenId = Number(insertRes.meta.last_row_id);

  await c.env.DB.batch([
    c.env.DB.prepare(
      `INSERT INTO kitchen_members (kitchen_id, user_id, role, nickname, created_at)
       VALUES (?, ?, 'owner', ?, ?)`,
    ).bind(kitchenId, uid, nick, now),
    c.env.DB.prepare(
      `INSERT INTO kitchen_invites (kitchen_id, invite_code, created_at)
       VALUES (?, ?, ?)`,
    ).bind(kitchenId, generateInviteCode(), now),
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
  }>();

  const name = (body.name ?? String(existing.name)).trim();
  const description = (body.description ?? String(existing.description ?? '')).trim();
  const isPublic = isPublicEnabled(c.env)
    ? body.isPublic != null
      ? body.isPublic
      : Number(existing.is_public) !== 0
    : Number(existing.is_public) !== 0;
  const linkIngredients =
    body.linkIngredients != null
      ? body.linkIngredients
      : Number(existing.link_ingredients ?? 1) !== 0;
  let coverPath = existing.cover_path ? String(existing.cover_path) : null;
  if (body.clearCover) {
    coverPath = null;
  } else if (body.coverPath !== undefined) {
    coverPath = body.coverPath && body.coverPath.trim() ? body.coverPath.trim() : null;
  }

  await c.env.DB.prepare(
    `UPDATE kitchens SET name = ?, description = ?, is_public = ?, link_ingredients = ?, cover_path = ?
     WHERE id = ?`,
  )
    .bind(name, description, isPublic ? 1 : 0, linkIngredients ? 1 : 0, coverPath, id)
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

// ---------- Invites & Members ----------

app.get('/api/kitchens/:id/invite', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  if (!(await getMembership(c.env.DB, id, uid))) return c.json({ error: 'forbidden' }, 403);

  let inv = await c.env.DB.prepare('SELECT * FROM kitchen_invites WHERE kitchen_id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  if (!inv) {
    const code = generateInviteCode();
    const now = nowIso();
    await c.env.DB.prepare(
      'INSERT INTO kitchen_invites (kitchen_id, invite_code, created_at) VALUES (?, ?, ?)',
    )
      .bind(id, code, now)
      .run();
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
  if (!k || k.owner_id !== uid) return c.json({ error: 'forbidden' }, 403);

  const code = generateInviteCode();
  const now = nowIso();
  await c.env.DB.prepare(
    `INSERT INTO kitchen_invites (kitchen_id, invite_code, created_at, rotated_at)
     VALUES (?, ?, ?, ?)
     ON CONFLICT(kitchen_id) DO UPDATE SET invite_code = excluded.invite_code, rotated_at = excluded.rotated_at`,
  )
    .bind(id, code, now, now)
    .run();
  const inv = await c.env.DB.prepare('SELECT * FROM kitchen_invites WHERE kitchen_id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  return c.json({ invite: inv });
});

app.post('/api/kitchens/join', async (c) => {
  const uid = c.get('userId');
  const body = await c.req.json<{ code?: string; nickname?: string }>();
  const code = (body.code ?? '').trim().toUpperCase();
  if (!code) return c.json({ error: 'invite_code_not_found' }, 404);

  const inv = await c.env.DB.prepare(
    'SELECT kitchen_id FROM kitchen_invites WHERE UPPER(invite_code) = ?',
  )
    .bind(code)
    .first<{ kitchen_id: number }>();
  if (!inv) return c.json({ error: 'invite_code_not_found' }, 404);

  const nick = (body.nickname ?? '').trim() || c.get('userName') || '家人';
  await c.env.DB.prepare(
    `INSERT INTO kitchen_members (kitchen_id, user_id, role, nickname, created_at)
     VALUES (?, ?, 'member', ?, ?)
     ON CONFLICT(kitchen_id, user_id) DO UPDATE SET nickname = excluded.nickname`,
  )
    .bind(inv.kitchen_id, uid, nick, nowIso())
    .run();

  const row = await c.env.DB.prepare(
    `SELECT k.*, m.id AS member_id, m.role AS role, m.nickname AS my_nickname
     FROM kitchens k
     LEFT JOIN kitchen_members m ON m.kitchen_id = k.id AND m.user_id = ?
     WHERE k.id = ?`,
  )
    .bind(uid, inv.kitchen_id)
    .first<Record<string, unknown>>();
  return c.json({ kitchen: mapKitchenRow(row!) });
});

app.get('/api/kitchens/:id/members', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  if (!(await getMembership(c.env.DB, id, uid))) return c.json({ error: 'forbidden' }, 403);
  const rows = await c.env.DB.prepare(
    'SELECT * FROM kitchen_members WHERE kitchen_id = ? ORDER BY id ASC',
  )
    .bind(id)
    .all();
  return c.json({ members: rows.results });
});

app.patch('/api/members/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const target = await c.env.DB.prepare('SELECT * FROM kitchen_members WHERE id = ?')
    .bind(id)
    .first<{ id: number; kitchen_id: number; user_id: string }>();
  if (!target) return c.json({ error: 'member_not_found' }, 404);

  const k = await c.env.DB.prepare('SELECT owner_id FROM kitchens WHERE id = ?')
    .bind(target.kitchen_id)
    .first<{ owner_id: string }>();
  if (target.user_id !== uid && k?.owner_id !== uid) return c.json({ error: 'forbidden' }, 403);

  const body = await c.req.json<{ nickname?: string }>();
  await c.env.DB.prepare('UPDATE kitchen_members SET nickname = ? WHERE id = ?')
    .bind((body.nickname ?? '').trim(), id)
    .run();
  const updated = await c.env.DB.prepare('SELECT * FROM kitchen_members WHERE id = ?')
    .bind(id)
    .first();
  return c.json({ member: updated });
});

app.delete('/api/members/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const target = await c.env.DB.prepare('SELECT * FROM kitchen_members WHERE id = ?')
    .bind(id)
    .first<{ id: number; kitchen_id: number; user_id: string; role: string }>();
  if (!target) return c.json({ error: 'member_not_found' }, 404);
  if (target.role === 'owner') return c.json({ error: 'cannot_remove_owner' }, 400);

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
  const publicOnly = c.req.query('publicOnly') === 'true';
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
  if (!(await getMembership(c.env.DB, kitchenId, uid))) return c.json({ error: 'forbidden' }, 403);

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
  if (!(await getMembership(c.env.DB, Number(existing.kitchen_id), uid))) {
    return c.json({ error: 'forbidden' }, 403);
  }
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
  if (!(await getMembership(c.env.DB, existing.kitchen_id, uid))) {
    return c.json({ error: 'forbidden' }, 403);
  }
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

  const publicOnly = c.req.query('publicOnly') === 'true';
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

  let list = rows.results.map(mapDishRow);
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
    rows = await c.env.DB.prepare('SELECT * FROM dishes WHERE kitchen_id = ? ORDER BY id ASC LIMIT 100')
      .bind(kitchenId)
      .all<Record<string, unknown>>();
  } else if (allowPublic) {
    rows = await c.env.DB.prepare(
      `SELECT d.* FROM dishes d
       JOIN kitchens k ON k.id = d.kitchen_id
       LEFT JOIN kitchen_members m ON m.kitchen_id = d.kitchen_id AND m.user_id = ?
       WHERE (k.is_public = 1 AND d.is_public = 1) OR m.id IS NOT NULL
       ORDER BY d.id ASC LIMIT 200`,
    )
      .bind(uid)
      .all<Record<string, unknown>>();
  } else {
    rows = await c.env.DB.prepare(
      `SELECT d.* FROM dishes d
       JOIN kitchen_members m ON m.kitchen_id = d.kitchen_id AND m.user_id = ?
       ORDER BY d.id ASC LIMIT 200`,
    )
      .bind(uid)
      .all<Record<string, unknown>>();
  }

  const list = rows.results.map(mapDishRow).filter((d) => {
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
  if (!(await canViewKitchen(c.env, Number(row.kitchen_id), uid))) {
    return c.json({ error: 'forbidden' }, 403);
  }
  return c.json({ dish: mapDishRow(row) });
});

app.get('/api/tags', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.query('kitchenId') ?? 0);
  const allowPublic = isPublicEnabled(c.env);

  let rows: D1Result<{ tags: string }>;
  if (kitchenId > 0) {
    if (!(await canViewKitchen(c.env, kitchenId, uid))) return c.json({ tags: [] });
    rows = await c.env.DB.prepare('SELECT tags FROM dishes WHERE kitchen_id = ?')
      .bind(kitchenId)
      .all<{ tags: string }>();
  } else if (allowPublic) {
    rows = await c.env.DB.prepare(
      `SELECT d.tags FROM dishes d
       JOIN kitchens k ON k.id = d.kitchen_id
       LEFT JOIN kitchen_members m ON m.kitchen_id = d.kitchen_id AND m.user_id = ?
       WHERE (k.is_public = 1 AND d.is_public = 1) OR m.id IS NOT NULL`,
    )
      .bind(uid)
      .all<{ tags: string }>();
  } else {
    rows = await c.env.DB.prepare(
      `SELECT d.tags FROM dishes d
       JOIN kitchen_members m ON m.kitchen_id = d.kitchen_id AND m.user_id = ?`,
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
  if (!(await getMembership(c.env.DB, kitchenId, uid))) return c.json({ error: 'forbidden' }, 403);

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
  }>();
  const name = (body.name ?? '').trim();
  if (!name) return c.json({ error: 'dish_name_required' }, 400);

  const imagePaths = (body.imagePaths ?? []).filter(Boolean);
  const tags = (body.tags ?? []).map((t) => t.trim()).filter(Boolean);
  const now = nowIso();
  const countRow = await c.env.DB.prepare('SELECT COUNT(*) AS cnt FROM dishes WHERE kitchen_id = ?')
    .bind(kitchenId)
    .first<{ cnt: number }>();

  const res = await c.env.DB.prepare(
    `INSERT INTO dishes
     (kitchen_id, category_id, owner_id, name, description, recipe, image_path, image_paths, tags,
      is_public, is_recipe_public, is_available, sort_order, created_at, updated_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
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
      Number(countRow?.cnt ?? 0) + 1,
      now,
      now,
    )
    .run();

  const row = await c.env.DB.prepare('SELECT * FROM dishes WHERE id = ?')
    .bind(res.meta.last_row_id)
    .first<Record<string, unknown>>();
  return c.json({ dish: mapDishRow(row!) }, 201);
});

app.patch('/api/dishes/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const existing = await c.env.DB.prepare('SELECT * FROM dishes WHERE id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  if (!existing) return c.json({ error: 'not_found' }, 404);
  if (!(await getMembership(c.env.DB, Number(existing.kitchen_id), uid))) {
    return c.json({ error: 'forbidden' }, 403);
  }

  const body = await c.req.json<{
    categoryId?: number | null;
    clearCategory?: boolean;
    name?: string;
    description?: string;
    recipe?: string;
    imagePaths?: string[];
    tags?: string[];
    isPublic?: boolean;
    isRecipePublic?: boolean;
    isAvailable?: boolean;
  }>();

  const categoryId = body.clearCategory
    ? null
    : body.categoryId !== undefined
      ? body.categoryId
      : existing.category_id;
  const imagePaths = body.imagePaths !== undefined ? body.imagePaths : parseJsonArray(existing.image_paths);
  const tags = body.tags !== undefined ? body.tags : parseJsonArray(existing.tags);

  await c.env.DB.prepare(
    `UPDATE dishes SET
      category_id = ?, name = ?, description = ?, recipe = ?,
      image_path = ?, image_paths = ?, tags = ?,
      is_public = ?, is_recipe_public = ?, is_available = ?, updated_at = ?
     WHERE id = ?`,
  )
    .bind(
      categoryId ?? null,
      body.name !== undefined ? body.name.trim() : String(existing.name),
      body.description !== undefined ? body.description.trim() : String(existing.description ?? ''),
      body.recipe !== undefined ? body.recipe.trim() : String(existing.recipe ?? ''),
      imagePaths[0] ?? null,
      JSON.stringify(imagePaths),
      JSON.stringify(tags),
      body.isPublic !== undefined ? (body.isPublic ? 1 : 0) : Number(existing.is_public),
      body.isRecipePublic !== undefined ? (body.isRecipePublic ? 1 : 0) : Number(existing.is_recipe_public),
      body.isAvailable !== undefined ? (body.isAvailable ? 1 : 0) : Number(existing.is_available),
      nowIso(),
      id,
    )
    .run();

  const updated = await c.env.DB.prepare('SELECT * FROM dishes WHERE id = ?')
    .bind(id)
    .first<Record<string, unknown>>();
  return c.json({ dish: mapDishRow(updated!) });
});

app.delete('/api/dishes/:id', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const existing = await c.env.DB.prepare('SELECT kitchen_id FROM dishes WHERE id = ?')
    .bind(id)
    .first<{ kitchen_id: number }>();
  if (!existing) return c.json({ error: 'not_found' }, 404);
  if (!(await getMembership(c.env.DB, existing.kitchen_id, uid))) {
    return c.json({ error: 'forbidden' }, 403);
  }
  await c.env.DB.prepare('PRAGMA foreign_keys = ON').run();
  await c.env.DB.prepare('DELETE FROM dishes WHERE id = ?').bind(id).run();
  return c.json({ ok: true });
});

app.post('/api/kitchens/:id/reorder', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  if (!(await getMembership(c.env.DB, kitchenId, uid))) return c.json({ error: 'forbidden' }, 403);

  const body = await c.req.json<{ kind?: string; ids?: number[] }>();
  const table = body.kind === 'categories' ? 'categories' : 'dishes';
  const ids = (body.ids ?? []).map(Number).filter(Number.isFinite);
  if (ids.length === 0) return c.json({ ok: true });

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
  const kind = c.req.query('kind') === 'kitchen' ? 'kitchens' : 'dishes';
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

  const key = `${uid}/${kind}/${crypto.randomUUID()}.${safeExt}`;
  await c.env.IMAGES.put(key, c.req.raw.body, {
    httpMetadata: { contentType },
  });
  return c.json({ path: key }, 201);
});

// ---------- Ingredients, Stock Logs & Recipes ----------

app.get('/api/kitchens/:id/ingredients', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  if (!(await canViewKitchen(c.env, kitchenId, uid))) return c.json({ error: 'forbidden' }, 403);
  const rows = await c.env.DB.prepare(
    'SELECT * FROM ingredients WHERE kitchen_id = ? ORDER BY sort_order ASC, id ASC',
  )
    .bind(kitchenId)
    .all<Record<string, unknown>>();
  return c.json({ ingredients: rows.results.map(mapIngredientRow) });
});

app.post('/api/kitchens/:id/ingredients', async (c) => {
  const uid = c.get('userId');
  const kitchenId = Number(c.req.param('id'));
  if (!(await getMembership(c.env.DB, kitchenId, uid))) return c.json({ error: 'forbidden' }, 403);

  const body = await c.req.json<{
    name?: string;
    unit?: string;
    initialStock?: number;
    alertThreshold?: number;
    expiresAt?: string | null;
  }>();
  const name = (body.name ?? '').trim();
  if (!name) return c.json({ error: 'name_required' }, 400);
  const unit = (body.unit ?? '').trim() || '份';
  const initialStock = round1(Number(body.initialStock ?? 0));
  const alertThreshold = round1(Number(body.alertThreshold ?? 0));
  const countRow = await c.env.DB.prepare(
    'SELECT COUNT(*) AS cnt FROM ingredients WHERE kitchen_id = ?',
  )
    .bind(kitchenId)
    .first<{ cnt: number }>();

  const res = await c.env.DB.prepare(
    `INSERT INTO ingredients (kitchen_id, owner_id, name, unit, stock, alert_threshold, expires_at, sort_order)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
  )
    .bind(
      kitchenId,
      uid,
      name,
      unit,
      initialStock,
      alertThreshold,
      body.expiresAt ?? null,
      Number(countRow?.cnt ?? 0) + 1,
    )
    .run();
  const ingId = Number(res.meta.last_row_id);
  if (initialStock > 0) {
    await c.env.DB.prepare(
      `INSERT INTO stock_logs (ingredient_id, mode, change, balance, reason, request_id, created_at)
       VALUES (?, 'recount', ?, ?, '初始记录', ?, ?)`,
    )
      .bind(ingId, initialStock, initialStock, `initial-${ingId}`, nowIso())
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
  if (!(await getMembership(c.env.DB, Number(existing.kitchen_id), uid))) {
    return c.json({ error: 'forbidden' }, 403);
  }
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
      round1(Number(body.alertThreshold ?? existing.alert_threshold ?? 0)),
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
  if (!(await getMembership(c.env.DB, existing.kitchen_id, uid))) {
    return c.json({ error: 'forbidden' }, 403);
  }
  await c.env.DB.prepare('PRAGMA foreign_keys = ON').run();
  await c.env.DB.prepare('DELETE FROM ingredients WHERE id = ?').bind(id).run();
  return c.json({ ok: true });
});

app.post('/api/ingredients/:id/stock', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const ing = await c.env.DB.prepare('SELECT * FROM ingredients WHERE id = ?')
    .bind(id)
    .first<{ id: number; kitchen_id: number; stock: number }>();
  if (!ing) return c.json({ error: 'ingredient_not_found' }, 404);
  if (!(await getMembership(c.env.DB, ing.kitchen_id, uid))) {
    return c.json({ error: 'forbidden' }, 403);
  }

  const body = await c.req.json<{
    mode?: string;
    value?: number;
    expectedStock?: number | null;
    reason?: string;
    requestId?: string | null;
  }>();
  const mode = body.mode === 'recount' ? 'recount' : 'delta';
  const value = round1(Number(body.value ?? 0));
  const current = round1(Number(ing.stock));

  let after: number;
  let change: number;
  if (mode === 'delta') {
    if (value <= 0) return c.json({ error: 'value_invalid' }, 400);
    change = value;
    after = round1(current + value);
  } else {
    if (value < 0) return c.json({ error: 'stock_negative' }, 400);
    if (body.expectedStock != null && round1(Number(body.expectedStock)) !== current) {
      return c.json({ error: `stock_changed:${current}:${body.expectedStock}` }, 409);
    }
    after = value;
    change = round1(after - current);
    if (change === 0) return c.json({ error: 'no_change' }, 400);
  }

  const reason = (body.reason ?? '').trim() || (mode === 'delta' ? '买菜添置' : '核对余量');
  await c.env.DB.batch([
    c.env.DB.prepare('UPDATE ingredients SET stock = ? WHERE id = ?').bind(after, id),
    c.env.DB.prepare(
      `INSERT INTO stock_logs (ingredient_id, mode, change, balance, reason, request_id, created_at)
       VALUES (?, ?, ?, ?, ?, ?, ?)`,
    ).bind(id, mode, change, after, reason, body.requestId ?? null, nowIso()),
  ]);
  return c.json({ balance: after });
});

app.get('/api/ingredients/:id/logs', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const ing = await c.env.DB.prepare('SELECT kitchen_id FROM ingredients WHERE id = ?')
    .bind(id)
    .first<{ kitchen_id: number }>();
  if (!ing) return c.json({ error: 'ingredient_not_found' }, 404);
  if (!(await getMembership(c.env.DB, ing.kitchen_id, uid))) {
    return c.json({ error: 'forbidden' }, 403);
  }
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
    if (!dish || !(await canViewKitchen(c.env, dish.kitchen_id, uid))) {
      return c.json({ recipes: [] });
    }
    const rows = await c.env.DB.prepare(
      'SELECT * FROM dish_ingredients WHERE dish_id = ? ORDER BY id ASC',
    )
      .bind(dishId)
      .all();
    return c.json({ recipes: rows.results });
  }

  if (kitchenId != null) {
    if (!(await canViewKitchen(c.env, kitchenId, uid))) return c.json({ recipes: [] });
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
  if (!(await getMembership(c.env.DB, dish.kitchen_id, uid))) {
    return c.json({ error: 'forbidden' }, 403);
  }
  const body = await c.req.json<{ rows?: { ingredientId: number; amount: number }[] }>();
  const validRows = (body.rows ?? []).filter((r) => Number(r.amount) > 0);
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

app.post('/api/orders', async (c) => {
  const uid = c.get('userId');
  const body = await c.req.json<{
    kitchenId?: number;
    items?: { dishId: number; dishName: string; quantity: number }[];
    dinerName?: string;
    note?: string;
    orderDate?: string;
    mealTimeType?: string;
    mealTimeStart?: string | null;
    mealTimeEnd?: string | null;
  }>();
  const kitchenId = Number(body.kitchenId);
  const items = (body.items ?? []).filter((i) => Number(i.quantity) > 0);
  if (items.length === 0) return c.json({ error: 'order_items_required' }, 400);

  // Friends-only protection: must be a member to place orders when public mode is off
  const membership = await getMembership(c.env.DB, kitchenId, uid);
  if (!membership && !isPublicEnabled(c.env)) {
    return c.json({ error: 'forbidden' }, 403);
  }

  const kitchen = await c.env.DB.prepare('SELECT id, owner_id, name FROM kitchens WHERE id = ?')
    .bind(kitchenId)
    .first<{ id: number; owner_id: string; name: string }>();
  if (!kitchen) return c.json({ error: 'kitchen_not_found' }, 404);

  const dinerName = (body.dinerName ?? '').trim() || c.get('userName') || '朋友';
  const now = nowIso();
  const orderRes = await c.env.DB.prepare(
    `INSERT INTO orders
     (kitchen_id, owner_id, diner_id, diner_name, status, note, order_date, meal_time_type, meal_time_start, meal_time_end, created_at)
     VALUES (?, ?, ?, ?, 'pending', ?, ?, ?, ?, ?, ?)`,
  )
    .bind(
      kitchenId,
      kitchen.owner_id,
      uid,
      dinerName,
      (body.note ?? '').trim(),
      body.orderDate || todayIsoDate(),
      body.mealTimeType || 'asap',
      body.mealTimeStart ?? null,
      body.mealTimeEnd ?? null,
      now,
    )
    .run();
  const orderId = Number(orderRes.meta.last_row_id);

  const summary = items.map((i) => `${i.dishName}×${i.quantity}`).join('、');
  const statements: D1PreparedStatement[] = items.map((i) =>
    c.env.DB.prepare(
      'INSERT INTO order_items (order_id, dish_id, dish_name, quantity) VALUES (?, ?, ?, ?)',
    ).bind(orderId, Number(i.dishId), i.dishName, Number(i.quantity)),
  );
  if (kitchen.owner_id !== uid) {
    statements.push(
      c.env.DB.prepare(
        `INSERT INTO notifications (user_id, kitchen_id, order_id, title, body, created_at)
         VALUES (?, ?, ?, ?, ?, ?)`,
      ).bind(kitchen.owner_id, kitchenId, orderId, `${dinerName} 刚点了菜`, summary, now),
    );
  }
  await c.env.DB.batch(statements);

  const created = await c.env.DB.prepare('SELECT * FROM orders WHERE id = ?')
    .bind(orderId)
    .first<Record<string, unknown>>();
  const [hydrated] = await hydrateOrders(c.env.DB, [created!]);
  return c.json({ order: hydrated }, 201);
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

  // Restrict to kitchens the caller is a member of
  const memberRows = await c.env.DB.prepare(
    `SELECT kitchen_id FROM kitchen_members WHERE user_id = ? AND kitchen_id IN (${rawIds.map(() => '?').join(',')})`,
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
  const isMember = (await getMembership(c.env.DB, Number(order.kitchen_id), uid)) != null;
  if (!isDiner && !isMember) return c.json({ error: 'forbidden' }, 403);
  const [hydrated] = await hydrateOrders(c.env.DB, [order]);
  return c.json({ order: hydrated });
});

app.post('/api/orders/:id/ack', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const order = await c.env.DB.prepare('SELECT kitchen_id, status, acked_at FROM orders WHERE id = ?')
    .bind(id)
    .first<{ kitchen_id: number; status: string; acked_at: string | null }>();
  if (!order) return c.json({ error: 'order_not_found' }, 404);
  if (!(await getMembership(c.env.DB, order.kitchen_id, uid))) return c.json({ error: 'forbidden' }, 403);
  if (order.status !== 'pending') return c.json({ error: 'order_not_pending' }, 400);

  await c.env.DB.prepare('UPDATE orders SET acked_at = COALESCE(acked_at, ?) WHERE id = ?')
    .bind(nowIso(), id)
    .run();
  return c.json({ ok: true });
});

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
      acked_at: string | null;
    }>();
  if (!order) return c.json({ error: 'order_not_found' }, 404);
  if (!(await getMembership(c.env.DB, order.kitchen_id, uid))) return c.json({ error: 'forbidden' }, 403);
  if (order.status !== 'pending') return c.json({ error: 'order_not_pending' }, 400);

  const kitchen = await c.env.DB.prepare('SELECT name, link_ingredients FROM kitchens WHERE id = ?')
    .bind(order.kitchen_id)
    .first<{ name: string; link_ingredients: number }>();
  const linkIngredients = (kitchen?.link_ingredients ?? 1) !== 0;

  const deductStatements: D1PreparedStatement[] = [];
  if (linkIngredients) {
    const items = await c.env.DB.prepare('SELECT dish_id, dish_name, quantity FROM order_items WHERE order_id = ?')
      .bind(id)
      .all<{ dish_id: number | null; dish_name: string; quantity: number }>();
    const recipes = await c.env.DB.prepare('SELECT dish_id, ingredient_id, amount FROM dish_ingredients WHERE kitchen_id = ?')
      .bind(order.kitchen_id)
      .all<{ dish_id: number; ingredient_id: number; amount: number }>();
    const ings = await c.env.DB.prepare('SELECT * FROM ingredients WHERE kitchen_id = ?')
      .bind(order.kitchen_id)
      .all<{ id: number; name: string; unit: string; stock: number; expires_at: string | null }>();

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
    const today = todayIsoDate();
    const problems: {
      ingredient_id: number;
      ingredient_name: string;
      unit: string;
      needed: number;
      stock: number;
      short: number;
      dishes: string;
    }[] = [];

    for (const [ingId, rawNeed] of needed.entries()) {
      const ing = ingById.get(ingId);
      if (!ing) continue;
      const need = round1(rawNeed);
      const stock = round1(ing.stock);
      const isExpired = ing.expires_at != null && ing.expires_at.slice(0, 10) < today;
      if (isExpired || need > stock) {
        problems.push({
          ingredient_id: ing.id,
          ingredient_name: isExpired ? `${ing.name}（已过期）` : ing.name,
          unit: ing.unit,
          needed: need,
          stock,
          short: round1(Math.max(0, need - stock)),
          dishes: (dishNames.get(ingId) ?? []).join('、'),
        });
      }
    }

    if (problems.length > 0) {
      return c.json({ ok: false, problems });
    }

    const now = nowIso();
    for (const [ingId, rawNeed] of needed.entries()) {
      const ing = ingById.get(ingId);
      if (!ing) continue;
      const after = round1(ing.stock - rawNeed);
      deductStatements.push(
        c.env.DB.prepare('UPDATE ingredients SET stock = ? WHERE id = ?').bind(after, ingId),
        c.env.DB.prepare(
          `INSERT INTO stock_logs (ingredient_id, mode, change, balance, reason, created_at)
           VALUES (?, 'order', ?, ?, ?, ?)`,
        ).bind(ingId, -round1(rawNeed), after, `做菜用掉（${order.diner_name}点的）`, now),
      );
    }
  }

  const now = nowIso();
  const statements: D1PreparedStatement[] = [
    ...deductStatements,
    c.env.DB.prepare(
      `UPDATE orders SET status = 'accepted', acked_at = COALESCE(acked_at, ?), decided_at = ? WHERE id = ?`,
    ).bind(now, now, id),
  ];
  if (order.diner_id !== uid) {
    statements.push(
      c.env.DB.prepare(
        `INSERT INTO notifications (user_id, kitchen_id, order_id, title, body, created_at)
         VALUES (?, ?, ?, ?, ?, ?)`,
      ).bind(order.diner_id, order.kitchen_id, id, `${kitchen?.name ?? '厨房'}开始做了`, '主厨已接单，正在准备中', now),
    );
  }
  await c.env.DB.batch(statements);
  return c.json({ ok: true, problems: [] });
});

app.post('/api/orders/:id/finish', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const order = await c.env.DB.prepare('SELECT kitchen_id, diner_id, status FROM orders WHERE id = ?')
    .bind(id)
    .first<{ kitchen_id: number; diner_id: string; status: string }>();
  if (!order) return c.json({ error: 'order_not_found' }, 404);
  if (!(await getMembership(c.env.DB, order.kitchen_id, uid))) return c.json({ error: 'forbidden' }, 403);
  if (order.status === 'done') return c.json({ ok: true });
  if (order.status !== 'accepted') return c.json({ error: 'order_not_accepted' }, 400);

  const now = nowIso();
  await c.env.DB.prepare(`UPDATE orders SET status = 'done', done_at = ? WHERE id = ?`)
    .bind(now, id)
    .run();
  return c.json({ ok: true });
});

app.post('/api/orders/:id/reject', async (c) => {
  const uid = c.get('userId');
  const id = Number(c.req.param('id'));
  const order = await c.env.DB.prepare('SELECT kitchen_id, status FROM orders WHERE id = ?')
    .bind(id)
    .first<{ kitchen_id: number; status: string }>();
  if (!order) return c.json({ error: 'order_not_found' }, 404);
  if (!(await getMembership(c.env.DB, order.kitchen_id, uid))) return c.json({ error: 'forbidden' }, 403);
  if (order.status !== 'pending') return c.json({ error: 'order_not_pending' }, 400);

  const body = await c.req.json<{ reason?: string }>();
  await c.env.DB.prepare(
    `UPDATE orders SET status = 'rejected', reject_reason = ?, decided_at = ? WHERE id = ?`,
  )
    .bind((body.reason ?? '').trim(), nowIso(), id)
    .run();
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

  await c.env.DB.prepare(
    `UPDATE orders SET status = 'cancelled', cancelled_at = ? WHERE id = ?`,
  )
    .bind(nowIso(), id)
    .run();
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

  const problems = body.problems ?? [];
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
  return c.json({ ok: true }, 201);
});

app.get('/api/shortages', async (c) => {
  const uid = c.get('userId');
  const kitchenId = c.req.query('kitchenId') ? Number(c.req.query('kitchenId')) : null;
  if (kitchenId != null) {
    if (!(await getMembership(c.env.DB, kitchenId, uid))) return c.json({ alerts: [] });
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
     WHERE s.is_read = 0 ORDER BY s.id DESC`,
  )
    .bind(uid)
    .all();
  return c.json({ alerts: rows.results });
});

app.post('/api/shortages/read', async (c) => {
  const body = await c.req.json<{ ids?: number[] }>();
  const ids = (body.ids ?? []).map(Number).filter(Number.isFinite);
  if (ids.length === 0) return c.json({ ok: true });
  await c.env.DB.prepare(
    `UPDATE shortage_alerts SET is_read = 1 WHERE id IN (${ids.map(() => '?').join(',')})`,
  )
    .bind(...ids)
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
    await c.env.DB.prepare('UPDATE notifications SET is_read = 1 WHERE user_id = ?')
      .bind(uid)
      .run();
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

  const row = await c.env.DB.prepare('SELECT * FROM dish_ratings WHERE id = ?')
    .bind(ratingId)
    .first();
  return c.json({ rating: row }, 201);
});

app.get('/api/ratings', async (c) => {
  const kitchenId = c.req.query('kitchenId') ? Number(c.req.query('kitchenId')) : null;
  const dishId = c.req.query('dishId') ? Number(c.req.query('dishId')) : null;
  const orderId = c.req.query('orderId') ? Number(c.req.query('orderId')) : null;

  const clauses: string[] = [];
  const params: unknown[] = [];
  if (kitchenId != null) {
    clauses.push('kitchen_id = ?');
    params.push(kitchenId);
  }
  if (dishId != null) {
    clauses.push('dish_id = ?');
    params.push(dishId);
  }
  if (orderId != null) {
    clauses.push('order_id = ?');
    params.push(orderId);
  }
  const where = clauses.length > 0 ? `WHERE ${clauses.join(' AND ')}` : '';
  const rows = await c.env.DB.prepare(
    `SELECT * FROM dish_ratings ${where} ORDER BY created_at DESC LIMIT 100`,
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
    dishRows = await c.env.DB.prepare(
      `SELECT d.id, d.kitchen_id, d.name, k.name AS kitchen_name
       FROM dishes d JOIN kitchens k ON k.id = d.kitchen_id
       WHERE d.kitchen_id = ?`,
    )
      .bind(kitchenId)
      .all();
  } else if (allowPublic) {
    dishRows = await c.env.DB.prepare(
      `SELECT d.id, d.kitchen_id, d.name, k.name AS kitchen_name
       FROM dishes d
       JOIN kitchens k ON k.id = d.kitchen_id
       LEFT JOIN kitchen_members m ON m.kitchen_id = d.kitchen_id AND m.user_id = ?
       WHERE (k.is_public = 1 AND d.is_public = 1) OR m.id IS NOT NULL`,
    )
      .bind(uid)
      .all();
  } else {
    dishRows = await c.env.DB.prepare(
      `SELECT d.id, d.kitchen_id, d.name, k.name AS kitchen_name
       FROM dishes d
       JOIN kitchens k ON k.id = d.kitchen_id
       JOIN kitchen_members m ON m.kitchen_id = d.kitchen_id AND m.user_id = ?`,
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
     WHERE kitchen_id IN (${ph}) GROUP BY kitchen_id`,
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

app.onError((err, c) => {
  console.error(JSON.stringify({ message: 'unhandled error', error: err.message, path: c.req.path }));
  return c.json({ error: 'internal_error' }, 500);
});

export default {
  fetch: app.fetch,
} satisfies ExportedHandler<Env>;
