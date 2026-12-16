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

test('POST /analytics/events accepts anonymous opt-in usage habits, hashes clientId, and strips PII', async () => {
  const persistDir = fs.mkdtempSync(path.join(os.tmpdir(), 'tablejo-anon-analytics-'));
  applyMigrations(persistDir);

  const worker = await unstable_dev('src/index.ts', {
    cwd: BACKEND_DIR,
    experimental: { disableExperimentalWarning: true },
    persistTo: persistDir,
    vars: {
      JWT_SECRET: 'test-jwt-secret-for-anon-analytics-only',
      ENABLE_PUBLIC_KITCHENS: 'false',
    },
  });

  try {
    const rawClientId = 'anon_1234567890abcdef';

    // 1. Rejects missing/invalid clientId
    const badId = await worker.fetch('/analytics/events', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ clientId: 'bad', eventName: 'app_open' }),
    });
    assert.equal(badId.status, 400);

    // 2. Rejects disallowed single event name
    const badEvent = await worker.fetch('/analytics/events', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ clientId: rawClientId, eventName: 'custom_dish_name_leak' }),
    });
    assert.equal(badEvent.status, 400);

    // 3. Accepts batched usage-habit events without auth header and filters unknown events
    const okBatch = await worker.fetch('/analytics/events', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        clientId: rawClientId,
        platform: 'ios',
        appVersion: '1.0.0',
        events: [
          {
            eventName: 'app_open',
            properties: {
              role: 'both',
              skin: 'hand_drawn_sticker',
              theme_mode: 'dark',
              is_guest: true,
              dish_name: 'SHOULD_BE_DROPPED',
              email: 'nope@example.com',
            },
          },
          {
            eventName: 'tab_viewed',
            properties: { tab: 'chef', role: 'both' },
          },
          {
            eventName: 'session_end',
            properties: { duration_sec: 145, role: 'both', skin: 'hand_drawn_sticker' },
          },
          {
            eventName: 'disallowed_event_ignored_in_batch',
            properties: {},
          },
        ],
      }),
    });
    assert.equal(okBatch.status, 201);
    const body = await okBatch.json();
    assert.equal(body.ok, true);
    assert.equal(body.accepted, 3);

    // 4. Verify D1 stores hashed anonymous ID (never raw clientId) and stripped properties
    const rows = queryD1(
      persistDir,
      'SELECT user_id_hash, event_name, properties_json, platform, app_version FROM analytics_events ORDER BY id ASC',
    );
    assert.equal(rows.length, 3);
    assert.notEqual(rows[0].user_id_hash, rawClientId);
    assert.equal(rows[0].user_id_hash, rows[1].user_id_hash);
    assert.equal(rows[0].event_name, 'app_open');
    assert.equal(rows[0].platform, 'ios');
    assert.equal(rows[0].app_version, '1.0.0');
    const props = JSON.parse(rows[0].properties_json);
    assert.equal(props.role, 'both');
    assert.equal(props.skin, 'hand_drawn_sticker');
    assert.equal(props.theme_mode, 'dark');
    assert.equal(props.is_guest, true);
    assert.equal(props.dish_name, undefined);
    assert.equal(props.email, undefined);
  } finally {
    await worker.stop();
    fs.rmSync(persistDir, { recursive: true, force: true });
  }
});
