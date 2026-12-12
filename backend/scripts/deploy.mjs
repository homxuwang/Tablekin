import { execFileSync } from 'node:child_process';
import { setTimeout as sleep } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';
import { resolve } from 'node:path';

const backend = fileURLToPath(new URL('../', import.meta.url));
const wrangler = resolve(backend, 'node_modules/wrangler/bin/wrangler.js');
const defaultOrigin = 'https://tablekin-api.tablekin-backend.workers.dev';

function run(args, json = false) {
  const result = execFileSync(process.execPath, [wrangler, ...args], {
    cwd: backend,
    stdio: ['ignore', json ? 'pipe' : 'inherit', 'inherit'],
    encoding: 'utf8',
  });
  if (json) return JSON.parse(result);
}

export async function smoke(origin, release, request = fetch, wait = sleep) {
  for (let attempt = 1; attempt <= 6; attempt++) {
    try {
      for (const [path, status, valid] of [
        ['/health', 200, body => body.ok === true && body.release === release],
        ['/config', 200, body => typeof body.enablePublicKitchens === 'boolean'],
        ['/api/badges', 401, body => body.error === 'not_signed_in'],
      ]) {
        const response = await request(new URL(path, origin), {
          signal: AbortSignal.timeout(8000), redirect: 'error', cache: 'no-store',
        });
        if (response.status !== status || !valid(await response.json())) {
          throw new Error(`${path} failed (HTTP ${response.status}, expected release ${release})`);
        }
      }
      return;
    } catch (error) {
      if (attempt === 6) throw error;
      await wait(5000);
    }
  }
}

export async function publish({ cli = run, verify = smoke, env = process.env, log = console.log } = {}) {
  const url = new URL(env.TABLEKIN_API_URL || defaultOrigin);
  if (url.protocol !== 'https:' || url.username || url.password || url.pathname !== '/' || url.search || url.hash) {
    throw new Error('TABLEKIN_API_URL 必须为 HTTPS 服务根地址');
  }
  if (env.GITHUB_ACTIONS) {
    throw new Error('GitHub Actions 仅运行检查');
  }
  const release = env.TABLEKIN_RELEASE || `local-${Date.now()}`;
  if (!/^[a-zA-Z0-9_-]{1,64}$/.test(release)) throw new Error('无效的发布标识');
  const secrets = cli(['secret', 'list', '--format', 'json'], true);
  if (!secrets.some(item => item.name === 'JWT_SECRET')) {
    throw new Error('Worker 缺少 JWT_SECRET，请先用 wrangler secret put JWT_SECRET 初始化');
  }
  const { bookmark } = cli(['d1', 'time-travel', 'info', 'DB', '--json'], true);
  if (!bookmark) throw new Error('未能取得 D1 恢复书签，已停止发布');
  log(`D1 迁移前恢复书签：${bookmark}`);
  cli(['d1', 'migrations', 'apply', 'DB', '--remote', '--force']);
  // A query against both new schema objects also catches a stale migration ledger.
  cli(['d1', 'execute', 'DB', '--remote', '--command',
    'SELECT client_request_id, transition, inventory FROM orders, transaction_guards LIMIT 0']);
  log(`D1 结构已验证。正在发布 tablekin-api，版本 ${release}`);
  cli(['deploy', '--keep-vars', '--var', `TABLEKIN_RELEASE:${release}`, '--message', `Tablekin ${release}`]);
  log('Worker 已发布，正在验证线上版本与接口。检查失败时请核对线上状态，不会自动回滚数据库。');
  await verify(url.origin, release);
  log(`发布验证通过 ${release}  ${url.origin}/health`);
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  if (process.argv.length !== 3 || process.argv[2] !== '--publish') {
    throw new Error('请使用 npm run deploy 或 npm run deploy:check');
  }
  await publish();
}
