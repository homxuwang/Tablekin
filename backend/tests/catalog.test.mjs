import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { unstable_dev } from 'wrangler';

const BACKEND_DIR = path.resolve(import.meta.dirname, '..');

function applyMigrations(persistDir) {
  execFileSync('npx', ['wrangler', 'd1', 'migrations', 'apply', 'DB', '--local', '--persist-to', persistDir], {
    cwd: BACKEND_DIR,
    stdio: 'pipe',
  });
}

test('GET /catalog/dishes serves 298 D1-indexed dishes with FTS5 search and pagination', async () => {
  const persistDir = fs.mkdtempSync(path.join(os.tmpdir(), 'tablejo-cat-'));
  applyMigrations(persistDir);

  const worker = await unstable_dev('src/index.ts', {
    cwd: BACKEND_DIR,
    experimental: { disableExperimentalWarning: true },
    persistTo: persistDir,
    vars: {
      JWT_SECRET: 'test-jwt-secret-for-catalog-only',
      ENABLE_PUBLIC_KITCHENS: 'false',
    },
  });

  try {
    // 1. Paginated preload + category counts
    const initRes = await worker.fetch('/catalog/dishes?include_categories=1&limit=20&offset=0');
    assert.equal(initRes.status, 200);
    const initBody = await initRes.json();
    assert.equal(initBody.total, 298);
    assert.equal(initBody.dishes.length, 20);
    assert.equal(initBody.has_more, true);
    assert.equal(initBody.categories.length, 11);
    assert.equal(initBody.categories[0].id, 'chinese_home');
    assert.equal(initBody.categories[0].count, 62);

    // 2. Category filter with pagination
    const seaRes = await worker.fetch('/catalog/dishes?category=seafood&limit=10&offset=0');
    assert.equal(seaRes.status, 200);
    const seaBody = await seaRes.json();
    assert.equal(seaBody.total, 22);
    assert.equal(seaBody.dishes.length, 10);
    assert.equal(seaBody.has_more, true);
    assert.ok(seaBody.dishes.every((d) => d.category_id === 'seafood'));

    // 3. FTS5 search: 3-char Chinese query ("巴斯克")
    const basqueRes = await worker.fetch(`/catalog/dishes?q=${encodeURIComponent('巴斯克')}`);
    assert.equal(basqueRes.status, 200);
    const basqueBody = await basqueRes.json();
    assert.ok(basqueBody.dishes.some((d) => d.name_zh === '巴斯克芝士蛋糕'));

    // 4. FTS5 search: 2-char Chinese substring ("炒蛋")
    const eggRes = await worker.fetch(`/catalog/dishes?q=${encodeURIComponent('炒蛋')}`);
    const eggBody = await eggRes.json();
    assert.ok(eggBody.total >= 5);
    assert.ok(eggBody.dishes.some((d) => d.name_zh === '番茄炒蛋'));

    // 5. FTS5 search: 1-char Chinese ("牛")
    const beefRes = await worker.fetch(`/catalog/dishes?q=${encodeURIComponent('牛')}`);
    const beefBody = await beefRes.json();
    assert.ok(beefBody.total >= 10);

    // 6. FTS5 search: English prefix ("pasta")
    const enRes = await worker.fetch('/catalog/dishes?q=pasta');
    const enBody = await enRes.json();
    assert.ok(enBody.total >= 5);
    assert.ok(enBody.dishes.some((d) => d.category_id === 'western'));
  } finally {
    await worker.stop();
    fs.rmSync(persistDir, { recursive: true, force: true });
  }
});
