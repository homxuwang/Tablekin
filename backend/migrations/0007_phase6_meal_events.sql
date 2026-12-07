-- 0007_phase6_meal_events.sql
-- Tablekin 2.0 Phase 6: Multi-Person Meal Events, Collaborative Menu Voting, Final Menu Confirmation & Task Sharing
-- Reuses Phase 4 stock_reservations & shopping_list_items via nullable unique orders.meal_event_id (zero duplicate deduction, zero payment/AA).

PRAGMA foreign_keys = ON;

-- 1. Link orders optionally (and at most once) to a MealEvent for idempotent reservation & procurement reuse
ALTER TABLE orders ADD COLUMN meal_event_id INTEGER;
CREATE UNIQUE INDEX IF NOT EXISTS idx_orders_meal_event
  ON orders(meal_event_id) WHERE meal_event_id IS NOT NULL;

-- 2. Meal Events (饭局主表)
CREATE TABLE IF NOT EXISTS meal_events (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kitchen_id INTEGER NOT NULL REFERENCES kitchens(id) ON DELETE CASCADE,
  host_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  host_name TEXT NOT NULL DEFAULT '主厨',
  code TEXT NOT NULL UNIQUE,
  title TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  event_date TEXT NOT NULL,
  event_time TEXT NOT NULL DEFAULT '18:30',
  location_note TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'planning' CHECK (status IN ('planning', 'voting', 'confirming', 'confirmed', 'completed', 'cancelled')),
  linked_order_id INTEGER REFERENCES orders(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  confirmed_at TEXT,
  completed_at TEXT,
  cancelled_at TEXT
);

CREATE INDEX IF NOT EXISTS idx_meal_events_kitchen ON meal_events(kitchen_id, status, event_date);
CREATE INDEX IF NOT EXISTS idx_meal_events_host ON meal_events(host_id, id DESC);

-- 3. Meal Participants (饭局参与者)
CREATE TABLE IF NOT EXISTS meal_participants (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  event_id INTEGER NOT NULL REFERENCES meal_events(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  display_name TEXT NOT NULL DEFAULT '朋友',
  role TEXT NOT NULL DEFAULT 'guest' CHECK (role IN ('host', 'co_host', 'guest')),
  rsvp_status TEXT NOT NULL DEFAULT 'going' CHECK (rsvp_status IN ('going', 'maybe', 'declined')),
  dietary_note TEXT NOT NULL DEFAULT '',
  joined_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  UNIQUE(event_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_meal_participants_user ON meal_participants(user_id, event_id);

-- 4. Candidate Dishes for Collaborative Voting (候选菜品)
CREATE TABLE IF NOT EXISTS meal_candidate_dishes (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  event_id INTEGER NOT NULL REFERENCES meal_events(id) ON DELETE CASCADE,
  dish_id INTEGER REFERENCES dishes(id) ON DELETE SET NULL,
  dish_name TEXT NOT NULL,
  suggested_by TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  suggested_by_name TEXT NOT NULL DEFAULT '朋友',
  note TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_meal_candidates_event ON meal_candidate_dishes(event_id, id ASC);

-- 5. Participant Votes (每人每候选菜一票，可切换)
CREATE TABLE IF NOT EXISTS meal_votes (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  event_id INTEGER NOT NULL REFERENCES meal_events(id) ON DELETE CASCADE,
  candidate_id INTEGER NOT NULL REFERENCES meal_candidate_dishes(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  UNIQUE(candidate_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_meal_votes_event ON meal_votes(event_id, candidate_id);

-- 6. Final Confirmed Menu Items (主厨确认最终菜单与制作份数)
CREATE TABLE IF NOT EXISTS meal_menu_items (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  event_id INTEGER NOT NULL REFERENCES meal_events(id) ON DELETE CASCADE,
  dish_id INTEGER REFERENCES dishes(id) ON DELETE SET NULL,
  dish_name TEXT NOT NULL,
  portions INTEGER NOT NULL DEFAULT 1,
  assigned_to_user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  assigned_to_name TEXT NOT NULL DEFAULT '',
  note TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_meal_menu_items_event ON meal_menu_items(event_id, id ASC);

-- 7. Collaborative Potluck / Prep Tasks (聚餐分工带菜/采购，无收款无AA)
CREATE TABLE IF NOT EXISTS meal_tasks (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  event_id INTEGER NOT NULL REFERENCES meal_events(id) ON DELETE CASCADE,
  kind TEXT NOT NULL DEFAULT 'bring_dish' CHECK (kind IN ('bring_dish', 'buy_ingredient', 'bring_drink', 'prep')),
  title TEXT NOT NULL,
  detail TEXT NOT NULL DEFAULT '',
  assignee_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  assignee_name TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'claimed', 'done')),
  created_by TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_meal_tasks_event ON meal_tasks(event_id, id ASC);
