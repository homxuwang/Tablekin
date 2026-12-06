-- 0003_phase2_private_bistro.sql
-- Tablekin 2.0 Phase 2: Private Bistro Profile, Operating Status, Menu Style & Signature Dishes
-- All columns are nullable or carry safe defaults so existing kitchens and dishes remain 100% compatible.

ALTER TABLE kitchens ADD COLUMN avatar_path TEXT;
ALTER TABLE kitchens ADD COLUMN theme_id TEXT NOT NULL DEFAULT 'retro_bistro';
ALTER TABLE kitchens ADD COLUMN story TEXT NOT NULL DEFAULT '';
ALTER TABLE kitchens ADD COLUMN chef_bio TEXT NOT NULL DEFAULT '';
ALTER TABLE kitchens ADD COLUMN open_status TEXT NOT NULL DEFAULT 'open';
ALTER TABLE kitchens ADD COLUMN booking_hours TEXT NOT NULL DEFAULT '';
ALTER TABLE kitchens ADD COLUMN menu_style TEXT NOT NULL DEFAULT 'list';

ALTER TABLE dishes ADD COLUMN is_signature INTEGER NOT NULL DEFAULT 0;
