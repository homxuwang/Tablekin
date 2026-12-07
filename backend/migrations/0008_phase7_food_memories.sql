-- Phase 7: Food Memoir & Dining Life Log (美食回忆录与生活记录)
-- Strict default-private visibility, idempotent order/meal-event capture, collaborative photos & notes, dish stories.

ALTER TABLE dishes ADD COLUMN story TEXT NOT NULL DEFAULT '';

CREATE TABLE IF NOT EXISTS meal_memories (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  author_id TEXT NOT NULL,
  kitchen_id INTEGER,
  order_id INTEGER,
  meal_event_id INTEGER,
  title TEXT NOT NULL,
  story TEXT NOT NULL DEFAULT '',
  mood TEXT NOT NULL DEFAULT '',
  memory_date TEXT NOT NULL,
  visibility TEXT NOT NULL DEFAULT 'private',
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

CREATE UNIQUE INDEX IF NOT EXISTS idx_meal_memories_order
  ON meal_memories(order_id) WHERE order_id IS NOT NULL;

CREATE UNIQUE INDEX IF NOT EXISTS idx_meal_memories_event
  ON meal_memories(meal_event_id) WHERE meal_event_id IS NOT NULL;

CREATE INDEX IF NOT EXISTS idx_meal_memories_author_date
  ON meal_memories(author_id, memory_date DESC);

CREATE INDEX IF NOT EXISTS idx_meal_memories_kitchen_date
  ON meal_memories(kitchen_id, memory_date DESC);

CREATE TABLE IF NOT EXISTS memory_dishes (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  memory_id INTEGER NOT NULL REFERENCES meal_memories(id) ON DELETE CASCADE,
  dish_id INTEGER,
  dish_name TEXT NOT NULL,
  rating REAL,
  note TEXT NOT NULL DEFAULT ''
);

CREATE INDEX IF NOT EXISTS idx_memory_dishes_memory
  ON memory_dishes(memory_id);

CREATE INDEX IF NOT EXISTS idx_memory_dishes_dish
  ON memory_dishes(dish_id);

CREATE TABLE IF NOT EXISTS memory_participants (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  memory_id INTEGER NOT NULL REFERENCES meal_memories(id) ON DELETE CASCADE,
  user_id TEXT,
  display_name TEXT NOT NULL,
  role TEXT NOT NULL DEFAULT 'diner',
  UNIQUE(memory_id, user_id)
);

CREATE INDEX IF NOT EXISTS idx_memory_participants_user
  ON memory_participants(user_id, memory_id);

CREATE TABLE IF NOT EXISTS memory_photos (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  memory_id INTEGER NOT NULL REFERENCES meal_memories(id) ON DELETE CASCADE,
  uploader_id TEXT NOT NULL,
  uploader_name TEXT NOT NULL DEFAULT '朋友',
  image_path TEXT NOT NULL,
  caption TEXT NOT NULL DEFAULT '',
  dish_id INTEGER,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

CREATE INDEX IF NOT EXISTS idx_memory_photos_memory
  ON memory_photos(memory_id, created_at ASC);

CREATE INDEX IF NOT EXISTS idx_memory_photos_dish
  ON memory_photos(dish_id);

CREATE TABLE IF NOT EXISTS memory_notes (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  memory_id INTEGER NOT NULL REFERENCES meal_memories(id) ON DELETE CASCADE,
  author_id TEXT NOT NULL,
  author_name TEXT NOT NULL DEFAULT '朋友',
  content TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now'))
);

CREATE INDEX IF NOT EXISTS idx_memory_notes_memory
  ON memory_notes(memory_id, created_at ASC);
