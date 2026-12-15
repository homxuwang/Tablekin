import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { unstable_dev } from 'wrangler';

const persistDir = mkdtempSync(join(tmpdir(), 'tablekin-d1-household-test-'));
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
      JWT_SECRET: 'test-jwt-secret-for-household-diners-profiles',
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

test('Household non-app diners & member dietary rules respect kitchen RBAC', async () => {
  const owner = await registerUser('owner@household.test', '主厨阿明');
  const guest = await registerUser('guest@household.test', '食客小周');
  const outsider = await registerUser('outsider@household.test', '路人甲');

  const kRes = await api('/api/kitchens', {
    method: 'POST',
    token: owner.token,
    body: { name: '家庭小灶' },
  });
  assert.equal(kRes.status, 201);
  const kitchenId = kRes.json.kitchen.id;

  // Create guest invite and let guest join
  const invRes = await api(`/api/kitchens/${kitchenId}/invites`, {
    method: 'POST',
    token: owner.token,
    body: { role: 'guest' },
  });
  assert.equal(invRes.status, 201);
  const joinRes = await api('/api/kitchens/join', {
    method: 'POST',
    token: guest.token,
    body: { code: invRes.json.invite.code },
  });
  assert.equal(joinRes.status, 200);

  // Outsider cannot read or write household profiles
  assert.equal(
    (await api(`/api/kitchens/${kitchenId}/household-profiles`, { token: outsider.token })).status,
    403,
  );

  // Owner adds a non-app family diner (e.g. Grandma who doesn't install the app)
  const grandmaRes = await api(`/api/kitchens/${kitchenId}/household-profiles`, {
    method: 'POST',
    token: owner.token,
    body: {
      name: '奶奶',
      relationLabel: '长辈',
      foodRules: ['不吃辣', '少盐少油', '不吃辣'], // duplicate deduplicated
      note: '晚上炖菜软烂一点',
    },
  });
  assert.equal(grandmaRes.status, 201);
  assert.equal(grandmaRes.json.profile.is_non_app, true);
  assert.deepEqual(grandmaRes.json.profile.food_rules, ['不吃辣', '少盐少油']);

  // Guest cannot create non-app diners or edit Grandma
  assert.equal(
    (
      await api(`/api/kitchens/${kitchenId}/household-profiles`, {
        method: 'POST',
        token: guest.token,
        body: { name: '小宝', foodRules: ['花生过敏'] },
      })
    ).status,
    403,
  );
  assert.equal(
    (
      await api(`/api/household-profiles/${grandmaRes.json.profile.id}`, {
        method: 'PATCH',
        token: guest.token,
        body: { foodRules: [] },
      })
    ).status,
    403,
  );

  // Guest CAN set their own member dietary rules
  const membersRes = await api(`/api/kitchens/${kitchenId}/members`, { token: guest.token });
  const guestMember = membersRes.json.members.find((m) => m.user_id === guest.user.id);
  assert.ok(guestMember);

  const selfRuleRes = await api(`/api/kitchens/${kitchenId}/household-profiles`, {
    method: 'POST',
    token: guest.token,
    body: {
      memberId: guestMember.id,
      foodRules: ['不吃香菜', '海鲜过敏'],
    },
  });
  assert.equal(selfRuleRes.status, 201);
  assert.equal(selfRuleRes.json.profile.is_non_app, false);
  assert.equal(selfRuleRes.json.profile.member_id, guestMember.id);

  // Upsert same memberId updates in place without creating duplicate
  const selfRuleUpdate = await api(`/api/kitchens/${kitchenId}/household-profiles`, {
    method: 'POST',
    token: guest.token,
    body: {
      memberId: guestMember.id,
      foodRules: ['不吃香菜'],
      note: '微辣可以',
    },
  });
  assert.equal(selfRuleUpdate.status, 200);
  assert.deepEqual(selfRuleUpdate.json.profile.food_rules, ['不吃香菜']);

  // Listing returns both member profile and non-app diner
  const listRes = await api(`/api/kitchens/${kitchenId}/household-profiles`, { token: owner.token });
  assert.equal(listRes.status, 200);
  assert.equal(listRes.json.profiles.length, 2);

  // Owner updates and deletes non-app diner
  const patchGrandma = await api(`/api/household-profiles/${grandmaRes.json.profile.id}`, {
    method: 'PATCH',
    token: owner.token,
    body: { foodRules: ['不吃辣', '花生过敏'] },
  });
  assert.equal(patchGrandma.status, 200);
  assert.deepEqual(patchGrandma.json.profile.food_rules, ['不吃辣', '花生过敏']);

  const delGrandma = await api(`/api/household-profiles/${grandmaRes.json.profile.id}`, {
    method: 'DELETE',
    token: owner.token,
  });
  assert.equal(delGrandma.status, 200);
});
