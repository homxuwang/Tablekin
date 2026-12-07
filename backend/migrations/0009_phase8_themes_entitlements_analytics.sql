-- Phase 8: Theme Engine, Server-Side Entitlements & Privacy-Safe Funnel Analytics
-- Core social/ordering/events/memories stay permanently free.
-- Analytics strictly allowlists funnel events and NEVER stores private recipes or photos.

CREATE TABLE IF NOT EXISTS user_entitlements (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT NOT NULL UNIQUE,
  plan TEXT NOT NULL DEFAULT 'free',          -- free | plus_monthly | plus_yearly
  status TEXT NOT NULL DEFAULT 'active',      -- active | expired | revoked
  provider TEXT NOT NULL DEFAULT 'none',      -- none | apple_storekit | google_play | wechat_pay | sandbox_dev
  external_subscription_id TEXT,
  expires_at TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

CREATE TABLE IF NOT EXISTS purchase_receipts (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT NOT NULL,
  platform TEXT NOT NULL,                     -- ios | android | wechat | sandbox
  product_id TEXT NOT NULL,
  transaction_id TEXT NOT NULL UNIQUE,
  status TEXT NOT NULL DEFAULT 'verified',    -- verified | refunded | rejected
  expires_at TEXT,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

CREATE INDEX IF NOT EXISTS idx_purchase_receipts_user
  ON purchase_receipts(user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS analytics_events (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id_hash TEXT NOT NULL,
  event_name TEXT NOT NULL,
  properties_json TEXT NOT NULL DEFAULT '{}',
  platform TEXT NOT NULL DEFAULT 'unknown',
  app_version TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

CREATE INDEX IF NOT EXISTS idx_analytics_events_name_time
  ON analytics_events(event_name, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_analytics_events_user_time
  ON analytics_events(user_id_hash, created_at DESC);
