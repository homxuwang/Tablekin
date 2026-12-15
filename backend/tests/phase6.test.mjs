import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { unstable_dev } from 'wrangler';

const persistDir = mkdtempSync(join(tmpdir(), 'tablekin-d1-p6-test-'));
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

test('Phase 6 MealEvent voting, idempotent menu confirm with Phase 4 reservation/procurement reuse, tasks, complete & cancel', async () => {
  const host = (
    await api('/auth/signup', {
      method: 'POST',
      body: { email: 'p6-host@example.com', password: 'password123', displayName: '主厨阿明' },
    })
  ).json;
  const friend1 = (
    await api('/auth/signup', {
      method: 'POST',
      body: { email: 'p6-f1@example.com', password: 'password123', displayName: '小雨' },
    })
  ).json;
  const friend2 = (
    await api('/auth/signup', {
      method: 'POST',
      body: { email: 'p6-f2@example.com', password: 'password123', displayName: '老陈' },
    })
  ).json;
  const outsider = (
    await api('/auth/signup', {
      method: 'POST',
      body: { email: 'p6-out@example.com', password: 'password123', displayName: '路人' },
    })
  ).json;

  // Create kitchen in exact mode with 1 dish & 1 ingredient (pork 600g; recipe needs 400g/portion)
  const kitchen = (
    await api('/api/kitchens', {
      method: 'POST',
      token: host.token,
      body: { name: '阿明聚餐小馆', inventoryMode: 'exact' },
    })
  ).json.kitchen;
  const dishA = (
    await api(`/api/kitchens/${kitchen.id}/dishes`, {
      method: 'POST',
      token: host.token,
      body: { name: '招牌红烧肉', isSignature: true },
    })
  ).json.dish;
  const pork = (
    await api(`/api/kitchens/${kitchen.id}/ingredients`, {
      method: 'POST',
      token: host.token,
      body: { name: '五花肉', unit: 'g', initialStock: 600 },
    })
  ).json.ingredient;
  await api(`/api/dishes/${dishA.id}/ingredients`, {
    method: 'PUT',
    token: host.token,
    body: { rows: [{ ingredientId: pork.id, amount: 400 }] },
  });

  // 1. Host creates a MealEvent inviting friend1 directly + initial candidate dishA
  const evRes = await api(`/api/kitchens/${kitchen.id}/meal-events`, {
    method: 'POST',
    token: host.token,
    body: {
      title: '周六晚上的火锅与硬菜局',
      description: '庆祝搬新家，欢迎自带酒水',
      eventDate: beijingDateOffset(3),
      eventTime: '19:00',
      locationNote: '我家客厅大长桌',
      inviteFriendIds: [friend1.user.id],
      initialDishIds: [dishA.id],
    },
  });
  assert.equal(evRes.status, 201);
  const eventId = evRes.json.event.id;
  const eventCode = evRes.json.event.code;
  assert.equal(evRes.json.event.status, 'voting');
  assert.equal(evRes.json.candidates.length, 1);

  // Outsider cannot view the private meal event
  assert.equal((await api(`/api/meal-events/${eventId}`, { token: outsider.token })).status, 403);

  // Friend2 joins via shareable event code
  const joinRes = await api('/api/meal-events/join', {
    method: 'POST',
    token: friend2.token,
    body: { code: eventCode, displayName: '老陈' },
  });
  assert.equal(joinRes.status, 200);
  assert.equal(joinRes.json.participants.length, 3);

  const respond = (rsvpStatus) => api(`/api/meal-events/${eventId}/rsvp`, {
    method: 'POST', token: friend2.token, body: { rsvpStatus, dietaryNote: 'No peanuts' },
  });
  const noteFor = async (viewer) => {
    const detail = await api(`/api/meal-events/${eventId}`, { token: viewer.token });
    return detail.json.participants.find(p => p.user_id === friend2.user.id).dietary_note;
  };
  assert.equal((await respond('maybe')).status, 200);
  assert.equal(await noteFor(friend2), 'No peanuts');
  assert.equal(await noteFor(host), 'No peanuts');
  assert.equal(await noteFor(friend1), '');
  assert.equal((await respond('declined')).status, 200);
  assert.equal(await noteFor(host), '');
  assert.equal((await respond('going')).status, 200);

  // 2. Collaborative voting & custom candidate nomination
  const cand1Id = evRes.json.candidates[0].id;
  const v1 = await api(`/api/meal-events/${eventId}/candidates/${cand1Id}/vote`, {
    method: 'POST',
    token: friend1.token,
  });
  assert.equal(v1.status, 200);
  assert.equal(v1.json.vote_count, 1);

  const v2 = await api(`/api/meal-events/${eventId}/candidates/${cand1Id}/vote`, {
    method: 'POST',
    token: friend2.token,
  });
  assert.equal(v2.json.vote_count, 2);

  // Friend1 nominates a custom candidate dish
  const customCand = await api(`/api/meal-events/${eventId}/candidates`, {
    method: 'POST',
    token: friend1.token,
    body: { dishName: '手拍凉拌黄瓜', note: '解腻必备' },
  });
  assert.equal(customCand.status, 201);

  // 3. Collaborative Potluck Tasks (bring_drink / buy_ingredient)
  const taskRes = await api(`/api/meal-events/${eventId}/tasks`, {
    method: 'POST',
    token: host.token,
    body: { kind: 'bring_drink', title: '带两瓶起泡酒和草莓' },
  });
  assert.equal(taskRes.status, 201);
  const taskId = taskRes.json.task.id;

  const claimRes = await api(`/api/meal-events/${eventId}/tasks/${taskId}/claim`, {
    method: 'POST',
    token: friend1.token,
    body: {},
  });
  assert.equal(claimRes.status, 200);
  assert.equal(claimRes.json.status, 'claimed');

  const doneTask = await api(`/api/meal-events/${eventId}/tasks/${taskId}/toggle-done`, {
    method: 'POST',
    token: friend1.token,
  });
  assert.equal(doneTask.status, 200);
  assert.equal(doneTask.json.status, 'done');

  // Guest cannot confirm final menu (host/manager only)
  assert.equal(
    (
      await api(`/api/meal-events/${eventId}/confirm-menu`, {
        method: 'POST',
        token: friend1.token,
        body: { items: [{ dishId: dishA.id, dishName: dishA.name, portions: 2 }] },
      })
    ).status,
    403,
  );

  // 4. Host confirms final menu: 2 portions of dishA (needs 800g pork; stock is 600g -> reserves 600g + adds 200g to shopping list!)
  const confirmRes = await api(`/api/meal-events/${eventId}/confirm-menu`, {
    method: 'POST',
    token: host.token,
    body: {
      items: [
        { dishId: dishA.id, dishName: dishA.name, portions: 2 },
        { dishName: '手拍凉拌黄瓜', portions: 1, assignedToName: '老陈' },
      ],
    },
  });
  assert.equal(confirmRes.status, 200);
  assert.equal(confirmRes.json.event.status, 'confirmed');
  assert.ok(confirmRes.json.linked_order_id > 0);
  assert.equal(confirmRes.json.reserved_count, 1);
  assert.equal(confirmRes.json.shopping_added, 1);

  // Idempotency guard: confirming again MUST fail with 409 and never double-reserve
  const reconfirm = await api(`/api/meal-events/${eventId}/confirm-menu`, {
    method: 'POST',
    token: host.token,
    body: { items: [{ dishId: dishA.id, dishName: dishA.name, portions: 2 }] },
  });
  assert.equal(reconfirm.status, 409);
  assert.equal(reconfirm.json.error, 'meal_event_already_confirmed');

  // Verify pantry stock is still 600g with 600g reserved, and shopping list has 200g pork shortfall
  const ingsAfterConfirm = (await api(`/api/kitchens/${kitchen.id}/ingredients`, { token: host.token })).json
    .ingredients;
  assert.equal(ingsAfterConfirm[0].stock, 600);
  assert.equal(ingsAfterConfirm[0].reserved_stock, 600);

  const shopAfterConfirm = (await api(`/api/kitchens/${kitchen.id}/shopping-list`, { token: host.token })).json;
  assert.equal(shopAfterConfirm.items.length, 1);
  assert.equal(shopAfterConfirm.items[0].amount, 200);

  // 5. Complete meal event -> idempotently consumes 600g reservation -> stock becomes 0, reserved becomes 0
  const completeRes = await api(`/api/meal-events/${eventId}/complete`, {
    method: 'POST',
    token: host.token,
  });
  assert.equal(completeRes.status, 200);
  assert.equal(completeRes.json.consumed_reservations, 1);

  const ingsAfterComplete = (await api(`/api/kitchens/${kitchen.id}/ingredients`, { token: host.token })).json
    .ingredients;
  assert.equal(ingsAfterComplete[0].stock, 0);
  assert.equal(ingsAfterComplete[0].reserved_stock, 0);

  // Re-calling complete is idempotent (0 double-deduction)
  const completeAgain = await api(`/api/meal-events/${eventId}/complete`, {
    method: 'POST',
    token: host.token,
  });
  assert.equal(completeAgain.status, 200);
  assert.equal(completeAgain.json.consumed_reservations, 0);

  // 6. Test cancel path on a second confirmed event releases reservation cleanly
  await api(`/api/ingredients/${pork.id}/stock`, {
    method: 'POST',
    token: host.token,
    body: { mode: 'delta', value: 500 },
  });
  const ev2 = (
    await api(`/api/kitchens/${kitchen.id}/meal-events`, {
      method: 'POST',
      token: host.token,
      body: { title: '临时取消的聚餐', eventDate: beijingDateOffset(5) },
    })
  ).json.event;
  await api(`/api/meal-events/${ev2.id}/confirm-menu`, {
    method: 'POST',
    token: host.token,
    body: { items: [{ dishId: dishA.id, dishName: dishA.name, portions: 1 }] },
  });
  assert.equal(
    (await api(`/api/kitchens/${kitchen.id}/ingredients`, { token: host.token })).json.ingredients[0].reserved_stock,
    400,
  );
  const cancelEv2 = await api(`/api/meal-events/${ev2.id}/cancel`, {
    method: 'POST',
    token: host.token,
  });
  assert.equal(cancelEv2.status, 200);
  assert.equal(cancelEv2.json.released_reservations, 1);
  assert.equal(
    (await api(`/api/kitchens/${kitchen.id}/ingredients`, { token: host.token })).json.ingredients[0].reserved_stock,
    0,
  );
});
