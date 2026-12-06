// Phase 4 Inventory, Prep Recommendation & Safe Procurement Engine for Tablekin 2.0
// Pure deterministic business logic (zero AI required):
// - Three kitchen inventory modes: 'light' | 'smart' | 'exact'
// - Safe unit canonicalization (only merges reliable same-dimension units; never forces incompatible units together)
// - Deterministic dish recommendations: expiring_priority, can_make_now, almost_ready, need_buy

export type InventoryMode = 'light' | 'smart' | 'exact';
export type DishPrepStatus = 'ready' | 'need_buy' | 'reservation' | 'unavailable';
export type IngredientStockStatus = 'in_stock' | 'low' | 'out' | 'unknown';

const VALID_INVENTORY_MODES = new Set<InventoryMode>(['light', 'smart', 'exact']);
const VALID_PREP_STATUSES = new Set<DishPrepStatus>(['ready', 'need_buy', 'reservation', 'unavailable']);
const VALID_STOCK_STATUSES = new Set<IngredientStockStatus>(['in_stock', 'low', 'out', 'unknown']);

export function normalizeInventoryMode(raw: unknown, linkIngredientsFallback = true): InventoryMode {
  const s = String(raw ?? '').trim().toLowerCase() as InventoryMode;
  if (VALID_INVENTORY_MODES.has(s)) return s;
  return linkIngredientsFallback ? 'exact' : 'light';
}

export function normalizePrepStatus(raw: unknown): DishPrepStatus {
  const s = String(raw ?? 'ready').trim().toLowerCase() as DishPrepStatus;
  return VALID_PREP_STATUSES.has(s) ? s : 'ready';
}

export function normalizeStockStatus(raw: unknown): IngredientStockStatus {
  const s = String(raw ?? 'in_stock').trim().toLowerCase() as IngredientStockStatus;
  return VALID_STOCK_STATUSES.has(s) ? s : 'in_stock';
}

export function deriveStockStatusFromNumbers(stock: number, alertThreshold: number): IngredientStockStatus {
  if (stock <= 0) return 'out';
  if (alertThreshold > 0 && stock <= alertThreshold) return 'low';
  return 'in_stock';
}

function round1(n: number): number {
  return Math.round(n * 10) / 10;
}

// ---------------------------------------------------------------------------
// Safe Unit Canonicalization & Multi-Order Procurement Merging
// ---------------------------------------------------------------------------

interface CanonicalUnit {
  family: string;
  baseUnit: string;
  factor: number; // multiply amount by factor to get baseUnit
}

const UNIT_CONVERSIONS: Record<string, CanonicalUnit> = {
  g: { family: 'mass', baseUnit: 'g', factor: 1 },
  克: { family: 'mass', baseUnit: 'g', factor: 1 },
  kg: { family: 'mass', baseUnit: 'g', factor: 1000 },
  千克: { family: 'mass', baseUnit: 'g', factor: 1000 },
  公斤: { family: 'mass', baseUnit: 'g', factor: 1000 },
  斤: { family: 'mass', baseUnit: 'g', factor: 500 },
  两: { family: 'mass', baseUnit: 'g', factor: 50 },
  ml: { family: 'volume', baseUnit: 'ml', factor: 1 },
  毫升: { family: 'volume', baseUnit: 'ml', factor: 1 },
  l: { family: 'volume', baseUnit: 'ml', factor: 1000 },
  升: { family: 'volume', baseUnit: 'ml', factor: 1000 },
};

export interface RawProcurementNeed {
  ingredientId: number | null;
  name: string;
  amount: number | null; // null for qualitative (smart/light) needs
  unit: string;
  orderId: number;
  dishNames: string[];
}

export interface MergedProcurementItem {
  key: string;
  ingredient_id: number | null;
  name: string;
  amount: number | null;
  unit: string;
  order_ids: number[];
  dish_names: string[];
  unit_unmerged: boolean;
}

/**
 * Safely merges procurement needs across multiple orders:
 * - Same ingredient (by normalized name) + compatible metric units (e.g. g + kg -> g/kg, ml + L -> ml/L) are summed accurately.
 * - Same ingredient + identical countable unit (e.g. 个 + 个) are summed.
 * - Incompatible units (e.g. "500g" vs "2条" or numeric vs qualitative) are NEVER force-merged; they stay separate with `unit_unmerged: true`.
 */
export function mergeProcurementNeeds(needs: RawProcurementNeed[]): MergedProcurementItem[] {
  const buckets = new Map<
    string,
    {
      ingredientId: number | null;
      name: string;
      familyKey: string;
      displayUnit: string;
      amount: number | null;
      orderIds: Set<number>;
      dishNames: Set<string>;
      isMass: boolean;
      isVolume: boolean;
    }
  >();

  // Track how many distinct unit buckets exist per normalized ingredient name
  const nameToBucketKeys = new Map<string, Set<string>>();

  for (const item of needs) {
    const cleanName = item.name.trim();
    if (!cleanName) continue;
    const normName = cleanName.toLowerCase();
    const rawUnit = item.unit.trim();
    const normUnit = rawUnit.toLowerCase();

    let familyKey: string;
    let displayUnit = rawUnit;
    let scaledAmount = item.amount;
    let isMass = false;
    let isVolume = false;

    if (item.amount == null || !Number.isFinite(item.amount) || item.amount <= 0) {
      familyKey = `qual:${normUnit || '份'}`;
      scaledAmount = null;
      displayUnit = rawUnit || '适量';
    } else if (UNIT_CONVERSIONS[normUnit]) {
      const conv = UNIT_CONVERSIONS[normUnit];
      familyKey = `metric:${conv.family}`;
      scaledAmount = item.amount * conv.factor;
      displayUnit = conv.baseUnit;
      isMass = conv.family === 'mass';
      isVolume = conv.family === 'volume';
    } else {
      familyKey = `exact:${normUnit || '份'}`;
      displayUnit = rawUnit || '份';
    }

    const bucketKey = `${normName}::${familyKey}`;
    const nameSet = nameToBucketKeys.get(normName) ?? new Set<string>();
    nameSet.add(bucketKey);
    nameToBucketKeys.set(normName, nameSet);

    const existing = buckets.get(bucketKey);
    if (!existing) {
      buckets.set(bucketKey, {
        ingredientId: item.ingredientId,
        name: cleanName,
        familyKey,
        displayUnit,
        amount: scaledAmount != null ? round1(scaledAmount) : null,
        orderIds: new Set([item.orderId]),
        dishNames: new Set(item.dishNames),
        isMass,
        isVolume,
      });
    } else {
      if (existing.ingredientId == null && item.ingredientId != null) {
        existing.ingredientId = item.ingredientId;
      }
      if (existing.amount != null && scaledAmount != null) {
        existing.amount = round1(existing.amount + scaledAmount);
      }
      existing.orderIds.add(item.orderId);
      for (const dn of item.dishNames) existing.dishNames.add(dn);
    }
  }

  const out: MergedProcurementItem[] = [];
  for (const [key, b] of buckets.entries()) {
    const normName = b.name.toLowerCase();
    const unitUnmerged = (nameToBucketKeys.get(normName)?.size ?? 1) > 1;
    let finalAmount = b.amount;
    let finalUnit = b.displayUnit;

    // Present large metric quantities nicely (e.g. 1500g -> 1.5kg, 1200ml -> 1.2L)
    if (finalAmount != null && b.isMass && finalAmount >= 1000) {
      finalAmount = round1(finalAmount / 1000);
      finalUnit = 'kg';
    } else if (finalAmount != null && b.isVolume && finalAmount >= 1000) {
      finalAmount = round1(finalAmount / 1000);
      finalUnit = 'L';
    }

    out.push({
      key,
      ingredient_id: b.ingredientId,
      name: b.name,
      amount: finalAmount,
      unit: finalUnit,
      order_ids: Array.from(b.orderIds).sort((a, c) => a - c),
      dish_names: Array.from(b.dishNames),
      unit_unmerged: unitUnmerged,
    });
  }

  return out.sort((a, b) => a.name.localeCompare(b.name, 'zh-Hans-CN'));
}

// ---------------------------------------------------------------------------
// Deterministic Prep Recommendations Engine
// ---------------------------------------------------------------------------

export interface PrepDishRow {
  id: number;
  name: string;
  category_id: number | null;
  image_path: string | null;
  is_available: number;
  is_signature: number;
  prep_status: string;
}

export interface PrepIngredientRow {
  id: number;
  name: string;
  unit: string;
  stock: number;
  alert_threshold: number;
  stock_status: string;
  expires_at: string | null;
}

export interface PrepRecipeRow {
  dish_id: number;
  ingredient_id: number;
  amount: number;
}

export interface DishRecommendationItem {
  dish_id: number;
  dish_name: string;
  image_path: string | null;
  is_signature: boolean;
  prep_status: DishPrepStatus;
  bucket: 'expiring_priority' | 'can_make_now' | 'almost_ready' | 'need_buy';
  reason: string;
  can_make: number | null;
  missing_ingredients: { ingredient_id: number; name: string; short: number | null; unit: string }[];
  expiring_ingredients: { ingredient_id: number; name: string; expires_at: string }[];
}

export function computePrepRecommendations(params: {
  inventoryMode: InventoryMode;
  dishes: PrepDishRow[];
  ingredients: PrepIngredientRow[];
  recipes: PrepRecipeRow[];
  reservedByIngredient: Map<number, number>;
  today: string;
  soonLimit: string;
}): {
  expiring_priority: DishRecommendationItem[];
  can_make_now: DishRecommendationItem[];
  almost_ready: DishRecommendationItem[];
  need_buy: DishRecommendationItem[];
} {
  const ingById = new Map(params.ingredients.map((i) => [Number(i.id), i]));
  const recipesByDish = new Map<number, PrepRecipeRow[]>();
  for (const r of params.recipes) {
    const list = recipesByDish.get(Number(r.dish_id)) ?? [];
    list.push(r);
    recipesByDish.set(Number(r.dish_id), list);
  }

  const expiringPriority: DishRecommendationItem[] = [];
  const canMakeNow: DishRecommendationItem[] = [];
  const almostReady: DishRecommendationItem[] = [];
  const needBuy: DishRecommendationItem[] = [];

  for (const dish of params.dishes) {
    if (Number(dish.is_available ?? 1) === 0) continue;
    const prepStatus = normalizePrepStatus(dish.prep_status);
    if (prepStatus === 'unavailable') continue;

    const base = {
      dish_id: Number(dish.id),
      dish_name: String(dish.name),
      image_path: dish.image_path ? String(dish.image_path) : null,
      is_signature: Number(dish.is_signature ?? 0) !== 0,
      prep_status: prepStatus,
    };

    if (params.inventoryMode === 'light') {
      if (prepStatus === 'ready') {
        canMakeNow.push({
          ...base,
          bucket: 'can_make_now',
          reason: '已标记为今日可做',
          can_make: null,
          missing_ingredients: [],
          expiring_ingredients: [],
        });
      } else {
        needBuy.push({
          ...base,
          bucket: 'need_buy',
          reason: prepStatus === 'reservation' ? '接受提前预约备菜' : '需提前买菜再做',
          can_make: null,
          missing_ingredients: [],
          expiring_ingredients: [],
        });
      }
      continue;
    }

    const rows = recipesByDish.get(Number(dish.id)) ?? [];
    if (rows.length === 0) {
      canMakeNow.push({
        ...base,
        bucket: 'can_make_now',
        reason: '不限食材余量，随时可做',
        can_make: null,
        missing_ingredients: [],
        expiring_ingredients: [],
      });
      continue;
    }

    let hasExpired = false;
    let canMake: number | null = null;
    const missing: { ingredient_id: number; name: string; short: number | null; unit: string }[] = [];
    const expiring: { ingredient_id: number; name: string; expires_at: string }[] = [];

    for (const r of rows) {
      const ing = ingById.get(Number(r.ingredient_id));
      if (!ing || Number(r.amount) <= 0) continue;
      if (ing.expires_at) {
        const expDay = ing.expires_at.slice(0, 10);
        if (expDay < params.today) {
          hasExpired = true;
          missing.push({
            ingredient_id: Number(ing.id),
            name: `${ing.name}（已过期）`,
            short: params.inventoryMode === 'exact' ? round1(Number(r.amount)) : null,
            unit: ing.unit,
          });
          continue;
        } else if (expDay <= params.soonLimit) {
          expiring.push({
            ingredient_id: Number(ing.id),
            name: ing.name,
            expires_at: expDay,
          });
        }
      }

      if (params.inventoryMode === 'smart') {
        const st = normalizeStockStatus(ing.stock_status);
        if (st === 'out') {
          missing.push({
            ingredient_id: Number(ing.id),
            name: ing.name,
            short: null,
            unit: ing.unit,
          });
        }
      } else {
        // exact mode uses available stock = max(0, stock - active reserved)
        const reserved = params.reservedByIngredient.get(Number(ing.id)) ?? 0;
        const available = Math.max(0, round1(Number(ing.stock) - reserved));
        const possible = Math.floor(available / Number(r.amount));
        canMake = canMake === null ? possible : Math.min(canMake, possible);
        if (possible <= 0) {
          missing.push({
            ingredient_id: Number(ing.id),
            name: ing.name,
            short: round1(Math.max(0, Number(r.amount) - available)),
            unit: ing.unit,
          });
        }
      }
    }

    if (missing.length === 0 && !hasExpired) {
      if (expiring.length > 0) {
        expiringPriority.push({
          ...base,
          bucket: 'expiring_priority',
          reason: `优先消耗临期食材：${expiring.map((e) => e.name).join('、')}`,
          can_make: canMake,
          missing_ingredients: [],
          expiring_ingredients: expiring,
        });
      } else {
        canMakeNow.push({
          ...base,
          bucket: 'can_make_now',
          reason: canMake != null ? `家里食材充足，可做 ${canMake} 份` : '家里食材齐全，现在可做',
          can_make: canMake,
          missing_ingredients: [],
          expiring_ingredients: [],
        });
      }
    } else if (missing.length <= 2) {
      almostReady.push({
        ...base,
        bucket: 'almost_ready',
        reason: `只差 ${missing.length} 样：${missing.map((m) => m.name).join('、')}`,
        can_make: 0,
        missing_ingredients: missing,
        expiring_ingredients: expiring,
      });
    } else {
      needBuy.push({
        ...base,
        bucket: 'need_buy',
        reason: `缺 ${missing.length} 样食材`,
        can_make: 0,
        missing_ingredients: missing,
        expiring_ingredients: expiring,
      });
    }
  }

  // Prioritize signature dishes within each bucket
  const sortBucket = (a: DishRecommendationItem, b: DishRecommendationItem) => {
    if (a.is_signature !== b.is_signature) return a.is_signature ? -1 : 1;
    return a.dish_id - b.dish_id;
  };
  expiringPriority.sort(sortBucket);
  canMakeNow.sort(sortBucket);
  almostReady.sort((a, b) => {
    if (a.missing_ingredients.length !== b.missing_ingredients.length) {
      return a.missing_ingredients.length - b.missing_ingredients.length;
    }
    return sortBucket(a, b);
  });
  needBuy.sort(sortBucket);

  return {
    expiring_priority: expiringPriority,
    can_make_now: canMakeNow,
    almost_ready: almostReady,
    need_buy: needBuy,
  };
}
