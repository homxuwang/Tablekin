import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { unstable_dev } from 'wrangler';

const persistDir = mkdtempSync(join(tmpdir(), 'tablekin-d1-p2-test-'));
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

test('Phase 2 private bistro profile, operating status enforcement, signature dishes, and H5 display', async () => {
  const owner = (
    await api('/auth/signup', {
      method: 'POST',
      body: { email: 'bistro-owner@example.com', password: 'password123', displayName: '小王' },
    })
  ).json;
  const guest = (
    await api('/auth/signup', {
      method: 'POST',
      body: { email: 'bistro-guest@example.com', password: 'password123', displayName: '小李' },
    })
  ).json;

  // Create kitchen with Phase 2 private bistro fields
  const kRes = await api('/api/kitchens', {
    method: 'POST',
    token: owner.token,
    body: {
      name: '周末小馆',
      description: '家常小炒与慢炖汤',
      themeId: 'olive_garden',
      chefBio: '小王 · 热爱慢炖',
      story: '只招待喜欢的人，周末开火。',
      openStatus: 'reservation',
      bookingHours: '周六周日 12:00 - 20:00',
      menuStyle: 'card',
    },
  });
  assert.equal(kRes.status, 201);
  const kitchen = kRes.json.kitchen;
  assert.equal(kitchen.theme_id, 'olive_garden');
  assert.equal(kitchen.chef_bio, '小王 · 热爱慢炖');
  assert.equal(kitchen.story, '只招待喜欢的人，周末开火。');
  assert.equal(kitchen.open_status, 'reservation');
  assert.equal(kitchen.booking_hours, '周六周日 12:00 - 20:00');
  assert.equal(kitchen.menu_style, 'card');

  // Create a signature dish
  const dishRes = await api(`/api/kitchens/${kitchen.id}/dishes`, {
    method: 'POST',
    token: owner.token,
    body: {
      name: '招牌红烧肉',
      description: '肥而不腻',
      isSignature: true,
    },
  });
  assert.equal(dishRes.status, 201);
  assert.equal(dishRes.json.dish.is_signature, true);
  const dish = dishRes.json.dish;

  // Invite guest and verify H5 landing + menu payload include bistro fields & signature flag
  const invRes = await api(`/api/kitchens/${kitchen.id}/invites`, {
    method: 'POST',
    token: owner.token,
    body: { role: 'guest', expiresInDays: 7 },
  });
  const invite = invRes.json.invite;
  await api('/api/kitchens/join', {
    method: 'POST',
    token: guest.token,
    body: { code: invite.code, nickname: '小李' },
  });

  const landing = await api(`/invite/${invite.code}?lang=zh`);
  assert.equal(landing.status, 200);
  assert.ok(landing.text.includes('接受预约'));
  assert.ok(landing.text.includes('小王 · 热爱慢炖'));

  const english = await worker.fetch(`/invite/${invite.code}`, {
    headers: { 'Accept-Language': 'en-US,en;q=0.9,zh;q=0.5' },
  });
  const html = await english.text();
  assert.match(html, /<html lang="en"/);
  assert.match(html, /Reservations only/);
  assert.match(html, /No account needed/);
  assert.match(html, /Send to host/);
  assert.match(html, /小王 · 热爱慢炖/);
  assert.doesNotMatch(html, /<option value="asap">/);
  for (const page of [landing.text, html]) {
    const script = page.match(/<script>([\s\S]*?)<\/script>/);
    assert.ok(script);
    assert.doesNotThrow(() => new Function(script[1]));
  }

  const h5Sess = (
    await api('/h5/api/session', {
      method: 'POST',
      body: { code: invite.code, dinerName: '网页好友' },
    })
  ).json;
  const h5Menu = await api('/h5/api/menu', { token: h5Sess.token });
  assert.equal(h5Menu.status, 200);
  assert.equal(h5Menu.json.kitchen.open_status, 'reservation');
  assert.equal(h5Menu.json.dishes[0].is_signature, true);

  assert.ok(!landing.text.includes('<option value="asap">'));
  for (const [path, token] of [['/api/orders', guest.token], ['/h5/api/orders', h5Sess.token]]) {
    const asap = await api(path, {
      method: 'POST', token,
      body: { kitchenId: kitchen.id, items: [{dishId: h5Menu.json.dishes[0].id, quantity: 1}], mealTimeType: 'asap' },
    });
    assert.equal(asap.json.error, 'reservation_time_required');
  }

  // Guest cannot toggle kitchen operating status (403)
  const guestStatus = await api(`/api/kitchens/${kitchen.id}/status`, {
    method: 'PATCH',
    token: guest.token,
    body: { openStatus: 'closed' },
  });
  assert.equal(guestStatus.status, 403);

  // Owner closes kitchen -> both App guest & H5 guest orders are rejected with kitchen_closed
  const closeRes = await api(`/api/kitchens/${kitchen.id}/status`, {
    method: 'PATCH',
    token: owner.token,
    body: { openStatus: 'closed' },
  });
  assert.equal(closeRes.status, 200);
  assert.equal(closeRes.json.kitchen.open_status, 'closed');

  const blockedAppOrder = await api('/api/orders', {
    method: 'POST',
    token: guest.token,
    body: {
      kitchenId: kitchen.id,
      items: [{ dishId: dish.id, quantity: 1 }],
      orderDate: todayBeijing(),
      mealTimeType: 'asap',
    },
  });
  assert.equal(blockedAppOrder.status, 400);
  assert.equal(blockedAppOrder.json.error, 'kitchen_closed');

  const blockedH5Order = await api('/h5/api/orders', {
    method: 'POST',
    token: h5Sess.token,
    body: {
      items: [{ dishId: dish.id, quantity: 1 }],
      dinerName: '网页好友',
      orderDate: todayBeijing(),
      mealTimeType: 'asap',
    },
  });
  assert.equal(blockedH5Order.status, 400);
  assert.equal(blockedH5Order.json.error, 'kitchen_closed');

  // Reopen kitchen -> guest can order again
  const reopenRes = await api(`/api/kitchens/${kitchen.id}/status`, {
    method: 'PATCH',
    token: owner.token,
    body: { openStatus: 'open' },
  });
  assert.equal(reopenRes.status, 200);

  const okOrder = await api('/api/orders', {
    method: 'POST',
    token: guest.token,
    body: {
      kitchenId: kitchen.id,
      items: [{ dishId: dish.id, quantity: 1 }],
      orderDate: todayBeijing(),
      mealTimeType: 'asap',
    },
  });
  assert.equal(okOrder.status, 201);
});
