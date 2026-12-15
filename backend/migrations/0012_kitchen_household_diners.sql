-- Household diner profiles: supports both non-app family/friends (e.g. kids, elders)
-- and persistent dietary rules / allergen notes linked to kitchen members.
CREATE TABLE IF NOT EXISTS kitchen_household_profiles (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kitchen_id INTEGER NOT NULL REFERENCES kitchens(id) ON DELETE CASCADE,
  member_id INTEGER REFERENCES kitchen_members(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  relation_label TEXT NOT NULL DEFAULT '',
  is_non_app INTEGER NOT NULL DEFAULT 1,
  food_rules_json TEXT NOT NULL DEFAULT '[]',
  note TEXT NOT NULL DEFAULT '',
  created_by TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);

CREATE INDEX IF NOT EXISTS idx_household_profiles_kitchen
  ON kitchen_household_profiles(kitchen_id, is_non_app, id);

CREATE UNIQUE INDEX IF NOT EXISTS idx_household_profiles_member
  ON kitchen_household_profiles(kitchen_id, member_id)
  WHERE member_id IS NOT NULL;
