import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { unstable_dev } from 'wrangler';

const persistDir = mkdtempSync(join(tmpdir(), 'tablekin-d1-p4-test-'));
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

test('Phase 4 three inventory modes, future reservation shortage-allow & release/consume, recommendations, and safe procurement merge', async () => {
  const owner = (
    await api('/auth/signup', {
      method: 'POST',
      body: { email: 'p4-owner@example.com', password: 'password123', displayName: '主厨' },
    })
  ).json;
  const guest = (
    await api('/auth/signup', {
      method: 'POST',
      body: { email: 'p4-guest@example.com', password: 'password123', displayName: '食客' },
    })
  ).json;

  // Create kitchen in light mode initially
  const kRes = await api('/api/kitchens', {
    method: 'POST',
    token: owner.token,
    body: { name: '备菜小馆', inventoryMode: 'light' },
  });
  assert.equal(kRes.status, 201);
  const kitchenId = kRes.json.kitchen.id;
  assert.equal(kRes.json.kitchen.inventory_mode, 'light');
  assert.equal(kRes.json.kitchen.link_ingredients, false);

  // Invite guest
  const invRes = await api(`/api/kitchens/${kitchenId}/invites`, {
    method: 'POST',
    token: owner.token,
    body: { role: 'guest' },
  });
  await api('/api/kitchens/join', {
    method: 'POST',
    token: guest.token,
    body: { code: invRes.json.invite.code, nickname: '好友' },
  });

  // RBAC: guest cannot access prep recommendations or shopping list
  assert.equal(
    (await api(`/api/kitchens/${kitchenId}/prep/recommendations`, { token: guest.token })).status,
    403,
  );
  assert.equal(
    (await api(`/api/kitchens/${kitchenId}/shopping-list`, { token: guest.token })).status,
    403,
  );

  // Create 3 dishes
  const dishA = (
    await api(`/api/kitchens/${kitchenId}/dishes`, {
      method: 'POST',
      token: owner.token,
      body: { name: '红烧肉', isSignature: true, prepStatus: 'ready' },
    })
  ).json.dish;
  const dishB = (
    await api(`/api/kitchens/${kitchenId}/dishes`, {
      method: 'POST',
      token: owner.token,
      body: { name: '番茄炒蛋', prepStatus: 'need_buy' },
    })
  ).json.dish;
  const dishC = (
    await api(`/api/kitchens/${kitchenId}/dishes`, {
      method: 'POST',
      token: owner.token,
      body: { name: '蒜蓉西兰花', prepStatus: 'ready' },
    })
  ).json.dish;

  // Light mode prep recommendations classify ready vs need_buy
  const lightRec = await api(`/api/kitchens/${kitchenId}/prep/recommendations`, { token: owner.token });
  assert.equal(lightRec.status, 200);
  assert.equal(lightRec.json.inventory_mode, 'light');
  assert.equal(lightRec.json.can_make_now.length, 2);
  assert.equal(lightRec.json.need_buy.length, 1);

  // Quick toggle dishB prep_status to 'reservation'
  const prepPatch = await api(`/api/dishes/${dishB.id}/prep-status`, {
    method: 'PATCH',
    token: owner.token,
    body: { prepStatus: 'reservation' },
  });
  assert.equal(prepPatch.status, 200);
  assert.equal(prepPatch.json.dish.prep_status, 'reservation');

  // Add ingredients: pork (500g, expiring tomorrow), egg (2个, in_stock), tomato (0个, out), broccoli (1颗, out)
  // Plus a second pork ingredient with incompatible unit ('条') to test safe unmerged procurement!
  const tomorrow = beijingDateOffset(1);
  const in3Days = beijingDateOffset(3);
  const porkG = (
    await api(`/api/kitchens/${kitchenId}/ingredients`, {
      method: 'POST',
      token: owner.token,
      body: { name: '五花肉', unit: 'g', initialStock: 500, expiresAt: tomorrow },
    })
  ).json.ingredient;
  const porkStrip = (
    await api(`/api/kitchens/${kitchenId}/ingredients`, {
      method: 'POST',
      token: owner.token,
      body: { name: '五花肉', unit: '条', initialStock: 0 },
    })
  ).json.ingredient;
  const tomato = (
    await api(`/api/kitchens/${kitchenId}/ingredients`, {
      method: 'POST',
      token: owner.token,
      body: { name: '番茄', unit: '个', initialStock: 0 },
    })
  ).json.ingredient;
  const egg = (
    await api(`/api/kitchens/${kitchenId}/ingredients`, {
      method: 'POST',
      token: owner.token,
      body: { name: '鸡蛋', unit: '个', initialStock: 6 },
    })
  ).json.ingredient;

  // Link recipes: dishA needs 400g porkG; dishB needs 2 tomato + 3 egg; dishC needs 1 porkStrip
  await api(`/api/dishes/${dishA.id}/ingredients`, {
    method: 'PUT',
    token: owner.token,
    body: { rows: [{ ingredientId: porkG.id, amount: 400 }] },
  });
  await api(`/api/dishes/${dishB.id}/ingredients`, {
    method: 'PUT',
    token: owner.token,
    body: { rows: [{ ingredientId: tomato.id, amount: 2 }, { ingredientId: egg.id, amount: 3 }] },
  });
  await api(`/api/dishes/${dishC.id}/ingredients`, {
    method: 'PUT',
    token: owner.token,
    body: { rows: [{ ingredientId: porkStrip.id, amount: 1 }] },
  });

  // Switch to SMART mode: toggle ingredient qualitative status & verify smart recommendations
  const smartSwitch = await api(`/api/kitchens/${kitchenId}/inventory-mode`, {
    method: 'PATCH',
    token: owner.token,
    body: { inventoryMode: 'smart' },
  });
  assert.equal(smartSwitch.status, 200);
  assert.equal(smartSwitch.json.kitchen.inventory_mode, 'smart');

  const stPatch = await api(`/api/ingredients/${tomato.id}/status`, {
    method: 'PATCH',
    token: owner.token,
    body: { stockStatus: 'out' },
  });
  assert.equal(stPatch.status, 200);
  assert.equal(stPatch.json.ingredient.stock_status, 'out');

  const smartRec = await api(`/api/kitchens/${kitchenId}/prep/recommendations`, { token: owner.token });
  assert.equal(smartRec.json.expiring_priority.length, 1); // dishA uses porkG expiring tomorrow!
  assert.equal(smartRec.json.expiring_priority[0].dish_name, '红烧肉');
  assert.equal(smartRec.json.almost_ready.length, 2); // dishB lacks tomato, dishC lacks porkStrip

  // Switch to EXACT mode to test future reservation shortage-allow, reservation locking, release & consume!
  await api(`/api/kitchens/${kitchenId}/inventory-mode`, {
    method: 'PATCH',
    token: owner.token,
    body: { inventoryMode: 'exact' },
  });

  // 1) Guest places a FUTURE reservation (in 3 days) for 2x dishA (needs 800g porkG; stock is 500g -> short 300g!)
  const futureOrder1 = (
    await api('/api/orders', {
      method: 'POST',
      token: guest.token,
      body: {
        kitchenId,
        items: [{ dishId: dishA.id, dishName: dishA.name, quantity: 2 }],
        dinerName: '好友',
        orderDate: in3Days,
        mealTimeType: 'point',
        mealTimeStart: '19:00',
      },
    })
  ).json.order;

  // Accept future order -> MUST SUCCEED despite shortage! Reserves 500g (if not expired) or sends to shopping list.
  // Note: porkG expires tomorrow (< in3Days), so available for in3Days is 0 -> full 800g added to shopping list!
  // Let's also extend porkG expiry to +10 days so we test partial reserve (500g) + partial shortfall (300g)!
  await api(`/api/ingredients/${porkG.id}`, {
    method: 'PATCH',
    token: owner.token,
    body: { expiresAt: beijingDateOffset(10) },
  });

  const accFuture1 = await api(`/api/orders/${futureOrder1.id}/accept`, {
    method: 'POST',
    token: owner.token,
  });
  assert.equal(accFuture1.status, 200);
  assert.equal(accFuture1.json.ok, true);
  assert.equal(accFuture1.json.is_reservation, true);
  assert.equal(accFuture1.json.reserved_count, 1);
  assert.equal(accFuture1.json.shopping_added, 1);

  // Verify ingredient stock is STILL 500g, while reserved_stock is 500g (not double-deducted yet!)
  const ingsAfterReserve = (await api(`/api/kitchens/${kitchenId}/ingredients`, { token: owner.token })).json
    .ingredients;
  const porkAfterRes = ingsAfterReserve.find((i) => i.id === porkG.id);
  assert.equal(porkAfterRes.stock, 500);
  assert.equal(porkAfterRes.reserved_stock, 500);

  // Verify an INSTANT order today for dishA (needs 400g) is BLOCKED because 500g is reserved for futureOrder1!
  const instantOrder = (
    await api('/api/orders', {
      method: 'POST',
      token: guest.token,
      body: {
        kitchenId,
        items: [{ dishId: dishA.id, dishName: dishA.name, quantity: 1 }],
        dinerName: '好友',
        orderDate: beijingDateOffset(0),
        mealTimeType: 'asap',
      },
    })
  ).json.order;
  const accInstantBlocked = await api(`/api/orders/${instantOrder.id}/accept`, {
    method: 'POST',
    token: owner.token,
  });
  assert.equal(accInstantBlocked.status, 200);
  assert.equal(accInstantBlocked.json.ok, false);
  assert.equal(accInstantBlocked.json.problems[0].stock, 0);

  // 2) Release futureOrder1 -> reservation released back to 0!
  const relRes = await api(`/api/orders/${futureOrder1.id}/release`, {
    method: 'POST',
    token: owner.token,
    body: { reason: '改期了' },
  });
  assert.equal(relRes.status, 200);
  assert.equal(relRes.json.released_reservations, 1);

  const ingsAfterRelease = (await api(`/api/kitchens/${kitchenId}/ingredients`, { token: owner.token })).json
    .ingredients;
  assert.equal(ingsAfterRelease.find((i) => i.id === porkG.id).reserved_stock, 0);
  assert.equal(ingsAfterRelease.find((i) => i.id === porkG.id).stock, 500);

  // 3) Place TWO new future orders (dishA + dishC) to verify multi-order procurement & safe unit separation!
  // Order 2: 2x dishA (needs 800g porkG; stock 500g -> reserves 500g, shortfall 300g)
  const futureOrder2 = (
    await api('/api/orders', {
      method: 'POST',
      token: guest.token,
      body: {
        kitchenId,
        items: [{ dishId: dishA.id, dishName: dishA.name, quantity: 2 }],
        dinerName: '好友A',
        orderDate: in3Days,
        mealTimeType: 'point',
        mealTimeStart: '18:00',
      },
    })
  ).json.order;
  await api(`/api/orders/${futureOrder2.id}/accept`, { method: 'POST', token: owner.token });

  // Order 3 (pending): 1x dishA (400g porkG) + 2x dishC (2 条 porkStrip)
  await api('/api/orders', {
    method: 'POST',
    token: guest.token,
    body: {
      kitchenId,
      items: [
        { dishId: dishA.id, dishName: dishA.name, quantity: 1 },
        { dishId: dishC.id, dishName: dishC.name, quantity: 2 },
      ],
      dinerName: '好友B',
      orderDate: in3Days,
      mealTimeType: 'point',
      mealTimeStart: '19:30',
    },
  });

  // Generate multi-order procurement list -> porkG (300g + 400g + 400g from pending instantOrder = 1.1kg)
  // AND porkStrip (2 条) MUST NOT be force-merged with porkG! Both marked unit_unmerged: true!
  const genShop = await api(`/api/kitchens/${kitchenId}/shopping-list/generate`, {
    method: 'POST',
    token: owner.token,
    body: {},
  });
  assert.equal(genShop.status, 201);
  const porkItems = genShop.json.merged_order_needs.filter((i) => i.name === '五花肉');
  assert.equal(porkItems.length, 2, 'Incompatible units (g vs 条) must NEVER be force-merged');
  assert.ok(porkItems.every((i) => i.unit_unmerged === true));

  // Check off a shopping item with restock: true -> adds to pantry stock!
  const shopItemPorkG = genShop.json.items.find((i) => i.ingredient_id === porkG.id);
  assert.ok(shopItemPorkG);
  const checkOff = await api(`/api/shopping-list/items/${shopItemPorkG.id}`, {
    method: 'PATCH',
    token: owner.token,
    body: { checked: true, amount: 300, restock: true },
  });
  assert.equal(checkOff.status, 200);
  assert.equal(checkOff.json.restocked, true);

  // Stock is now 500 + 300 = 800g; Finish futureOrder2 -> consumes its 500g reservation -> stock becomes 300g!
  const finRes = await api(`/api/orders/${futureOrder2.id}/finish`, {
    method: 'POST',
    token: owner.token,
  });
  assert.equal(finRes.status, 200);
  assert.equal(finRes.json.consumed_reservations, 1);

  const ingsAfterFinish = (await api(`/api/kitchens/${kitchenId}/ingredients`, { token: owner.token })).json
    .ingredients;
  const finalPork = ingsAfterFinish.find((i) => i.id === porkG.id);
  assert.equal(finalPork.stock, 300);
  assert.equal(finalPork.reserved_stock, 0);

  // Calling finish again is idempotent and does NOT double-deduct
  const finAgain = await api(`/api/orders/${futureOrder2.id}/finish`, {
    method: 'POST',
    token: owner.token,
  });
  assert.equal(finAgain.status, 200);
  const ingsAfterSecondFinish = (await api(`/api/kitchens/${kitchenId}/ingredients`, { token: owner.token })).json
    .ingredients;
  assert.equal(ingsAfterSecondFinish.find((i) => i.id === porkG.id).stock, 300);

  // Both reservations can be accepted, but only 300g remain across the two orders.
  const reserve = async () => {
    const placed = await api('/api/orders', {
      method: 'POST', token: guest.token,
      body: { kitchenId, items: [{dishId: dishA.id, quantity: 1}], orderDate: tomorrow,
        mealTimeType: 'point', mealTimeStart: '18:30' },
    });
    assert.equal(placed.status, 201);
    return placed.json.order.id;
  };
  const ids = await Promise.all([reserve(), reserve()]);
  const act = (id, action) => api(`/api/orders/${id}/${action}`, {method: 'POST', token: owner.token});
  const accepts = await Promise.all(ids.map(id => act(id, 'accept')));
  assert.ok(accepts.every(result => result.json.ok));
  const pantry = async () => (await api(`/api/kitchens/${kitchenId}/ingredients`, {token: owner.token}))
    .json.ingredients.find(i => i.id === porkG.id);
  assert.equal((await pantry()).reserved_stock, 300);

  const activeId = ids[accepts.findIndex(result => result.json.reserved_count > 0)];
  const [release, finish] = await Promise.all([act(activeId, 'release'), act(activeId, 'finish')]);
  assert.equal([release, finish].filter(r => r.status === 200).length, 1);
  assert.equal((await pantry()).stock, release.status === 200 ? 300 : 0);
  assert.equal((await pantry()).reserved_stock, 0);
});
