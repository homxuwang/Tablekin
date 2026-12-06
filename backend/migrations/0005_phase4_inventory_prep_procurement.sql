-- 0005_phase4_inventory_prep_procurement.sql
-- Tablekin 2.0 Phase 4: Lightweight/Smart/Exact Inventory Modes, Reservations & Multi-Order Procurement
-- Fully backward-compatible: existing kitchens retain exact behavior unless link_ingredients = 0 (light).

PRAGMA foreign_keys = ON;

-- 1. Kitchen-level inventory mode ('light' | 'smart' | 'exact')
ALTER TABLE kitchens ADD COLUMN inventory_mode TEXT NOT NULL DEFAULT 'exact';
UPDATE kitchens SET inventory_mode = 'light' WHERE link_ingredients = 0;

-- 2. Dish manual prep status for lightweight mode ('ready' | 'need_buy' | 'reservation' | 'unavailable')
ALTER TABLE dishes ADD COLUMN prep_status TEXT NOT NULL DEFAULT 'ready';

-- 3. Ingredient qualitative status for smart mode ('in_stock' | 'low' | 'out' | 'unknown')
ALTER TABLE ingredients ADD COLUMN stock_status TEXT NOT NULL DEFAULT 'in_stock';
UPDATE ingredients
SET stock_status = CASE
  WHEN stock <= 0 THEN 'out'
  WHEN alert_threshold > 0 AND stock <= alert_threshold THEN 'low'
  ELSE 'in_stock'
END;

-- 4. Stock reservations for future/accepted orders in exact mode (idempotent per order + ingredient)
CREATE TABLE IF NOT EXISTS stock_reservations (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kitchen_id INTEGER NOT NULL REFERENCES kitchens(id) ON DELETE CASCADE,
  order_id INTEGER NOT NULL REFERENCES orders(id) ON DELETE CASCADE,
  ingredient_id INTEGER NOT NULL REFERENCES ingredients(id) ON DELETE CASCADE,
  amount REAL NOT NULL,
  status TEXT NOT NULL DEFAULT 'reserved' CHECK (status IN ('reserved', 'consumed', 'released')),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  UNIQUE(order_id, ingredient_id)
);

CREATE INDEX IF NOT EXISTS idx_reservations_kitchen_status
  ON stock_reservations(kitchen_id, status, ingredient_id);
CREATE INDEX IF NOT EXISTS idx_reservations_order
  ON stock_reservations(order_id, status);

-- 5. Kitchen shopping / procurement list (supports manual items + multi-order auto-generated items)
CREATE TABLE IF NOT EXISTS shopping_list_items (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kitchen_id INTEGER NOT NULL REFERENCES kitchens(id) ON DELETE CASCADE,
  ingredient_id INTEGER REFERENCES ingredients(id) ON DELETE SET NULL,
  name TEXT NOT NULL,
  amount REAL,
  unit TEXT NOT NULL DEFAULT '',
  source_type TEXT NOT NULL DEFAULT 'manual' CHECK (source_type IN ('manual', 'order', 'shortage')),
  source_order_ids TEXT NOT NULL DEFAULT '[]',
  note TEXT NOT NULL DEFAULT '',
  checked INTEGER NOT NULL DEFAULT 0,
  created_by TEXT REFERENCES users(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_shopping_kitchen_checked
  ON shopping_list_items(kitchen_id, checked, id DESC);
