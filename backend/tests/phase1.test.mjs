import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { unstable_dev } from 'wrangler';

const persistDir = mkdtempSync(join(tmpdir(), 'tablekin-d1-test-'));
let worker;

async function api(path, { method = 'GET', token = '', body } = {}) {
  const headers = {};
  if (token) headers['Authorization'] = `Bearer ${token}`;
  if (body !== undefined) headers['Content-Type'] = 'application/json';
  const res = await worker.fetch(path, {
    method,
    headers,
    body: body !== undefined ? JSON.stringify(body) : undefined,
  });
  const text = await res.text();
  let json = null;
  try {
    json = text ? JSON.parse(text) : null;
  } catch {
    json = null;
  }
  return { status: res.status, json, text };
}

function todayBeijing() {
  const d = new Date(Date.now() + 8 * 60 * 60 * 1000);
  return `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}-${String(d.getUTCDate()).padStart(2, '0')}`;
}

test.before(async () => {
  // Apply both 0001 and 0002 migrations to an isolated local D1 directory
  execFileSync(
    'npx',
    ['wrangler', 'd1', 'migrations', 'apply', 'DB', '--local', '--persist-to', persistDir],
    {
      cwd: process.cwd(),
      input: 'y\n',
      stdio: ['pipe', 'pipe', 'pipe'],
    },
  );

  worker = await unstable_dev('src/index.ts', {
    config: 'wrangler.jsonc',
    persistTo: persistDir,
    local: true,
    vars: {
      JWT_SECRET: 'test-only-secret-at-least-32-characters-long',
      REQUIRE_EMAIL_VERIFICATION: 'false',
      ENABLE_PUBLIC_KITCHENS: 'false',
      APPLE_BUNDLE_ID: 'com.tablekin.tablekin',
      GOOGLE_CLIENT_IDS: '',
      WECHAT_APP_ID: '',
      PUBLIC_WEB_ORIGIN: '',
      APNS_ENABLED: 'false',
    },
    experimental: { disableExperimentalWarning: true },
  });
});

test.after(async () => {
  if (worker) await worker.stop();
  rmSync(persistDir, { recursive: true, force: true });
});

test('Phase 1 RBAC, IDOR isolation, invite revocation, H5 ordering, concurrency, and account linking', async (t) => {
  // 1. Register 4 users: Owner A, Friend B (Guest -> Chef), Friend C (Guest), Outsider D
  const signup = async (email, displayName) => {
    const res = await api('/auth/signup', {
      method: 'POST',
      body: { email, password: 'password123', displayName },
    });
    assert.equal(res.status, 201, `signup ${email} failed: ${res.text}`);
    return res.json;
  };

  const userA = await signup('owner-a@example.com', '主厨A');
  const userB = await signup('friend-b@example.com', '好友B');
  const userC = await signup('friend-c@example.com', '好友C');
  const outsiderD = await signup('outsider-d@example.com', '路人D');

  // Config & unconfigured external auth checks
  await t.test('config & OIDC/WeChat fail-closed when unconfigured', async () => {
    const cfg = await api('/config');
    assert.equal(cfg.status, 200);
    assert.equal(cfg.json.enablePublicKitchens, false);
    assert.equal(cfg.json.apnsEnabled, false);
    assert.equal(cfg.json.notificationMode, 'in_app_polling_fallback');

    const googleRes = await api('/auth/google', {
      method: 'POST',
      body: { idToken: 'fake.jwt.token' },
    });
    assert.equal(googleRes.status, 503);
    assert.equal(googleRes.json.error, 'oidc_not_configured');

    const wxRes = await api('/auth/wechat', {
      method: 'POST',
      body: { code: 'wx-code' },
    });
    assert.equal(wxRes.status, 503);
    assert.equal(wxRes.json.error, 'wechat_auth_not_configured');
  });

  // 2. Owner A creates a kitchen (defaults to private), category, dish (with private recipe), ingredient & recipe
  const kRes = await api('/api/kitchens', {
    method: 'POST',
    token: userA.token,
    body: { name: 'A的周末小馆', description: '只招待好朋友' },
  });
  assert.equal(kRes.status, 201);
  const kitchen = kRes.json.kitchen;
  assert.equal(kitchen.is_public, false, 'new kitchen must default to private');
  assert.equal(kitchen.role, 'owner');

  const catRes = await api(`/api/kitchens/${kitchen.id}/categories`, {
    method: 'POST',
    token: userA.token,
    body: { name: '招牌硬菜' },
  });
  assert.equal(catRes.status, 201);
  const category = catRes.json.category;

  const dishRes = await api(`/api/kitchens/${kitchen.id}/dishes`, {
    method: 'POST',
    token: userA.token,
    body: {
      categoryId: category.id,
      name: '番茄炖牛腩',
      description: '慢炖两小时',
      recipe: '绝密香料配方：八角2颗+秘制酱',
      isPublic: true,
      isRecipePublic: false,
      isAvailable: true,
    },
  });
  assert.equal(dishRes.status, 201);
  const dish = dishRes.json.dish;

  const hiddenDishRes = await api(`/api/kitchens/${kitchen.id}/dishes`, {
    method: 'POST',
    token: userA.token,
    body: {
      name: '内部研发菜',
      isPublic: false,
      isAvailable: true,
    },
  });
  assert.equal(hiddenDishRes.status, 201);

  const ingRes = await api(`/api/kitchens/${kitchen.id}/ingredients`, {
    method: 'POST',
    token: userA.token,
    body: { name: '牛腩', unit: '克', initialStock: 500, alertThreshold: 200 },
  });
  assert.equal(ingRes.status, 201);
  const beef = ingRes.json.ingredient;

  const bindRes = await api(`/api/dishes/${dish.id}/ingredients`, {
    method: 'PUT',
    token: userA.token,
    body: { rows: [{ ingredientId: beef.id, amount: 300 }] },
  });
  assert.equal(bindRes.status, 200);

  // 3. Outsider D cannot access private kitchen, badges, ratings, shortages, or dish counts
  await t.test('Outsider D is blocked from all private kitchen endpoints (IDOR fixes)', async () => {
    assert.equal((await api(`/api/kitchens/${kitchen.id}`, { token: outsiderD.token })).status, 404);
    assert.equal((await api(`/api/kitchens/${kitchen.id}/dishes`, { token: outsiderD.token })).status, 403);
    assert.equal((await api(`/api/kitchens/${kitchen.id}/ingredients`, { token: outsiderD.token })).status, 403);
    assert.equal((await api(`/api/kitchens/${kitchen.id}/invite`, { token: outsiderD.token })).status, 403);
    assert.equal((await api(`/api/ratings?kitchenId=${kitchen.id}`, { token: outsiderD.token })).status, 403);

    const badgesRes = await api(`/api/kitchens/badges?kitchenIds=${kitchen.id}`, { token: outsiderD.token });
    assert.equal(badgesRes.status, 200);
    assert.deepEqual(badgesRes.json.badges, {}, 'outsider must not see private kitchen badges');

    const countsRes = await api('/api/kitchens/public-dish-counts', {
      method: 'POST',
      token: outsiderD.token,
      body: { kitchenIds: [kitchen.id] },
    });
    assert.equal(countsRes.status, 200);
    assert.equal(countsRes.json.counts[String(kitchen.id)], 0);
  });

  // 4. Owner creates a guest invite link; Friend B & Friend C join as 'guest'
  const guestInvRes = await api(`/api/kitchens/${kitchen.id}/invites`, {
    method: 'POST',
    token: userA.token,
    body: { role: 'guest', expiresInDays: 7 },
  });
  assert.equal(guestInvRes.status, 201);
  const guestInvite = guestInvRes.json.invite;
  assert.equal(guestInvite.role, 'guest');
  assert.ok(guestInvite.share_url.includes(`/invite/${guestInvite.code}`));

  const joinB = await api('/api/kitchens/join', {
    method: 'POST',
    token: userB.token,
    body: { code: guestInvite.code, nickname: '小B' },
  });
  assert.equal(joinB.status, 200);
  assert.equal(joinB.json.kitchen.role, 'guest');

  const joinC = await api('/api/kitchens/join', {
    method: 'POST',
    token: userC.token,
    body: { code: guestInvite.code, nickname: '小C' },
  });
  assert.equal(joinC.status, 200);
  assert.equal(joinC.json.kitchen.role, 'guest');

  // Verify owner received join notification
  const ownerNotifs = await api('/api/notifications/unread', { token: userA.token });
  assert.ok(ownerNotifs.json.notifications.some((n) => n.title.includes('小B')));

  // 5. Guest RBAC verification: can browse & order, CANNOT mutate or inspect inventory/private recipes/other orders
  let orderByB;
  let orderByC;
  await t.test('Guest permissions strictly enforced on server', async () => {
    // Can view public dishes, private recipe stripped, hidden dish excluded
    const dishesB = await api(`/api/kitchens/${kitchen.id}/dishes`, { token: userB.token });
    assert.equal(dishesB.status, 200);
    assert.equal(dishesB.json.dishes.length, 1);
    assert.equal(dishesB.json.dishes[0].recipe, '', 'private recipe must be hidden from guest');

    // Can view derived availability without raw pantry stock
    const availB = await api(`/api/kitchens/${kitchen.id}/availability`, { token: userB.token });
    assert.equal(availB.status, 200);
    assert.equal(availB.json.availability[String(dish.id)].can_make, 1);

    // Blocked from raw inventory, recipes, stock logs, writes, invites, badges
    assert.equal((await api(`/api/kitchens/${kitchen.id}/ingredients`, { token: userB.token })).status, 403);
    assert.equal((await api(`/api/recipes?kitchenId=${kitchen.id}`, { token: userB.token })).status, 403);
    assert.equal((await api(`/api/ingredients/${beef.id}/logs`, { token: userB.token })).status, 403);
    assert.equal((await api(`/api/kitchens/${kitchen.id}/dishes`, { method: 'POST', token: userB.token, body: { name: '非法菜' } })).status, 403);
    assert.equal((await api(`/api/dishes/${dish.id}`, { method: 'PATCH', token: userB.token, body: { name: '篡改' } })).status, 403);
    assert.equal((await api(`/api/ingredients/${beef.id}/stock`, { method: 'POST', token: userB.token, body: { mode: 'delta', value: 100 } })).status, 403);
    assert.equal((await api(`/api/kitchens/${kitchen.id}/invites`, { token: userB.token })).status, 403);

    // Cannot self-promote role
    const membersB = await api(`/api/kitchens/${kitchen.id}/members`, { token: userB.token });
    const rowB = membersB.json.members.find((m) => m.user_id === userB.user.id);
    const selfPromote = await api(`/api/members/${rowB.id}`, {
      method: 'PATCH',
      token: userB.token,
      body: { role: 'chef' },
    });
    assert.equal(selfPromote.status, 403);

    // Guest B & C place orders
    const sendOrder = () => api('/api/orders', {
      method: 'POST',
      token: userB.token,
      body: {
        clientRequestId: 'retry-1',
        kitchenId: kitchen.id,
        items: [{ dishId: dish.id, quantity: 1 }],
        dinerName: '小B',
        orderDate: todayBeijing(),
        mealTimeType: 'asap',
      },
    });
    const [ordBRes, retry] = await Promise.all([sendOrder(), sendOrder()]);
    assert.equal(retry.json.order.id, ordBRes.json.order.id);
    assert.equal(retry.json.order.items.length, 1);
    assert.equal(ordBRes.status, 201);
    orderByB = ordBRes.json.order;

    const ordCRes = await api('/api/orders', {
      method: 'POST',
      token: userC.token,
      body: {
        kitchenId: kitchen.id,
        items: [{ dishId: dish.id, quantity: 1 }],
        dinerName: '小C',
        orderDate: todayBeijing(),
        mealTimeType: 'asap',
      },
    });
    assert.equal(ordCRes.status, 201);
    orderByC = ordCRes.json.order;

    const chefSummary = (await api('/api/badges', { token: userA.token })).json;
    const guestSummary = (await api('/api/badges', { token: userB.token })).json;
    assert.equal(chefSummary.pending, 2);
    assert.equal(guestSummary.pending, 0);
    assert.equal(guestSummary.active, 1);

    // Guest B cannot inspect Guest C's order, cannot see received orders, cannot accept orders
    assert.equal((await api(`/api/orders/${orderByC.id}`, { token: userB.token })).status, 403);
    const recvB = await api(`/api/orders/received?kitchenIds=${kitchen.id}`, { token: userB.token });
    assert.equal(recvB.json.orders.length, 0);
    assert.equal((await api(`/api/orders/${orderByB.id}/accept`, { method: 'POST', token: userB.token })).status, 403);
  });

  // 6. Concurrency: accept orderByB and orderByC simultaneously (500g stock, each needs 300g) -> exactly ONE succeeds!
  await t.test('Concurrent order accepts prevent double deduction and negative stock', async () => {
    const [r1, r2] = await Promise.all([
      api(`/api/orders/${orderByB.id}/accept`, { method: 'POST', token: userA.token }),
      api(`/api/orders/${orderByC.id}/accept`, { method: 'POST', token: userA.token }),
    ]);
    const okCount = [r1, r2].filter((r) => r.status === 200 && r.json?.ok === true).length;
    const shortCount = [r1, r2].filter((r) => r.status === 200 && r.json?.ok === false).length;
    assert.equal(okCount, 1, `expected exactly 1 accept to succeed, got r1=${r1.text} r2=${r2.text}`);
    assert.equal(shortCount, 1, `expected exactly 1 accept to fail with shortage`);

    const ingsAfter = await api(`/api/kitchens/${kitchen.id}/ingredients`, { token: userA.token });
    const beefAfter = ingsAfter.json.ingredients.find((i) => i.id === beef.id);
    assert.equal(beefAfter.stock, 200, 'stock must be exactly 200g (500 - 300), never negative');

    // Also test finishing the accepted order sends notification to diner
    const acceptedId = r1.json?.ok ? orderByB.id : orderByC.id;
    const acceptedDiner = r1.json?.ok ? userB : userC;
    const finRes = await api(`/api/orders/${acceptedId}/finish`, { method: 'POST', token: userA.token });
    assert.equal(finRes.status, 200);
    const dinerNotifs = await api('/api/notifications/unread', { token: acceptedDiner.token });
    assert.ok(dinerNotifs.json.notifications.some((n) => n.title.includes('出餐')));
  });

  // 7. Stock idempotency replay & recount conflict & reorder optimistic lock
  await t.test('Stock idempotency, recount conflict, and reorder sort_conflict', async () => {
    const reqId = 'restock-idempotent-1';
    const s1 = await api(`/api/ingredients/${beef.id}/stock`, {
      method: 'POST',
      token: userA.token,
      body: { mode: 'delta', value: 100, requestId: reqId },
    });
    assert.equal(s1.status, 200);
    assert.equal(s1.json.balance, 300);
    assert.equal(s1.json.replayed, false);

    // Replay same requestId -> must not double-add
    const s2 = await api(`/api/ingredients/${beef.id}/stock`, {
      method: 'POST',
      token: userA.token,
      body: { mode: 'delta', value: 100, requestId: reqId },
    });
    assert.equal(s2.status, 200);
    assert.equal(s2.json.balance, 300);
    assert.equal(s2.json.replayed, true);

    // Stale expectedStock on recount -> 409 stock_changed
    const staleRecount = await api(`/api/ingredients/${beef.id}/stock`, {
      method: 'POST',
      token: userA.token,
      body: { mode: 'recount', value: 400, expectedStock: 200 },
    });
    assert.equal(staleRecount.status, 409);
    assert.ok(staleRecount.json.error.startsWith('stock_changed:300:200'));

    // Reorder with stale expectedIds -> 409 sort_conflict
    const badSort = await api(`/api/kitchens/${kitchen.id}/reorder`, {
      method: 'POST',
      token: userA.token,
      body: { kind: 'dishes', ids: [dish.id], expectedIds: [999999] },
    });
    assert.equal(badSort.status, 409);
    assert.equal(badSort.json.error, 'sort_conflict');
  });

  // 8. Owner promotes Friend B to 'chef': B gains management access, still cannot delete kitchen or manage invites
  await t.test('Owner promotes guest -> chef and verifies scoped chef powers', async () => {
    const membersA = await api(`/api/kitchens/${kitchen.id}/members`, { token: userA.token });
    const rowB = membersA.json.members.find((m) => m.user_id === userB.user.id);
    const prom = await api(`/api/members/${rowB.id}`, {
      method: 'PATCH',
      token: userA.token,
      body: { role: 'chef' },
    });
    assert.equal(prom.status, 200);
    assert.equal(prom.json.member.role, 'chef');

    // Chef B can now view ingredients & private recipes
    const ingsB = await api(`/api/kitchens/${kitchen.id}/ingredients`, { token: userB.token });
    assert.equal(ingsB.status, 200);
    const dishesB = await api(`/api/kitchens/${kitchen.id}/dishes`, { token: userB.token });
    assert.equal(dishesB.json.dishes.find((d) => d.id === dish.id).recipe, '绝密香料配方：八角2颗+秘制酱');

    // Chef B still cannot delete kitchen or create invites
    assert.equal((await api(`/api/kitchens/${kitchen.id}`, { method: 'DELETE', token: userB.token })).status, 403);
    assert.equal((await api(`/api/kitchens/${kitchen.id}/invites`, { method: 'POST', token: userB.token, body: { role: 'guest' } })).status, 403);
  });

  // 9. H5 zero-download ordering flow & immediate session invalidation on invite revocation
  await t.test('H5 guest ordering works and revoking invite immediately cuts off access', async () => {
    const landing = await api(`/invite/${guestInvite.code}`);
    assert.equal(landing.status, 200);
    assert.ok(landing.text.includes('A的周末小馆'));

    const sessRes = await api('/h5/api/session', {
      method: 'POST',
      body: { code: guestInvite.code, dinerName: '网页好友' },
    });
    assert.equal(sessRes.status, 201);
    const h5Token = sessRes.json.token;

    // H5 token MUST be rejected by normal /api/* routes
    assert.equal((await api('/api/kitchens/mine', { token: h5Token })).status, 403);
    assert.equal((await api(`/api/kitchens/${kitchen.id}/ingredients`, { token: h5Token })).status, 403);

    // H5 guest fetches menu: private recipe stripped, hidden dish excluded
    const menuRes = await api('/h5/api/menu', { token: h5Token });
    assert.equal(menuRes.status, 200);
    assert.equal(menuRes.json.dishes.length, 1);
    assert.equal(menuRes.json.dishes[0].recipe, '');
    assert.equal(menuRes.json.availability[String(dish.id)].can_make, 1);

    // H5 guest places order
    const h5Ord = await api('/h5/api/orders', {
      method: 'POST',
      token: h5Token,
      body: {
        items: [{ dishId: dish.id, quantity: 1 }],
        dinerName: '网页好友',
        orderDate: todayBeijing(),
        mealTimeType: 'asap',
      },
    });
    assert.equal(h5Ord.status, 201);

    // H5 guest sees only their own order (not B's or C's)
    const h5Orders = await api('/h5/api/orders', { token: h5Token });
    assert.equal(h5Orders.json.orders.length, 1);
    assert.equal(h5Orders.json.orders[0].id, h5Ord.json.order.id);

    // Owner revokes the invite link
    const revRes = await api(`/api/invites/${guestInvite.id}`, {
      method: 'DELETE',
      token: userA.token,
    });
    assert.equal(revRes.status, 200);

    // Revoked link immediately fails for BOTH new joins AND existing H5 session AND landing page
    const afterJoin = await api('/api/kitchens/join', {
      method: 'POST',
      token: outsiderD.token,
      body: { code: guestInvite.code },
    });
    assert.equal(afterJoin.status, 403);
    assert.equal(afterJoin.json.error, 'invite_revoked');

    const afterH5 = await api('/h5/api/menu', { token: h5Token });
    assert.equal(afterH5.status, 403);
    assert.equal(afterH5.json.error, 'invite_revoked');

    const afterLanding = await api(`/invite/${guestInvite.code}`);
    assert.equal(afterLanding.status, 410);
  });

  // 10. Cross-platform account linking merges accounts cleanly without duplicating memberships
  await t.test('Cross-platform link-code & link-claim unifies user accounts', async () => {
    const secondary = await signup('secondary-device@example.com', '副设备');
    const codeRes = await api('/api/auth/link-code', { method: 'POST', token: userC.token });
    assert.equal(codeRes.status, 201);

    const claimRes = await api('/api/auth/link-claim', {
      method: 'POST',
      token: secondary.token,
      body: { code: codeRes.json.code },
    });
    assert.equal(claimRes.status, 200);
    assert.equal(claimRes.json.user.id, userC.user.id, 'must issue unified primary user id');

    // Old secondary account now shares primary user's kitchens & orders
    const unifiedKitchens = await api('/api/kitchens/mine', { token: claimRes.json.token });
    assert.ok(unifiedKitchens.json.kitchens.some((k) => k.id === kitchen.id));
  });
});
