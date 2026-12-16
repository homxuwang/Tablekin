#!/usr/bin/env node
/**
 * Aggregate anonymous usage-habit report from Cloudflare D1 (`analytics_events`).
 *
 * Usage:
 *   npm run analytics:report            # Last 30 days (remote D1)
 *   npm run analytics:report -- --days 7
 *   npm run analytics:report -- --local # Local Miniflare D1
 */
import { execFileSync } from 'node:child_process';

const args = process.argv.slice(2);
const isLocal = args.includes('--local');
const daysIdx = args.indexOf('--days');
const days = daysIdx >= 0 ? Math.max(1, Math.min(90, Number(args[daysIdx + 1]) || 30)) : 30;
const since = new Date(Date.now() - days * 86400 * 1000).toISOString();

function queryD1(sql) {
  const cmdArgs = [
    'wrangler',
    'd1',
    'execute',
    'tablekin-db',
    isLocal ? '--local' : '--remote',
    '--json',
    '--command',
    sql,
  ];
  const raw = execFileSync('npx', cmdArgs, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
  const parsed = JSON.parse(raw);
  return parsed?.[0]?.results ?? [];
}

function printSection(title, rows) {
  console.log(`\n=== ${title} ===`);
  if (!rows || rows.length === 0) {
    console.log('  (暂无数据)');
    return;
  }
  console.table(rows);
}

console.log(`一桌人 Tablejo · 匿名用户使用习惯统计（近 ${days} 天，自 ${since.slice(0, 10)} 起）`);

const overview = queryD1(`
  SELECT
    COUNT(*) AS total_events,
    COUNT(DISTINCT user_id_hash) AS active_anonymous_users,
    COUNT(DISTINCT substr(created_at, 1, 10)) AS active_days
  FROM analytics_events
  WHERE created_at >= '${since}';
`);
printSection('总体概览', overview);

const topEvents = queryD1(`
  SELECT
    event_name,
    COUNT(*) AS event_count,
    COUNT(DISTINCT user_id_hash) AS unique_users
  FROM analytics_events
  WHERE created_at >= '${since}'
  GROUP BY event_name
  ORDER BY event_count DESC
  LIMIT 25;
`);
printSection('高频功能与事件排行', topEvents);

const roleSplit = queryD1(`
  SELECT
    json_extract(properties_json, '$.role') AS role,
    COUNT(DISTINCT user_id_hash) AS unique_users,
    COUNT(*) AS selections
  FROM analytics_events
  WHERE event_name IN ('role_selected', 'app_open')
    AND json_extract(properties_json, '$.role') IS NOT NULL
    AND created_at >= '${since}'
  GROUP BY role
  ORDER BY unique_users DESC;
`);
printSection('用户身份偏好（点菜 / 下厨 / 都要）', roleSplit);

const tabHabits = queryD1(`
  SELECT
    json_extract(properties_json, '$.tab') AS tab,
    COUNT(*) AS visits,
    COUNT(DISTINCT user_id_hash) AS unique_users
  FROM analytics_events
  WHERE event_name = 'tab_viewed'
    AND created_at >= '${since}'
  GROUP BY tab
  ORDER BY visits DESC;
`);
printSection('各页面 Tab 访问分布', tabHabits);

const skinAndTheme = queryD1(`
  SELECT
    json_extract(properties_json, '$.skin') AS skin,
    json_extract(properties_json, '$.theme_mode') AS theme_mode,
    COUNT(DISTINCT user_id_hash) AS unique_users
  FROM analytics_events
  WHERE event_name = 'app_open'
    AND created_at >= '${since}'
  GROUP BY skin, theme_mode
  ORDER BY unique_users DESC;
`);
printSection('皮肤与深浅模式偏好', skinAndTheme);

const coachMarks = queryD1(`
  SELECT
    event_name,
    json_extract(properties_json, '$.track') AS track,
    COUNT(*) AS cnt,
    COUNT(DISTINCT user_id_hash) AS unique_users
  FROM analytics_events
  WHERE event_name IN ('coach_mark_started', 'coach_mark_completed', 'coach_mark_skipped')
    AND created_at >= '${since}'
  GROUP BY event_name, track
  ORDER BY event_name, cnt DESC;
`);
printSection('新手指引完成与跳过统计', coachMarks);

const dailyActive = queryD1(`
  SELECT
    substr(created_at, 1, 10) AS day,
    COUNT(DISTINCT user_id_hash) AS dau,
    COUNT(*) AS events
  FROM analytics_events
  WHERE created_at >= '${since}'
  GROUP BY day
  ORDER BY day DESC
  LIMIT 14;
`);
printSection('近 14 天日活趋势（已加入改进计划）', dailyActive);
