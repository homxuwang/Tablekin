import { test } from 'node:test';
import assert from 'node:assert/strict';
import { publish, smoke } from '../scripts/deploy.mjs';

function fixture(overrides = {}) {
  const calls = [];
  const options = {
    env: { TABLEKIN_RELEASE: 'release-test' },
    cli(args) {
      calls.push(args);
      if (args[0] === 'secret') return [{ name: 'JWT_SECRET' }];
      if (args[1] === 'time-travel') return { bookmark: 'before-0010' };
    },
    log() {},
    async verify(origin, id) { calls.push(['smoke', origin, id]); },
    ...overrides,
  };
  return { calls, options };
}

test('publish verifies prerequisites, migrates, checks schema, deploys and probes in order', async () => {
  const { calls, options } = fixture();
  await publish(options);
  assert.deepEqual(calls.map(c => c[0] === 'd1' ? c[1] : c[0]),
    ['secret', 'time-travel', 'migrations', 'execute', 'deploy', 'smoke']);
  assert.deepEqual(calls[2].slice(2), ['apply', 'DB', '--remote', '--force']);
  assert.ok(calls[4].includes('TABLEKIN_RELEASE:release-test'));
  assert.equal(calls[5][2], 'release-test');
});

test('CI and invalid targets cannot start a production operation', async () => {
  for (const env of [{ GITHUB_ACTIONS: 'true' }, { TABLEKIN_API_URL: 'http://example.test' }]) {
    const { calls, options } = fixture({ env });
    await assert.rejects(publish(options));
    assert.deepEqual(calls, []);
  }
});

test('missing JWT or recovery point prevents migrations', async () => {
  for (const secrets of [[], [{ name: 'JWT_SECRET' }]]) {
    const { options } = fixture({ cli: args => args[0] === 'secret' ? secrets : {} });
    await assert.rejects(publish(options), /JWT_SECRET|恢复书签/);
  }
});

test('migration and schema failures stop before Worker deployment', async () => {
  for (const failAt of ['migrations', 'execute']) {
    const { calls, options } = fixture();
    const base = options.cli;
    options.cli = args => {
      if (args[1] === failAt) throw new Error('D1 failure');
      return base(args);
    };
    await assert.rejects(publish(options), /D1 failure/);
    assert.ok(!calls.some(args => ['deploy', 'smoke'].includes(args[0])));
  }
});

test('smoke waits for the deployed release and checks public and authenticated routes', async () => {
  const paths = [];
  await smoke('https://example.test', 'new', async url => {
    paths.push(url.pathname);
    if (url.pathname === '/health') return Response.json({ ok: true, release: paths.length === 1 ? 'old' : 'new' });
    if (url.pathname === '/config') return Response.json({ enablePublicKitchens: false });
    return Response.json({ error: 'not_signed_in' }, { status: 401 });
  }, async () => {});
  assert.deepEqual(paths, ['/health', '/health', '/config', '/api/badges']);
  await assert.rejects(smoke('https://example.test', 'new',
    async () => Response.json({ ok: true, release: 'old' }), async () => {}), /health/);
});
