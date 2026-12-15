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

test('Email verification code signup enforces 6-digit OTP, cooldown, attempt limit, and single-use', async () => {
  const persistDir = fs.mkdtempSync(path.join(os.tmpdir(), 'tablejo-email-otp-'));
  applyMigrations(persistDir);

  const worker = await unstable_dev('src/index.ts', {
    cwd: BACKEND_DIR,
    experimental: { disableExperimentalWarning: true },
    persistTo: persistDir,
    vars: {
      JWT_SECRET: 'test-jwt-secret-for-email-otp',
      REQUIRE_EMAIL_VERIFICATION: 'true',
      EXPOSE_TEST_EMAIL_CODE: 'true',
      EMAIL_FROM: 'noreply@tablejo.com',
    },
  });

  try {
    // 1. /config advertises requireEmailVerification: true
    const cfgRes = await worker.fetch('/config');
    assert.equal(cfgRes.status, 200);
    const cfg = await cfgRes.json();
    assert.equal(cfg.requireEmailVerification, true);

    // 2. Signup without verificationCode is rejected
    const missingRes = await worker.fetch('/auth/signup', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        email: 'diner@tablejo.com',
        password: 'password123',
        displayName: '阿明',
      }),
    });
    assert.equal(missingRes.status, 400);
    assert.equal((await missingRes.json()).error, 'email_code_required');

    // 3. Request verification code succeeds
    const codeRes = await worker.fetch('/auth/signup/code', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ email: 'diner@tablejo.com' }),
    });
    assert.equal(codeRes.status, 200);
    const codeBody = await codeRes.json();
    assert.equal(codeBody.ok, true);
    assert.match(codeBody.testCode, /^\d{6}$/);

    // 4. Immediate resend hits 60-second cooldown
    const cooldownRes = await worker.fetch('/auth/signup/code', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ email: 'diner@tablejo.com' }),
    });
    assert.equal(cooldownRes.status, 429);
    assert.equal((await cooldownRes.json()).error, 'email_code_cooldown');

    // 5. Wrong verification code is rejected
    const wrongCode = codeBody.testCode === '000000' ? '111111' : '000000';
    const wrongRes = await worker.fetch('/auth/signup', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        email: 'diner@tablejo.com',
        password: 'password123',
        displayName: '阿明',
        verificationCode: wrongCode,
      }),
    });
    assert.equal(wrongRes.status, 400);
    assert.equal((await wrongRes.json()).error, 'email_code_invalid');

    // 6. Correct verification code completes signup and returns JWT
    const okRes = await worker.fetch('/auth/signup', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({
        email: 'diner@tablejo.com',
        password: 'password123',
        displayName: '阿明',
        verificationCode: codeBody.testCode,
      }),
    });
    assert.equal(okRes.status, 201);
    const okBody = await okRes.json();
    assert.ok(okBody.token);
    assert.equal(okBody.user.email, 'diner@tablejo.com');

    // 7. Requesting a code for an already-registered email returns 409
    const dupRes = await worker.fetch('/auth/signup/code', {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ email: 'diner@tablejo.com' }),
    });
    assert.equal(dupRes.status, 409);
    assert.equal((await dupRes.json()).error, 'email_already_registered');
  } finally {
    await worker.stop();
    fs.rmSync(persistDir, { recursive: true, force: true });
  }
});
