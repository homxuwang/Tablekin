import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { unstable_dev } from 'wrangler';

const persistDir = mkdtempSync(join(tmpdir(), 'tablekin-d1-p8-test-'));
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
      JWT_SECRET: 'test-jwt-secret-for-phase8-themes-entitlements',
      REQUIRE_EMAIL_VERIFICATION: 'false',
      ENABLE_PUBLIC_KITCHENS: 'false',
      AI_DAILY_QUOTA: '50',
      ALLOW_SANDBOX_BILLING: 'true',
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

test('Phase 8 Theme Engine, server-side Entitlement gating, fail-closed billing, 4x AI quota & privacy-safe analytics', async () => {
  const alice = await registerUser('p8alice@example.com', '主厨爱丽丝');
  const bob = await registerUser('p8bob@example.com', '食客鲍勃');

  // 1) Theme catalog & free entitlement baseline
  const themesBefore = await api('/api/themes', { token: alice.token });
  assert.equal(themesBefore.status, 200);
  assert.equal(themesBefore.json.is_plus, false);
  assert.equal(themesBefore.json.themes.length, 6);
  const freeCount = themesBefore.json.themes.filter((t) => t.unlocked).length;
  assert.equal(freeCount, 3);

  const entBefore = await api('/api/entitlements/me', { token: alice.token });
  assert.equal(entBefore.status, 200);
  assert.equal(entBefore.json.entitlement.is_plus, false);
  assert.equal(entBefore.json.entitlement.ai_daily_quota, 50);
  assert.equal(entBefore.json.entitlement.features.core_features_always_free, true);

  // 2) Server-side Plus theme gate blocks free user from saving Plus theme
  const blockedCreate = await api('/api/kitchens', {
    method: 'POST',
    token: alice.token,
    body: { name: '手帐小馆', themeId: 'healing_journal' },
  });
  assert.equal(blockedCreate.status, 403);
  assert.equal(blockedCreate.json.error, 'entitlement_required');

  // Free theme works cleanly
  const okCreate = await api('/api/kitchens', {
    method: 'POST',
    token: alice.token,
    body: { name: '爱丽丝暖木小馆', themeId: 'warm_wood' },
  });
  assert.equal(okCreate.status, 201);
  const kitchenId = okCreate.json.kitchen.id;

  // PATCH to Plus theme also blocked for free user
  const blockedPatch = await api(`/api/kitchens/${kitchenId}`, {
    method: 'PATCH',
    token: alice.token,
    body: { themeId: 'french_patisserie' },
  });
  assert.equal(blockedPatch.status, 403);

  // 3) Fail-closed production IAP verification: apple_storekit rejects unconfigured provider (503)
  const failClosed = await api('/api/entitlements/verify-receipt', {
    method: 'POST',
    token: alice.token,
    body: {
      platform: 'apple_storekit',
      productId: 'tablejo_plus_yearly',
      transactionId: 'tx-forged-123',
      receiptData: 'fake-receipt',
    },
  });
  assert.equal(failClosed.status, 503);
  assert.equal(failClosed.json.error, 'billing_provider_not_configured');

  // 4) Sandbox verification upgrades Alice to Plus, unlocks all 6 themes & 4x AI daily quota (200)
  const verifyOk = await api('/api/entitlements/verify-receipt', {
    method: 'POST',
    token: alice.token,
    body: {
      platform: 'sandbox_dev',
      productId: 'tablejo_plus_yearly',
      transactionId: 'sandbox-tx-alice-001',
    },
  });
  assert.equal(verifyOk.status, 200);
  assert.equal(verifyOk.json.entitlement.is_plus, true);
  assert.equal(verifyOk.json.entitlement.ai_daily_quota, 200);

  // Cross-account transaction replay must fail with 409
  const replayBob = await api('/api/entitlements/verify-receipt', {
    method: 'POST',
    token: bob.token,
    body: {
      platform: 'sandbox_dev',
      productId: 'tablejo_plus_yearly',
      transactionId: 'sandbox-tx-alice-001',
    },
  });
  assert.equal(replayBob.status, 409);
  assert.equal(replayBob.json.error, 'transaction_already_claimed');

  // Verify AI status reflects 4x quota & Plus theme can now be applied cleanly
  const aiStatus = await api('/api/ai/status', { token: alice.token });
  assert.equal(aiStatus.status, 200);
  assert.equal(aiStatus.json.daily_quota, 200);

  const okPlusPatch = await api(`/api/kitchens/${kitchenId}`, {
    method: 'PATCH',
    token: alice.token,
    body: { themeId: 'healing_journal' },
  });
  assert.equal(okPlusPatch.status, 200);
  assert.equal(okPlusPatch.json.kitchen.theme_id, 'healing_journal');

  // Verify H5 guest invite page inherits the kitchen's active theme palette
  const inviteRes = await api(`/api/kitchens/${kitchenId}/invites`, {
    method: 'POST',
    token: alice.token,
    body: { role: 'guest', label: 'H5主题验证' },
  });
  assert.equal(inviteRes.status, 201);
  const h5Page = await api(`/invite/${inviteRes.json.invite.code}`);
  assert.equal(h5Page.status, 200);
  assert.match(h5Page.text, /data-theme="healing_journal"/);
  assert.match(h5Page.text, /--hero:#6B4944/);
  assert.match(h5Page.text, /--accent:#C96F63/);

  // Restore entitlement works idempotently
  const restoreRes = await api('/api/entitlements/restore', { method: 'POST', token: alice.token });
  assert.equal(restoreRes.status, 200);
  assert.equal(restoreRes.json.restored, true);
  assert.equal(restoreRes.json.entitlement.is_plus, true);

  // 5) Privacy-safe minimal funnel analytics
  const badEvt = await api('/api/analytics/events', {
    method: 'POST',
    token: alice.token,
    body: { eventName: 'steal_private_recipes', properties: { recipe: 'secret' } },
  });
  assert.equal(badEvt.status, 400);

  const okEvt = await api('/api/analytics/events', {
    method: 'POST',
    token: alice.token,
    body: {
      events: [
        {
          eventName: 'theme_applied',
          platform: 'ios',
          appVersion: '2.0.0',
          properties: {
            theme_id: 'healing_journal',
            tier: 'plus',
            // Attempt to sneak sensitive fields -> must be stripped silently
            recipe: 'TOP_SECRET_RECIPE',
            image_path: 'uid/dishes/private.jpg',
            story: 'private diary',
          },
        },
        {
          eventName: 'memory_captured',
          platform: 'ios',
          properties: { visibility: 'private' },
        },
      ],
    },
  });
  assert.equal(okEvt.status, 201);
  assert.equal(okEvt.json.accepted, 2);

  const funnel = await api('/api/analytics/funnel', { token: alice.token });
  assert.equal(funnel.status, 200);
  assert.equal(funnel.json.events.theme_applied, 1);
  assert.equal(funnel.json.events.memory_captured, 1);

  // 6) Public compliance pages (/privacy & /support) for App Store Review
  const privacyRes = await api('/privacy');
  assert.equal(privacyRes.status, 200);
  assert.match(privacyRes.text, /隐私政策/);
  assert.match(privacyRes.text, /注销账号/);

  const supportRes = await api('/support');
  assert.equal(supportRes.status, 200);
  assert.match(supportRes.text, /技术支持/);
  assert.match(supportRes.text, /wanghongxu1994@qq\.com/);
});
