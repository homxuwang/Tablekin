import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { unstable_dev } from 'wrangler';

const persistDir = mkdtempSync(join(tmpdir(), 'tablekin-d1-concurrency-test-'));
let worker;

async function api(path, { method = 'GET', token = '', body, rawBody, contentType } = {}) {
  const headers = {};
  if (token) headers['Authorization'] = `Bearer ${token}`;
  if (rawBody !== undefined) {
    if (contentType) headers['Content-Type'] = contentType;
  } else if (body !== undefined) {
    headers['Content-Type'] = 'application/json';
  }
  const res = await worker.fetch(path, {
    method,
    headers,
    body: rawBody !== undefined ? rawBody : body !== undefined ? JSON.stringify(body) : undefined,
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

function beijingDateOffset(daysOffset) {
  const ms = Date.now() + 8 * 3600 * 1000 + daysOffset * 86400 * 1000;
  return new Date(ms).toISOString().slice(0, 10);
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
    experimental: { disableExperimentalWarning: true },
    persistTo: persistDir,
    vars: {
      JWT_SECRET: 'test-jwt-secret-for-concurrency-regression-suite',
      REQUIRE_EMAIL_VERIFICATION: 'false',
      ENABLE_PUBLIC_KITCHENS: 'false',
    },
  });
});

test.after(async () => {
  if (worker) await worker.stop();
  rmSync(persistDir, { recursive: true, force: true });
});

async function registerUser(email, displayName) {
  const res = await api('/auth/signup', {
    method: 'POST',
    body: { email, password: 'Password123!', displayName },
  });
  assert.equal(res.status, 201, `signup failed: ${res.text}`);
  return { token: res.json.token, user: res.json.user };
}

test('Concurrent multi-user meal voting, idempotent menu confirm lock, and collaborative memoir uploads', async () => {
  const host = await registerUser('cc-host@example.com', '主厨林姐');
  const guest1 = await registerUser('cc-g1@example.com', '阿泽');
  const guest2 = await registerUser('cc-g2@example.com', '小敏');
  const guest3 = await registerUser('cc-g3@example.com', '大宇');
  const outsider = await registerUser('cc-out@example.com', '陌生人');

  // Create kitchen in exact mode with 1 dish requiring 300g beef (stock 500g)
  const kitchen = (
    await api('/api/kitchens', {
      method: 'POST',
      token: host.token,
      body: { name: '林姐聚会小灶', inventoryMode: 'exact' },
    })
  ).json.kitchen;

  const dish = (
    await api(`/api/kitchens/${kitchen.id}/dishes`, {
      method: 'POST',
      token: host.token,
      body: { name: '番茄牛腩煲', isSignature: true },
    })
  ).json.dish;

  const beef = (
    await api(`/api/kitchens/${kitchen.id}/ingredients`, {
      method: 'POST',
      token: host.token,
      body: { name: '牛腩', unit: 'g', initialStock: 500 },
    })
  ).json.ingredient;

  await api(`/api/dishes/${dish.id}/ingredients`, {
    method: 'PUT',
    token: host.token,
    body: { rows: [{ ingredientId: beef.id, amount: 300 }] },
  });

  // Create MealEvent
  const evRes = await api(`/api/kitchens/${kitchen.id}/meal-events`, {
    method: 'POST',
    token: host.token,
    body: {
      title: '周五老友聚餐',
      eventDate: beijingDateOffset(2),
      eventTime: '19:30',
      initialDishIds: [dish.id],
    },
  });
  assert.equal(evRes.status, 201);
  const eventId = evRes.json.event.id;
  const eventCode = evRes.json.event.code;
  const candId = evRes.json.candidates[0].id;

  // 3 guests join concurrently via invite code
  const joinResults = await Promise.all([
    api('/api/meal-events/join', { method: 'POST', token: guest1.token, body: { code: eventCode } }),
    api('/api/meal-events/join', { method: 'POST', token: guest2.token, body: { code: eventCode } }),
    api('/api/meal-events/join', { method: 'POST', token: guest3.token, body: { code: eventCode } }),
  ]);
  for (const r of joinResults) {
    assert.equal(r.status, 200);
  }

  // 3 guests vote concurrently on the same candidate dish
  const voteResults = await Promise.all([
    api(`/api/meal-events/${eventId}/candidates/${candId}/vote`, { method: 'POST', token: guest1.token }),
    api(`/api/meal-events/${eventId}/candidates/${candId}/vote`, { method: 'POST', token: guest2.token }),
    api(`/api/meal-events/${eventId}/candidates/${candId}/vote`, { method: 'POST', token: guest3.token }),
  ]);
  for (const r of voteResults) {
    assert.equal(r.status, 200);
  }

  const detailAfterVotes = await api(`/api/meal-events/${eventId}`, { token: host.token });
  assert.equal(detailAfterVotes.status, 200);
  assert.equal(detailAfterVotes.json.participants.length, 4);
  assert.equal(detailAfterVotes.json.candidates[0].vote_count, 3);

  // Host double-clicks confirm-menu concurrently -> exactly 1 succeeds (200) and 1 is rejected (409)
  const confirmPayload = { items: [{ dishId: dish.id, dishName: dish.name, portions: 2 }] };
  const [c1, c2] = await Promise.all([
    api(`/api/meal-events/${eventId}/confirm-menu`, {
      method: 'POST',
      token: host.token,
      body: confirmPayload,
    }),
    api(`/api/meal-events/${eventId}/confirm-menu`, {
      method: 'POST',
      token: host.token,
      body: confirmPayload,
    }),
  ]);
  const statuses = [c1.status, c2.status].sort((a, b) => a - b);
  assert.deepEqual(statuses, [200, 409], `expected [200, 409] for concurrent confirm, got ${statuses}`);
  const okConfirm = c1.status === 200 ? c1 : c2;
  assert.ok(okConfirm.json.linked_order_id > 0);

  // Verify only 1 linked order exists and shopping list reflects 100g shortage (needs 600g, stock 500g)
  const ordersRes = await api(`/api/orders/received?kitchenIds=${kitchen.id}`, { token: host.token });
  assert.equal(ordersRes.status, 200);
  assert.equal(ordersRes.json.orders.length, 1);
  assert.equal(ordersRes.json.orders[0].id, okConfirm.json.linked_order_id);

  const shoppingRes = await api(`/api/kitchens/${kitchen.id}/shopping-list`, { token: host.token });
  assert.equal(shoppingRes.status, 200);
  const beefNeed = shoppingRes.json.items.find((i) => i.name === '牛腩');
  assert.ok(beefNeed, 'expected beef shortage in shopping list');
  assert.equal(beefNeed.amount, 100);

  // Complete event, capture memory, open visibility to participants
  assert.equal(
    (await api(`/api/meal-events/${eventId}/complete`, { method: 'POST', token: host.token })).status,
    200,
  );
  const memCreate = await api(`/api/memories/from-meal-event/${eventId}`, {
    method: 'POST',
    token: host.token,
  });
  assert.equal(memCreate.status, 201);
  const memoryId = memCreate.json.memory.id;

  assert.equal(
    (
      await api(`/api/memories/${memoryId}`, {
        method: 'PATCH',
        token: host.token,
        body: { visibility: 'participants' },
      })
    ).status,
    200,
  );

  // Two participants upload their own R2 images and concurrently add photos + notes
  const fakePng = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00]);
  const [up1, up2] = await Promise.all([
    api('/api/images/upload?folder=memories&filename=g1.png', {
      method: 'POST',
      token: guest1.token,
      rawBody: fakePng,
      contentType: 'image/png',
    }),
    api('/api/images/upload?folder=memories&filename=g2.png', {
      method: 'POST',
      token: guest2.token,
      rawBody: fakePng,
      contentType: 'image/png',
    }),
  ]);
  assert.equal(up1.status, 201);
  assert.equal(up2.status, 201);

  const [p1, p2, n1, n2] = await Promise.all([
    api(`/api/memories/${memoryId}/photos`, {
      method: 'POST',
      token: guest1.token,
      body: { imagePath: up1.json.path, caption: '汤汁超浓郁' },
    }),
    api(`/api/memories/${memoryId}/photos`, {
      method: 'POST',
      token: guest2.token,
      body: { imagePath: up2.json.path, caption: '干杯合照' },
    }),
    api(`/api/memories/${memoryId}/notes`, {
      method: 'POST',
      token: guest1.token,
      body: { content: '下次还来蹭饭！' },
    }),
    api(`/api/memories/${memoryId}/notes`, {
      method: 'POST',
      token: guest2.token,
      body: { content: '牛腩炖得太烂糊了！' },
    }),
  ]);
  assert.equal(p1.status, 201);
  assert.equal(p2.status, 201);
  assert.equal(n1.status, 201);
  assert.equal(n2.status, 201);

  // Outsider still blocked (403); host sees both collaborative photos and notes
  assert.equal((await api(`/api/memories/${memoryId}`, { token: outsider.token })).status, 403);
  const memDetail = await api(`/api/memories/${memoryId}`, { token: host.token });
  assert.equal(memDetail.status, 200);
  assert.equal(memDetail.json.memory.photos.length, 2);
  assert.equal(memDetail.json.memory.notes.length, 2);
});
