-- 0006_phase5_friends_wishes_invites_social.sql
-- Tablekin 2.0 Phase 5: Independent Friendships, Blocks/Reports, Dish Wishes, Treat Invitations & Dish Reactions

PRAGMA foreign_keys = ON;

-- 1. Personal friend invite code on users (lazy-populated, avoids exposing email addresses)
ALTER TABLE users ADD COLUMN friend_code TEXT;
CREATE UNIQUE INDEX IF NOT EXISTS idx_users_friend_code
  ON users(friend_code) WHERE friend_code IS NOT NULL;

-- 2. Independent friendships (separate from kitchen membership)
CREATE TABLE IF NOT EXISTS friendships (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  user_low TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  user_high TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  requester_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  addressee_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted', 'declined')),
  note TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  UNIQUE(user_low, user_high)
);

CREATE INDEX IF NOT EXISTS idx_friendships_low ON friendships(user_low, status);
CREATE INDEX IF NOT EXISTS idx_friendships_high ON friendships(user_high, status);
CREATE INDEX IF NOT EXISTS idx_friendships_addressee ON friendships(addressee_id, status);

-- 3. User block list & abuse reports (privacy & safety controls)
CREATE TABLE IF NOT EXISTS user_blocks (
  blocker_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  blocked_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  PRIMARY KEY (blocker_id, blocked_id)
);

CREATE INDEX IF NOT EXISTS idx_user_blocks_blocked ON user_blocks(blocked_id);

CREATE TABLE IF NOT EXISTS user_reports (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  reporter_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  target_user_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  kitchen_id INTEGER REFERENCES kitchens(id) ON DELETE SET NULL,
  reason TEXT NOT NULL,
  detail TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'open',
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_user_reports_reporter ON user_reports(reporter_id, id DESC);

-- 4. Dish Wish Pool (美食许愿池)
CREATE TABLE IF NOT EXISTS dish_wishes (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kitchen_id INTEGER NOT NULL REFERENCES kitchens(id) ON DELETE CASCADE,
  requester_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  requester_name TEXT NOT NULL DEFAULT '朋友',
  dish_id INTEGER REFERENCES dishes(id) ON DELETE SET NULL,
  dish_name TEXT NOT NULL,
  note TEXT NOT NULL DEFAULT '',
  preferred_date TEXT,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'accepted', 'deferred', 'declined', 'fulfilled')),
  chef_reply TEXT NOT NULL DEFAULT '',
  created_dish_id INTEGER REFERENCES dishes(id) ON DELETE SET NULL,
  created_order_id INTEGER REFERENCES orders(id) ON DELETE SET NULL,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  updated_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now'))
);

CREATE INDEX IF NOT EXISTS idx_dish_wishes_kitchen ON dish_wishes(kitchen_id, status, id DESC);
CREATE INDEX IF NOT EXISTS idx_dish_wishes_requester ON dish_wishes(requester_id, id DESC);

-- 5. Treat Invitations (请客邀请函)
CREATE TABLE IF NOT EXISTS treat_invitations (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kitchen_id INTEGER NOT NULL REFERENCES kitchens(id) ON DELETE CASCADE,
  host_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  host_name TEXT NOT NULL DEFAULT '主厨',
  invitee_id TEXT REFERENCES users(id) ON DELETE SET NULL,
  invitee_name TEXT NOT NULL DEFAULT '',
  code TEXT NOT NULL UNIQUE,
  title TEXT NOT NULL,
  message TEXT NOT NULL DEFAULT '',
  meal_date TEXT NOT NULL,
  meal_time TEXT NOT NULL DEFAULT '18:30',
  recommended_dish_ids TEXT NOT NULL DEFAULT '[]',
  recommended_dish_names TEXT NOT NULL DEFAULT '[]',
  status TEXT NOT NULL DEFAULT 'sent' CHECK (status IN ('sent', 'accepted', 'declined', 'cancelled')),
  rsvp_note TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  responded_at TEXT
);

CREATE INDEX IF NOT EXISTS idx_treat_inv_kitchen ON treat_invitations(kitchen_id, id DESC);
CREATE INDEX IF NOT EXISTS idx_treat_inv_invitee ON treat_invitations(invitee_id, id DESC);
CREATE INDEX IF NOT EXISTS idx_treat_inv_host ON treat_invitations(host_id, id DESC);

-- 6. Dish Reactions (likes, favorites, light foodie emojis)
CREATE TABLE IF NOT EXISTS dish_reactions (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  kitchen_id INTEGER NOT NULL REFERENCES kitchens(id) ON DELETE CASCADE,
  dish_id INTEGER NOT NULL REFERENCES dishes(id) ON DELETE CASCADE,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  kind TEXT NOT NULL CHECK (kind IN ('like', 'favorite', 'yummy', 'want')),
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ', 'now')),
  UNIQUE(dish_id, user_id, kind)
);

CREATE INDEX IF NOT EXISTS idx_dish_reactions_dish ON dish_reactions(dish_id, kind);
CREATE INDEX IF NOT EXISTS idx_dish_reactions_user_fav ON dish_reactions(user_id, kind, id DESC);
