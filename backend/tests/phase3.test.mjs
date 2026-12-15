import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { unstable_dev } from 'wrangler';

const persistDir = mkdtempSync(join(tmpdir(), 'tablekin-d1-p3-test-'));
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

async function uploadImage(token, filename, content = 'fake-jpeg-bytes') {
  const res = await worker.fetch(`/api/images/upload?kind=dish&filename=${encodeURIComponent(filename)}`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'image/jpeg',
    },
    body: content,
  });
  return { status: res.status, json: await res.json() };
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
      AI_PROVIDER: 'auto',
      AI_DAILY_QUOTA: '4',
    },
    experimental: { disableExperimentalWarning: true },
  });
});

test.after(async () => {
  if (worker) await worker.stop();
  rmSync(persistDir, { recursive: true, force: true });
});

test('Phase 3 AI text menu batching, staging isolation, explicit confirmation, and RBAC', async () => {
  const owner = (
    await api('/auth/signup', {
      method: 'POST',
      body: { email: 'ai-owner@example.com', password: 'password123', displayName: '主厨' },
    })
  ).json;
  const guest = (
    await api('/auth/signup', {
      method: 'POST',
      body: { email: 'ai-guest@example.com', password: 'password123', displayName: '食客' },
    })
  ).json;

  // Create kitchen & invite guest
  const kRes = await api('/api/kitchens', {
    method: 'POST',
    token: owner.token,
    body: { name: '阿明私房小馆', description: '家常菜' },
  });
  assert.equal(kRes.status, 201);
  const kitchenId = kRes.json.kitchen.id;

  const invRes = await api(`/api/kitchens/${kitchenId}/invites`, {
    method: 'POST',
    token: owner.token,
    body: { role: 'guest', label: '朋友' },
  });
  assert.equal(invRes.status, 201);
  await api('/api/kitchens/join', {
    method: 'POST',
    token: guest.token,
    body: { code: invRes.json.invite.code, nickname: '小食客' },
  });

  // Add an existing ingredient in pantry to test default non-linking vs explicit opt-in linking
  const ingRes = await api(`/api/kitchens/${kitchenId}/ingredients`, {
    method: 'POST',
    token: owner.token,
    body: { name: '五花肉', unit: 'g', initialStock: 1000 },
  });
  assert.equal(ingRes.status, 201);

  // Check AI status (no AI_API_KEY configured -> honest fallback mode)
  const statusRes = await api('/api/ai/status', { token: owner.token });
  assert.equal(statusRes.status, 200);
  assert.equal(statusRes.json.configured, false);
  assert.equal(statusRes.json.provider, 'fallback');
  assert.equal(statusRes.json.daily_quota, 4);
  assert.equal(statusRes.json.remaining_today, 4);

  // RBAC: guest cannot invoke AI menu creation
  const guestTry = await api(`/api/kitchens/${kitchenId}/ai/parse-text`, {
    method: 'POST',
    token: guest.token,
    body: { prompt: '红烧肉、番茄炒蛋' },
  });
  assert.equal(guestTry.status, 403);
  assert.equal(guestTry.json.error, 'not_kitchen_manager');

  // Owner generates 5 drafts from natural language
  const parseRes = await api(`/api/kitchens/${kitchenId}/ai/parse-text`, {
    method: 'POST',
    token: owner.token,
    body: {
      prompt: '我周末打算做红烧肉、番茄炒蛋、拍黄瓜、玉米排骨汤和清蒸鲈鱼，偏家常下饭',
    },
  });
  assert.equal(parseRes.status, 201);
  assert.equal(parseRes.json.drafts.length, 5);
  assert.equal(parseRes.json.batch.status, 'draft');
  assert.equal(parseRes.json.quota.used_today, 1);
  assert.equal(parseRes.json.quota.remaining_today, 3);

  const batchId = parseRes.json.batch.id;
  const firstDraft = parseRes.json.drafts[0];
  assert.equal(firstDraft.name, '红烧肉');
  assert.equal(firstDraft.is_signature, true);
  assert.ok(firstDraft.suggested_ingredients.length >= 1);

  // CRITICAL INVARIANT: before confirmation, dishes table and dish_ingredients table MUST stay empty
  const dishesBefore = await api(`/api/kitchens/${kitchenId}/dishes`, { token: owner.token });
  assert.equal(dishesBefore.json.dishes.length, 0);
  const recipesBefore = await api(`/api/recipes?kitchenId=${kitchenId}`, { token: owner.token });
  assert.equal(recipesBefore.json.recipes.length, 0);

  // Edit a single draft before confirming
  const patchRes = await api(`/api/ai/drafts/${firstDraft.id}`, {
    method: 'PATCH',
    token: owner.token,
    body: { name: '秘制红烧肉', tags: ['招牌', '必点'] },
  });
  assert.equal(patchRes.status, 200);
  assert.equal(patchRes.json.draft.name, '秘制红烧肉');

  // Pending drafts endpoint lists the unconfirmed batch
  const pendingRes = await api(`/api/kitchens/${kitchenId}/ai/drafts`, { token: owner.token });
  assert.equal(pendingRes.status, 200);
  assert.equal(pendingRes.json.batches.length, 1);
  assert.equal(pendingRes.json.batches[0].drafts.length, 5);

  // Confirm 2 drafts: #1 WITHOUT linkIngredients (default safe mode), #2 WITH explicit linkIngredients
  const secondDraft = parseRes.json.drafts[1];
  const confirmRes = await api(`/api/kitchens/${kitchenId}/ai/batches/${batchId}/confirm`, {
    method: 'POST',
    token: owner.token,
    body: {
      drafts: [
        {
          draftId: firstDraft.id,
          name: '秘制红烧肉',
          categoryName: firstDraft.category_name,
          description: firstDraft.description,
          recipe: firstDraft.recipe,
          tags: ['招牌', '必点'],
          suggestedIngredients: firstDraft.suggested_ingredients,
          isSignature: true,
          linkIngredients: false,
        },
        {
          draftId: secondDraft.id,
          name: '番茄炒蛋',
          categoryName: secondDraft.category_name,
          description: secondDraft.description,
          recipe: secondDraft.recipe,
          tags: secondDraft.tags,
          suggestedIngredients: [{ name: '五花肉', amount: 100, unit: 'g' }],
          isSignature: false,
          linkIngredients: true,
        },
      ],
    },
  });
  assert.equal(confirmRes.status, 201);
  assert.equal(confirmRes.json.created_dishes.length, 2);
  assert.equal(confirmRes.json.linked_recipe_count, 1); // Only the explicitly opted-in draft linked!

  // Verify dish #1 has reference ingredients in recipe text and 0 dish_ingredients rows
  const createdDish1 = confirmRes.json.created_dishes[0];
  assert.equal(createdDish1.name, '秘制红烧肉');
  assert.ok(createdDish1.recipe.includes('参考用料'));
  const dish1Recipes = await api(`/api/recipes?dishId=${createdDish1.id}`, { token: owner.token });
  assert.equal(dish1Recipes.json.recipes.length, 0);

  // Verify dish #2 (explicit opt-in) linked 五花肉
  const createdDish2 = confirmRes.json.created_dishes[1];
  const dish2Recipes = await api(`/api/recipes?dishId=${createdDish2.id}`, { token: owner.token });
  assert.equal(dish2Recipes.json.recipes.length, 1);

  // Re-confirming the same batch returns 409
  const reconfirm = await api(`/api/kitchens/${kitchenId}/ai/batches/${batchId}/confirm`, {
    method: 'POST',
    token: owner.token,
    body: { drafts: [{ name: '重复菜' }] },
  });
  assert.equal(reconfirm.status, 409);
  assert.equal(reconfirm.json.error, 'ai_batch_already_confirmed');

  // Photo recognition & cross-user R2 ownership check
  const ownerImg1 = await uploadImage(owner.token, 'hongshaorou.jpg');
  const ownerImg2 = await uploadImage(owner.token, 'paigu.jpg');
  const guestImg = await uploadImage(guest.token, 'other.jpg');
  assert.equal(ownerImg1.status, 201);
  assert.equal(ownerImg2.status, 201);
  assert.equal(guestImg.status, 201);

  // Owner cannot feed guest's R2 path into recognize-photos
  const crossUserTry = await api(`/api/kitchens/${kitchenId}/ai/recognize-photos`, {
    method: 'POST',
    token: owner.token,
    body: { imagePaths: [guestImg.json.path] },
  });
  assert.equal(crossUserTry.status, 400);
  assert.equal(crossUserTry.json.error, 'ai_images_required');

  // Batch photo recognition with owner's 2 images (usage 2 of 4)
  const photoRes = await api(`/api/kitchens/${kitchenId}/ai/recognize-photos`, {
    method: 'POST',
    token: owner.token,
    body: {
      mode: 'batch_photo',
      imagePaths: [ownerImg1.json.path, ownerImg2.json.path],
      hint: '糖醋排骨、宫保鸡丁',
    },
  });
  assert.equal(photoRes.status, 201);
  assert.equal(photoRes.json.batch.mode, 'batch_photo');
  assert.equal(photoRes.json.drafts.length, 2);
  assert.deepEqual(photoRes.json.drafts[0].image_paths, [ownerImg1.json.path]);
  assert.deepEqual(photoRes.json.drafts[1].image_paths, [ownerImg2.json.path]);

  // Discard that photo batch without creating dishes
  const discardRes = await api(`/api/kitchens/${kitchenId}/ai/batches/${photoRes.json.batch.id}`, {
    method: 'DELETE',
    token: owner.token,
  });
  assert.equal(discardRes.status, 200);

  // Recipe text extraction (usage 3 of 4)
  const recipeRes = await api(`/api/kitchens/${kitchenId}/ai/recognize-photos`, {
    method: 'POST',
    token: owner.token,
    body: {
      mode: 'recipe_extract',
      recipeText: '菜名：蒜蓉粉丝虾\n用料：\n大虾 10只\n粉丝 1把\n大蒜 1头\n步骤：\n1. 粉丝温水泡软铺盘底。\n2. 大虾开背铺上炒香的蒜蓉。\n3. 水开上锅蒸 6 分钟淋蒸鱼豉油。',
    },
  });
  assert.equal(recipeRes.status, 201);
  assert.equal(recipeRes.json.drafts.length, 1);
  assert.equal(recipeRes.json.drafts[0].name, '蒜蓉粉丝虾');
  assert.equal(recipeRes.json.drafts[0].suggested_ingredients.length, 3);
  assert.ok(recipeRes.json.drafts[0].recipe.includes('1. 粉丝温水泡软铺盘底'));

  // Quota enforcement: 4th call succeeds, 5th call hits 429 ai_quota_exceeded
  const fourth = await api(`/api/kitchens/${kitchenId}/ai/parse-text`, {
    method: 'POST',
    token: owner.token,
    body: { prompt: '蛋炒饭' },
  });
  assert.equal(fourth.status, 201);
  assert.equal(fourth.json.quota.remaining_today, 0);

  const fifth = await api(`/api/kitchens/${kitchenId}/ai/parse-text`, {
    method: 'POST',
    token: owner.token,
    body: { prompt: '紫菜蛋花汤' },
  });
  assert.equal(fifth.status, 429);
  assert.equal(fifth.json.error, 'ai_quota_exceeded');
});
