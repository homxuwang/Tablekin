-- Curated common dish catalog stored in D1 with B-tree & FTS5 search indexes.
-- Allows the app to cache only a lightweight starter subset locally while
-- searching & paginating the full cloud catalog on demand.

CREATE TABLE IF NOT EXISTS dish_catalog (
  id TEXT PRIMARY KEY,
  category_id TEXT NOT NULL,
  category_order INTEGER NOT NULL DEFAULT 0,
  category_zh TEXT NOT NULL,
  category_en TEXT NOT NULL,
  menu_category_zh TEXT NOT NULL,
  menu_category_en TEXT NOT NULL,
  name_zh TEXT NOT NULL,
  name_en TEXT NOT NULL,
  description_zh TEXT NOT NULL DEFAULT '',
  description_en TEXT NOT NULL DEFAULT '',
  tags_zh_json TEXT NOT NULL DEFAULT '[]',
  tags_en_json TEXT NOT NULL DEFAULT '[]',
  is_signature INTEGER NOT NULL DEFAULT 0,
  popularity INTEGER NOT NULL DEFAULT 100,
  search_tokens TEXT NOT NULL DEFAULT '',
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);

-- B-tree indexes for instant category browsing, popularity sorting, and exact lookups
CREATE INDEX IF NOT EXISTS idx_dish_catalog_cat_pop
  ON dish_catalog(category_id, popularity DESC, id ASC);

CREATE INDEX IF NOT EXISTS idx_dish_catalog_pop
  ON dish_catalog(popularity DESC, category_order ASC, id ASC);

CREATE INDEX IF NOT EXISTS idx_dish_catalog_name_zh
  ON dish_catalog(name_zh);

-- FTS5 full-text search index (pre-tokenized with CJK unigrams/bigrams + English words
-- so 1-char, 2-char, multi-char Chinese and English prefix queries all hit the index).
CREATE VIRTUAL TABLE IF NOT EXISTS dish_catalog_fts USING fts5(
  name_zh,
  name_en,
  search_tokens,
  content='dish_catalog',
  content_rowid='rowid',
  tokenize='unicode61 remove_diacritics 2'
);

CREATE TRIGGER IF NOT EXISTS dish_catalog_ai AFTER INSERT ON dish_catalog BEGIN
  INSERT INTO dish_catalog_fts(rowid, name_zh, name_en, search_tokens)
  VALUES (new.rowid, new.name_zh, new.name_en, new.search_tokens);
END;

CREATE TRIGGER IF NOT EXISTS dish_catalog_ad AFTER DELETE ON dish_catalog BEGIN
  INSERT INTO dish_catalog_fts(dish_catalog_fts, rowid, name_zh, name_en, search_tokens)
  VALUES ('delete', old.rowid, old.name_zh, old.name_en, old.search_tokens);
END;

CREATE TRIGGER IF NOT EXISTS dish_catalog_au AFTER UPDATE ON dish_catalog BEGIN
  INSERT INTO dish_catalog_fts(dish_catalog_fts, rowid, name_zh, name_en, search_tokens)
  VALUES ('delete', old.rowid, old.name_zh, old.name_en, old.search_tokens);
  INSERT INTO dish_catalog_fts(rowid, name_zh, name_en, search_tokens)
  VALUES (new.rowid, new.name_zh, new.name_en, new.search_tokens);
END;
