import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { unstable_dev } from 'wrangler';

const persistDir = mkdtempSync(join(tmpdir(), 'tablekin-d1-p7-test-'));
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

function beijingDateOffset(daysOffset = 0) {
  const d = new Date(Date.now() + 8 * 60 * 60 * 1000 + daysOffset * 86400 * 1000);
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
    experimental: { disableExperimentalWarning: true },
    persistTo: persistDir,
    vars: {
      JWT_SECRET: 'test-jwt-secret-for-phase7-food-memories',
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
  assert.equal(res.status, 201, `register failed: ${res.text}`);
  return { token: res.json.token, user: res.json.user };
}

async function befriend(u1, u2) {
  const codeRes = await api('/api/friends/my-code', { token: u2.token });
  const reqRes = await api('/api/friends/request', {
    method: 'POST',
    token: u1.token,
    body: { friendCode: codeRes.json.friend_code },
  });
  assert.equal(reqRes.status, 201);
  const list = await api('/api/friends', { token: u2.token });
  const pending = list.json.incoming_requests[0];
  const acc = await api(`/api/friends/${pending.id}/respond`, {
    method: 'POST',
    token: u2.token,
    body: { action: 'accept' },
  });
  assert.equal(acc.status, 200);
}

test('Phase 7 food memories: default-private, order/event capture, collaborative photos/notes, dish story, summary & block privacy', async () => {
  const host = await registerUser('p7host@example.com', '主厨小林');
  const guest = await registerUser('p7guest@example.com', '饭友阿明');
  const friendOnly = await registerUser('p7friend@example.com', '好友小雨');
  const outsider = await registerUser('p7outsider@example.com', '路人甲');

  await befriend(host, guest);
  await befriend(host, friendOnly);

  // Create kitchen & signature dish
  const kRes = await api('/api/kitchens', {
    method: 'POST',
    token: host.token,
    body: { name: '小林深夜小馆', inventoryMode: 'light' },
  });
  assert.equal(kRes.status, 201);
  const kitchenId = kRes.json.kitchen.id;

  const dRes = await api(`/api/kitchens/${kitchenId}/dishes`, {
    method: 'POST',
    token: host.token,
    body: { name: '慢炖红烧肉', description: '肥而不腻', isSignature: true },
  });
  assert.equal(dRes.status, 201);
  const dishId = dRes.json.dish.id;

  // 1) Order flow -> finish -> one-tap capture to memory (default private + idempotent)
  const today = beijingDateOffset(0);
  const ordRes = await api('/api/orders', {
    method: 'POST',
    token: guest.token,
    body: {
      kitchenId,
      dinerName: '饭友阿明',
      orderDate: today,
      mealTimeType: 'asap',
      note: '少糖微辣',
      items: [{ dishId, quantity: 1 }],
    },
  });
  assert.equal(ordRes.status, 201);
  const orderId = ordRes.json.order.id;

  assert.equal((await api(`/api/orders/${orderId}/accept`, { method: 'POST', token: host.token })).status, 200);
  assert.equal((await api(`/api/orders/${orderId}/finish`, { method: 'POST', token: host.token })).status, 200);

  const capOrder1 = await api(`/api/memories/from-order/${orderId}`, {
    method: 'POST',
    token: host.token,
    body: { story: '今天火候特别到位' },
  });
  assert.equal(capOrder1.status, 201);
  assert.equal(capOrder1.json.already_exists, false);
  assert.equal(capOrder1.json.memory.visibility, 'private');
  const orderMemId = capOrder1.json.memory.id;

  // Idempotent second call returns existing memory without creating duplicates
  const capOrder2 = await api(`/api/memories/from-order/${orderId}`, {
    method: 'POST',
    token: host.token,
    body: {},
  });
  assert.equal(capOrder2.status, 200);
  assert.equal(capOrder2.json.already_exists, true);
  assert.equal(capOrder2.json.memory.id, orderMemId);

  // Strict default-private check: guest cannot view private memory nor see it leaked in dish story
  assert.equal((await api(`/api/memories/${orderMemId}`, { token: guest.token })).status, 403);
  const guestDishStoryBefore = await api(`/api/dishes/${dishId}/story`, { token: guest.token });
  assert.equal(guestDishStoryBefore.status, 200);
  assert.equal(guestDishStoryBefore.json.dish_story.cooked_order_count, 1);
  assert.equal(guestDishStoryBefore.json.dish_story.memory_count, 0);

  // 2) MealEvent flow -> confirm -> complete -> capture memory -> visibility participants -> co-edit photo & note
  const futureDate = beijingDateOffset(2);
  const evRes = await api(`/api/kitchens/${kitchenId}/meal-events`, {
    method: 'POST',
    token: host.token,
    body: {
      title: '周末好友围炉局',
      eventDate: futureDate,
      eventTime: '19:00',
      inviteFriendIds: [guest.user.id],
      initialDishIds: [dishId],
    },
  });
  assert.equal(evRes.status, 201);
  const eventId = evRes.json.event.id;
  assert.equal(
    (
      await api(`/api/meal-events/${eventId}/confirm-menu`, {
        method: 'POST',
        token: host.token,
        body: { items: [{ dishId, dishName: '慢炖红烧肉', portions: 2 }] },
      })
    ).status,
    200,
  );
  assert.equal((await api(`/api/meal-events/${eventId}/complete`, { method: 'POST', token: host.token })).status, 200);

  const capEv = await api(`/api/memories/from-meal-event/${eventId}`, {
    method: 'POST',
    token: host.token,
    body: { mood: '欢聚' }, // omits visibility -> must default to 'private'
  });
  assert.equal(capEv.status, 201);
  assert.equal(capEv.json.memory.visibility, 'private');
  const eventMemId = capEv.json.memory.id;

  // Still private: guest cannot view yet
  assert.equal((await api(`/api/memories/${eventMemId}`, { token: guest.token })).status, 403);

  // Host switches visibility -> 'participants'
  const visPatch = await api(`/api/memories/${eventMemId}`, {
    method: 'PATCH',
    token: host.token,
    body: { visibility: 'participants', story: '围炉聊天到深夜' },
  });
  assert.equal(visPatch.status, 200);
  assert.equal(visPatch.json.memory.visibility, 'participants');

  // Participant can now view, upload photo to R2, add photo & tasting note; non-participant friend still blocked (403)
  assert.equal((await api(`/api/memories/${eventMemId}`, { token: guest.token })).status, 200);
  assert.equal((await api(`/api/memories/${eventMemId}`, { token: friendOnly.token })).status, 403);
  assert.equal((await api(`/api/memories/${eventMemId}`, { token: outsider.token })).status, 403);

  // Guest uploads a tiny PNG via /api/images/upload?kind=memory
  const pngBytes = new Uint8Array([137, 80, 78, 71, 13, 10, 26, 10, 0, 0, 0, 13]);
  const upRes = await worker.fetch('/api/images/upload?kind=memory&filename=table.png', {
    method: 'POST',
    headers: { Authorization: `Bearer ${guest.token}` },
    body: pngBytes,
  });
  assert.equal(upRes.status, 201);
  const { path: guestPhotoPath } = await upRes.json();
  assert.ok(guestPhotoPath.startsWith(`${guest.user.id}/memories/`));

  // Cross-user R2 path injection must fail (host cannot attach guest's unowned key)
  const stealRes = await api(`/api/memories/${eventMemId}/photos`, {
    method: 'POST',
    token: host.token,
    body: { imagePath: guestPhotoPath, caption: 'stolen' },
  });
  assert.equal(stealRes.status, 403);

  // Guest attaches own photo & note cleanly
  const addPhoto = await api(`/api/memories/${eventMemId}/photos`, {
    method: 'POST',
    token: guest.token,
    body: { imagePath: guestPhotoPath, caption: '红烧肉亮晶晶！', dishId },
  });
  assert.equal(addPhoto.status, 201);

  const addNote = await api(`/api/memories/${eventMemId}/notes`, {
    method: 'POST',
    token: guest.token,
    body: { content: '肥而不腻，配米饭绝了！' },
  });
  assert.equal(addNote.status, 201);

  // 3) Dish story update & read (real stats + collaborative photo visible to participant)
  const storyPatch = await api(`/api/dishes/${dishId}/story`, {
    method: 'PATCH',
    token: host.token,
    body: { story: '外婆传下来的焦糖炒色手法，小火慢炖 90 分钟。' },
  });
  assert.equal(storyPatch.status, 200);
  // Guest cannot edit dish story
  assert.equal(
    (
      await api(`/api/dishes/${dishId}/story`, {
        method: 'PATCH',
        token: guest.token,
        body: { story: 'hack' },
      })
    ).status,
    403,
  );

  const guestDishStoryAfter = await api(`/api/dishes/${dishId}/story`, { token: guest.token });
  assert.equal(guestDishStoryAfter.status, 200);
  assert.equal(guestDishStoryAfter.json.dish_story.story, '外婆传下来的焦糖炒色手法，小火慢炖 90 分钟。');
  assert.equal(guestDishStoryAfter.json.dish_story.cooked_order_count, 2); // order + completed meal event order
  assert.equal(guestDishStoryAfter.json.dish_story.memory_count, 1); // only the participants-visible event memory!
  assert.equal(guestDishStoryAfter.json.dish_story.photo_paths.length, 1);

  // 4) Switch visibility -> 'friends' lets friendOnly see it, then blocking revokes immediately
  assert.equal(
    (
      await api(`/api/memories/${eventMemId}`, {
        method: 'PATCH',
        token: host.token,
        body: { visibility: 'friends' },
      })
    ).status,
    200,
  );
  assert.equal((await api(`/api/memories/${eventMemId}`, { token: friendOnly.token })).status, 200);
  assert.equal((await api(`/api/memories/${eventMemId}`, { token: outsider.token })).status, 403);

  // Host blocks friendOnly -> friendOnly immediately loses access
  assert.equal(
    (
      await api('/api/users/block', {
        method: 'POST',
        token: host.token,
        body: { userId: friendOnly.user.id },
      })
    ).status,
    200,
  );
  assert.equal((await api(`/api/memories/${eventMemId}`, { token: friendOnly.token })).status, 403);

  // 5) Annual & monthly summary returns real aggregated statistics
  const year = today.slice(0, 4);
  const sumRes = await api(`/api/memories/summary?year=${year}`, { token: host.token });
  assert.equal(sumRes.status, 200);
  assert.equal(sumRes.json.summary.total_meals, 2);
  assert.equal(sumRes.json.summary.unique_dishes_count, 1);
  assert.equal(sumRes.json.summary.total_photos, 1);
  assert.equal(sumRes.json.summary.total_notes, 1);
  assert.equal(sumRes.json.summary.top_dishes[0].dish_name, '慢炖红烧肉');
  assert.equal(sumRes.json.summary.top_dishes[0].count, 2);
  assert.equal(sumRes.json.summary.top_companions[0].display_name, '饭友阿明');

  // Filtering by kitchenId & dishId works
  const filtered = await api(`/api/memories?kitchenId=${kitchenId}&dishId=${dishId}`, { token: host.token });
  assert.equal(filtered.status, 200);
  assert.equal(filtered.json.memories.length, 2);
});
