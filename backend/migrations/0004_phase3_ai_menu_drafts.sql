-- 0004_phase3_ai_menu_drafts.sql
-- Tablekin 2.0 Phase 3: AI quick menu creation staging tables & quota logs
-- Strict safety invariant: AI outputs live ONLY in ai_dish_drafts until explicitly confirmed by a kitchen manager.

PRAGMA foreign_keys = ON;

CREATE TABLE IF NOT EXISTS ai_menu_batches (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kitchen_id INTEGER NOT NULL REFERENCES kitchens(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  mode TEXT NOT NULL CHECK (mode IN ('text', 'photo', 'batch_photo', 'recipe_extract')),
  provider TEXT NOT NULL DEFAULT 'fallback',
  model TEXT NOT NULL DEFAULT '',
  degraded INTEGER NOT NULL DEFAULT 0,
  warning TEXT NOT NULL DEFAULT '',
  source_summary TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'confirmed', 'discarded')),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  confirmed_at TEXT
);

CREATE INDEX IF NOT EXISTS idx_ai_batches_kitchen_status
  ON ai_menu_batches(kitchen_id, status, id DESC);

CREATE TABLE IF NOT EXISTS ai_dish_drafts (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  batch_id INTEGER NOT NULL REFERENCES ai_menu_batches(id) ON DELETE CASCADE,
  kitchen_id INTEGER NOT NULL REFERENCES kitchens(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  category_name TEXT NOT NULL DEFAULT '',
  description TEXT NOT NULL DEFAULT '',
  recipe TEXT NOT NULL DEFAULT '',
  tags TEXT NOT NULL DEFAULT '[]',
  image_paths TEXT NOT NULL DEFAULT '[]',
  suggested_ingredients TEXT NOT NULL DEFAULT '[]',
  is_signature INTEGER NOT NULL DEFAULT 0,
  confidence REAL NOT NULL DEFAULT 0.85,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'confirmed', 'discarded')),
  created_dish_id INTEGER REFERENCES dishes(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_ai_drafts_batch ON ai_dish_drafts(batch_id, id ASC);
CREATE INDEX IF NOT EXISTS idx_ai_drafts_kitchen_status ON ai_dish_drafts(kitchen_id, status);

CREATE TABLE IF NOT EXISTS ai_usage_logs (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  kitchen_id INTEGER NOT NULL REFERENCES kitchens(id) ON DELETE CASCADE,
  mode TEXT NOT NULL,
  provider TEXT NOT NULL,
  degraded INTEGER NOT NULL DEFAULT 0,
  draft_count INTEGER NOT NULL DEFAULT 0,
  usage_date TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_ai_usage_user_date ON ai_usage_logs(user_id, usage_date);
