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

function queryD1(persistDir, sql) {
  const out = execFileSync(
    'npx',
    ['wrangler', 'd1', 'execute', 'DB', '--local', '--persist-to', persistDir, '--json', '--command', sql],
    { cwd: BACKEND_DIR, stdio: 'pipe', encoding: 'utf8' },
  );
  const parsed = JSON.parse(out);
  return parsed[0]?.results ?? [];
}

test('Anonymous client error diagnostics endpoint accepts error/warn, redacts PII, rejects info', async () => {
  const persistDir = fs.mkdtempSync(path.join(os.tmpdir(), 'tablejo-diag-'));
  applyMigrations(persistDir);

  const worker = await unstable_dev('src/index.ts', {
    cwd: BACKEND_DIR,
    experimental: { disableExperimentalWarning: true },
    persistTo: persistDir,
    vars: {
      JWT_SECRET: 'test-jwt-secret-for-diagnostics-only',
      ENABLE_PUBLIC_KITCHENS: 'false',
    },
  });

  try {
    // 1. Rejects info level (behavioral logs are never accepted)
    const infoRes = await worker.fetch('/diagnostics/errors', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ level: 'info', category: 'app', message: 'normal startup' }),
    });
    assert.equal(infoRes.status, 400);

    // 2. Accepts anonymous error + warn batch and redacts PII server-side
    const okRes = await worker.fetch('/diagnostics/errors', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        platform: 'ios',
        appVersion: '1.0.0+3',
        mode: 'cloud',
        entries: [
          {
            level: 'error',
            category: 'network',
            message: 'Timeout for bob@example.com with Bearer secret_xyz',
            detail: '{"token":"eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.sig"}',
          },
          {
            level: 'warn',
            category: 'network',
            message: 'GET /api/kitchens/mine retried once',
          },
          {
            level: 'info',
            category: 'app',
            message: 'should be skipped in batch',
          },
        ],
      }),
    });
    assert.equal(okRes.status, 201);
    const body = await okRes.json();
    assert.equal(body.ok, true);
    assert.equal(body.accepted, 2);

    // 3. Verify D1 row contents are redacted and anonymous
    const rows = queryD1(persistDir, 'SELECT level, category, message, detail, platform, app_version, mode FROM client_error_logs ORDER BY id ASC');
    assert.equal(rows.length, 2);
    assert.equal(rows[0].level, 'error');
    assert.equal(rows[0].platform, 'ios');
    assert.equal(rows[0].app_version, '1.0.0+3');
    assert.ok(!rows[0].message.includes('bob@example.com'));
    assert.ok(!rows[0].message.includes('secret_xyz'));
    assert.ok(rows[0].message.includes('b***@***'));
    assert.ok(rows[0].message.includes('Bearer [REDACTED]'));
    assert.ok(!rows[0].detail.includes('eyJhbGciOiJIUzI1NiJ9'));
    assert.equal(rows[1].level, 'warn');

    // 4. Verify privacy policy explicitly mentions anonymous error diagnostics & 30-day retention
    const privacyRes = await worker.fetch('/privacy');
    assert.equal(privacyRes.status, 200);
    const html = await privacyRes.text();
    assert.ok(html.includes('匿名崩溃与错误诊断日志'));
    assert.ok(html.includes('30 天自动删除'));
  } finally {
    await worker.stop();
    fs.rmSync(persistDir, { recursive: true, force: true });
  }
});
