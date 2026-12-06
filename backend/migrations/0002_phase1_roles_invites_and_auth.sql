-- 0002_phase1_roles_invites_and_auth.sql
-- Tablekin 2.0 Phase 1:
-- 1. Cross-platform identity columns (WeChat OpenID/UnionID, guest flag, account linking codes)
-- 2. RBAC role normalization (owner / chef / guest; preserves existing 'member' as 'chef')
-- 3. Scoped, expirable, revocable invite links (supporting both guest H5 ordering & chef co-management)
-- 4. Restricted H5 guest sessions & lightweight rate limiting
-- 5. Stock log audit columns (kitchen_id, actor_id, order_id)
-- 6. Device push token registration table (APNs / WeChat prep)

PRAGMA foreign_keys = ON;

-- 1. Cross-platform identity & H5 restricted guest user marker
ALTER TABLE users ADD COLUMN wechat_openid TEXT;
ALTER TABLE users ADD COLUMN wechat_unionid TEXT;
ALTER TABLE users ADD COLUMN is_guest INTEGER NOT NULL DEFAULT 0;

CREATE UNIQUE INDEX IF NOT EXISTS idx_users_wechat_openid
  ON users(wechat_openid) WHERE wechat_openid IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS idx_users_wechat_unionid
  ON users(wechat_unionid) WHERE wechat_unionid IS NOT NULL;

CREATE TABLE IF NOT EXISTS account_link_codes (
  code TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  expires_at TEXT NOT NULL,
  consumed_at TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_account_link_user ON account_link_codes(user_id);

-- 2. Migrate historical co-managers ('member') to explicit 'chef' role so existing kitchens keep full co-management
UPDATE kitchen_members SET role = 'chef' WHERE role = 'member';

-- 3. Scoped, expirable, revocable invite links (guest vs chef)
CREATE TABLE IF NOT EXISTS kitchen_invite_links (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kitchen_id INTEGER NOT NULL REFERENCES kitchens(id) ON DELETE CASCADE,
  code TEXT NOT NULL UNIQUE,
  role TEXT NOT NULL DEFAULT 'guest' CHECK (role IN ('guest', 'chef')),
  scope TEXT NOT NULL DEFAULT 'join' CHECK (scope IN ('join', 'h5_order')),
  label TEXT NOT NULL DEFAULT '',
  created_by TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  expires_at TEXT,
  max_uses INTEGER,
  use_count INTEGER NOT NULL DEFAULT 0,
  revoked_at TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_invite_links_kitchen ON kitchen_invite_links(kitchen_id, revoked_at);
CREATE INDEX IF NOT EXISTS idx_invite_links_code ON kitchen_invite_links(code);

-- 4. Restricted H5 guest sessions (strictly bound to a single invite link & kitchen)
CREATE TABLE IF NOT EXISTS h5_guest_sessions (
  id TEXT PRIMARY KEY,
  invite_id INTEGER NOT NULL REFERENCES kitchen_invite_links(id) ON DELETE CASCADE,
  kitchen_id INTEGER NOT NULL REFERENCES kitchens(id) ON DELETE CASCADE,
  guest_user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  diner_name TEXT NOT NULL DEFAULT '好友',
  expires_at TEXT NOT NULL,
  revoked_at TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_h5_sessions_invite ON h5_guest_sessions(invite_id);
CREATE INDEX IF NOT EXISTS idx_h5_sessions_user ON h5_guest_sessions(guest_user_id);

-- 5. Lightweight abuse / rate limit bucket table (invite brute-force & H5 order flood protection)
CREATE TABLE IF NOT EXISTS rate_limits (
  bucket_key TEXT PRIMARY KEY,
  count INTEGER NOT NULL DEFAULT 0,
  window_start INTEGER NOT NULL
);

-- 6. Stock logs audit columns (nullable for backward compatibility with existing logs)
ALTER TABLE stock_logs ADD COLUMN kitchen_id INTEGER;
ALTER TABLE stock_logs ADD COLUMN actor_id TEXT;
ALTER TABLE stock_logs ADD COLUMN order_id INTEGER;

CREATE INDEX IF NOT EXISTS idx_stock_logs_kitchen ON stock_logs(kitchen_id, id DESC);

-- 7. Push notification token registration (APNs / WeChat prep)
CREATE TABLE IF NOT EXISTS device_push_tokens (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  platform TEXT NOT NULL CHECK (platform IN ('ios', 'wechat', 'web')),
  token TEXT NOT NULL,
  environment TEXT NOT NULL DEFAULT 'production',
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  UNIQUE(platform, token)
);

CREATE INDEX IF NOT EXISTS idx_push_tokens_user ON device_push_tokens(user_id);
