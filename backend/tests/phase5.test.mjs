import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { unstable_dev } from 'wrangler';

const persistDir = mkdtempSync(join(tmpdir(), 'tablekin-d1-p5-test-'));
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

test('Phase 5 independent friendships, visit kitchens, dish wishes, treat invitations, reactions, feed, and block/report enforcement', async () => {
  const alice = (
    await api('/auth/signup', {
      method: 'POST',
      body: { email: 'alice-p5@example.com', password: 'password123', displayName: '阿明' },
    })
  ).json;
  const bob = (
    await api('/auth/signup', {
      method: 'POST',
      body: { email: 'bob-p5@example.com', password: 'password123', displayName: '小雨' },
    })
  ).json;
  const stranger = (
    await api('/auth/signup', {
      method: 'POST',
      body: { email: 'stranger-p5@example.com', password: 'password123', displayName: '路人' },
    })
  ).json;

  // Alice creates a private kitchen and a signature dish
  const kitchen = (
    await api('/api/kitchens', {
      method: 'POST',
      token: alice.token,
      body: { name: '阿明深夜小馆', inventoryMode: 'light' },
    })
  ).json.kitchen;
  const dish = (
    await api(`/api/kitchens/${kitchen.id}/dishes`, {
      method: 'POST',
      token: alice.token,
      body: { name: '秘制红烧肉', isSignature: true },
    })
  ).json.dish;

  // Before becoming friends, Bob & Stranger CANNOT view Alice's private kitchen
  assert.equal((await api(`/api/kitchens/${kitchen.id}/dishes`, { token: bob.token })).status, 403);
  assert.equal((await api(`/api/kitchens/${kitchen.id}/dishes`, { token: stranger.token })).status, 403);

  // 1. Independent Friendship flow via personal friend code
  const aliceCode = (await api('/api/friends/my-code', { token: alice.token })).json.friend_code;
  assert.ok(aliceCode && aliceCode.length >= 6);

  const reqRes = await api('/api/friends/request', {
    method: 'POST',
    token: bob.token,
    body: { friendCode: aliceCode, note: '我是小雨，周末来蹭饭' },
  });
  assert.equal(reqRes.status, 201);
  const friendshipId = reqRes.json.id;

  const aliceFriendsBefore = (await api('/api/friends', { token: alice.token })).json;
  assert.equal(aliceFriendsBefore.incoming_requests.length, 1);

  const acceptFriend = await api(`/api/friends/${friendshipId}/respond`, {
    method: 'POST',
    token: alice.token,
    body: { action: 'accept' },
  });
  assert.equal(acceptFriend.status, 200);
  assert.equal(acceptFriend.json.status, 'accepted');

  // 2. Visit Friends' Kitchens ("串门") immediately exposes Alice's kitchen to Bob (without kitchen invite code!)
  const visitBob = (await api('/api/social/visit-kitchens', { token: bob.token })).json;
  assert.equal(visitBob.friend_kitchens.length, 1);
  assert.equal(visitBob.friend_kitchens[0].id, kitchen.id);

  // Stranger still cannot visit!
  const visitStranger = (await api('/api/social/visit-kitchens', { token: stranger.token })).json;
  assert.equal(visitStranger.friend_kitchens.length, 0);

  // 3. Dish Reactions (like, favorite, yummy) + Favorites list
  const likeToggle = await api(`/api/dishes/${dish.id}/reactions/toggle`, {
    method: 'POST',
    token: bob.token,
    body: { kind: 'like' },
  });
  assert.equal(likeToggle.status, 200);
  assert.equal(likeToggle.json.active, true);
  assert.equal(likeToggle.json.counts.like, 1);

  await api(`/api/dishes/${dish.id}/reactions/toggle`, {
    method: 'POST',
    token: bob.token,
    body: { kind: 'favorite' },
  });
  const favs = (await api('/api/social/favorites', { token: bob.token })).json;
  assert.equal(favs.dishes.length, 1);
  assert.equal(favs.dishes[0].id, dish.id);

  // 4. Dish Wish Pool: Bob makes a custom wish -> Alice accepts and converts to a draft dish!
  const wishRes = await api(`/api/kitchens/${kitchen.id}/wishes`, {
    method: 'POST',
    token: bob.token,
    body: { dishName: '手打虾滑汤', note: '天冷了想喝热乎的', preferredDate: beijingDateOffset(2) },
  });
  assert.equal(wishRes.status, 201);
  const wishId = wishRes.json.wish.id;

  // Guest/friend cannot respond to wishes
  assert.equal(
    (
      await api(`/api/wishes/${wishId}/respond`, {
        method: 'POST',
        token: bob.token,
        body: { action: 'accept' },
      })
    ).status,
    403,
  );

  // Alice accepts wish and converts it to a new menu draft dish + reservation order
  const respondWish = await api(`/api/wishes/${wishId}/respond`, {
    method: 'POST',
    token: alice.token,
    body: {
      action: 'accept',
      reply: '安排！周末给你做',
      convertToDish: true,
      convertToReservation: true,
      orderDate: beijingDateOffset(2),
      mealTimeStart: '19:00',
    },
  });
  assert.equal(respondWish.status, 200);
  assert.equal(respondWish.json.wish.status, 'accepted');
  assert.ok(respondWish.json.wish.created_dish_id > 0);
  assert.ok(respondWish.json.wish.created_order_id > 0);

  // 5. Treat Invitations: Alice sends invitation to Bob -> Bob RSVPs accepted!
  const treatRes = await api(`/api/kitchens/${kitchen.id}/treat-invitations`, {
    method: 'POST',
    token: alice.token,
    body: {
      inviteeId: bob.user.id,
      title: '周六晚上来我家吃红烧肉',
      message: '带好胃口就行，酒水我准备好了',
      mealDate: beijingDateOffset(3),
      mealTime: '19:00',
      recommendedDishIds: [dish.id],
    },
  });
  assert.equal(treatRes.status, 201);
  const invId = treatRes.json.invitation.id;
  assert.deepEqual(treatRes.json.invitation.recommended_dish_names, ['秘制红烧肉']);

  const rsvpRes = await api(`/api/treat-invitations/${invId}/rsvp`, {
    method: 'POST',
    token: bob.token,
    body: { status: 'accepted', note: '一定准时到，我带草莓！' },
  });
  assert.equal(rsvpRes.status, 200);
  assert.equal(rsvpRes.json.invitation.status, 'accepted');

  // 6. Bounded Acquaintance Activity Feed
  const feedBob = (await api('/api/social/feed', { token: bob.token })).json;
  assert.ok(feedBob.events.length >= 2 && feedBob.events.length <= 20);
  const feedStranger = (await api('/api/social/feed', { token: stranger.token })).json;
  assert.equal(feedStranger.events.length, 0);

  // 7. Report & Block enforcement: Alice blocks Bob -> friendship severed, Bob loses kitchen access immediately!
  const reportRes = await api('/api/users/report', {
    method: 'POST',
    token: alice.token,
    body: { targetUserId: bob.user.id, reason: '骚扰测试', detail: '自动化测试举报记录' },
  });
  assert.equal(reportRes.status, 201);

  const blockRes = await api('/api/users/block', {
    method: 'POST',
    token: alice.token,
    body: { userId: bob.user.id },
  });
  assert.equal(blockRes.status, 200);

  // Bob is immediately blocked from viewing Alice's kitchen and disappears from friend kitchens & feed
  assert.equal((await api(`/api/kitchens/${kitchen.id}/dishes`, { token: bob.token })).status, 403);
  const visitBobAfterBlock = (await api('/api/social/visit-kitchens', { token: bob.token })).json;
  assert.equal(visitBobAfterBlock.friend_kitchens.length, 0);
  assert.equal(visitBobAfterBlock.joined_kitchens.length, 0);
});
