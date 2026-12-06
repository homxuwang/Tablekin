-- 003_ingredient_link_and_expiry.sql
-- Per-kitchen toggle to link menu dishes with home ingredients,
-- plus optional expiration date on home ingredients.

ALTER TABLE public.kitchens
  ADD COLUMN IF NOT EXISTS link_ingredients boolean NOT NULL DEFAULT true;

ALTER TABLE public.ingredients
  ADD COLUMN IF NOT EXISTS expires_at date;
