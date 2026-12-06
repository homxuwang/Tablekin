// Provider-abstracted AI Menu Service for Tablekin 2.0 (Phase 3)
// - Server-side API key management only (never exposed to clients)
// - Clean provider interfaces: TextParserProvider, VisionProvider, RecipeExtractionProvider, ImageGenerationProvider
// - Strict JSON Schema validation & sanitization on all LLM/fallback outputs
// - Deterministic Chinese home-cooking fallback when cloud AI keys are unconfigured or upstream fails

export type AiMode = 'text' | 'photo' | 'batch_photo' | 'recipe_extract';

export interface AiSuggestedIngredient {
  name: string;
  amount: number;
  unit: string;
}

export interface AiDishDraftCandidate {
  name: string;
  categoryName: string;
  description: string;
  recipe: string;
  tags: string[];
  imagePaths: string[];
  suggestedIngredients: AiSuggestedIngredient[];
  isSignature: boolean;
  confidence: number;
}

export interface AiGenerationResult {
  provider: string;
  model: string;
  degraded: boolean;
  warning: string;
  drafts: AiDishDraftCandidate[];
}

export interface AiImageInput {
  path: string;
  mimeType: string;
  base64: string;
  filenameHint?: string;
}

export interface TextParserProvider {
  parseNaturalLanguageMenu(input: {
    prompt: string;
    existingCategories: string[];
    maxDishes: number;
  }): Promise<AiGenerationResult>;
}

export interface VisionProvider {
  recognizeFoodPhotos(input: {
    images: AiImageInput[];
    hint: string;
    existingCategories: string[];
  }): Promise<AiGenerationResult>;
}

export interface RecipeExtractionProvider {
  extractRecipe(input: {
    recipeText: string;
    images: AiImageInput[];
    existingCategories: string[];
  }): Promise<AiGenerationResult>;
}

export interface ImageGenerationProvider {
  generateDishIllustration(input: {
    dishName: string;
    style: 'retro_bistro' | 'watercolor' | 'woodblock';
  }): Promise<{ supported: false; reason: string } | { supported: true; mimeType: string; bytes: Uint8Array }>;
}

export interface AiRuntimeConfig {
  provider: string; // 'auto' | 'openai_compatible' | 'fallback'
  apiKey: string;
  apiBaseUrl: string;
  textModel: string;
  visionModel: string;
  dailyQuota: number;
}

export function resolveAiConfig(env: {
  AI_PROVIDER?: string;
  AI_API_KEY?: string;
  AI_API_BASE_URL?: string;
  AI_TEXT_MODEL?: string;
  AI_VISION_MODEL?: string;
  AI_DAILY_QUOTA?: string;
}): AiRuntimeConfig {
  const apiKey = (env.AI_API_KEY ?? '').trim();
  const requested = (env.AI_PROVIDER ?? 'auto').trim().toLowerCase();
  const provider =
    requested === 'fallback'
      ? 'fallback'
      : apiKey
        ? 'openai_compatible'
        : 'fallback';
  const apiBaseUrl = (env.AI_API_BASE_URL ?? 'https://api.openai.com/v1').trim().replace(/\/+$/, '');
  const textModel = (env.AI_TEXT_MODEL ?? 'gpt-4o-mini').trim() || 'gpt-4o-mini';
  const visionModel = (env.AI_VISION_MODEL ?? textModel).trim() || textModel;
  const parsedQuota = Number.parseInt(String(env.AI_DAILY_QUOTA ?? '50'), 10);
  const dailyQuota = Number.isFinite(parsedQuota) && parsedQuota > 0 ? Math.min(parsedQuota, 500) : 50;

  return {
    provider,
    apiKey,
    apiBaseUrl,
    textModel,
    visionModel,
    dailyQuota,
  };
}

// ---------------------------------------------------------------------------
// Strict Schema Sanitization & Validation
// ---------------------------------------------------------------------------

function stripUnsafeText(raw: unknown, maxLen: number): string {
  const s = String(raw ?? '')
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, '')
    .replace(/<[^>]{1,120}>/g, '')
    .trim();
  return s.length > maxLen ? s.slice(0, maxLen).trim() : s;
}

function sanitizeTags(raw: unknown): string[] {
  if (!Array.isArray(raw)) return [];
  const seen = new Set<string>();
  const out: string[] = [];
  for (const item of raw) {
    const clean = stripUnsafeText(item, 16).replace(/[,，#"'`]/g, '').trim();
    if (!clean || seen.has(clean)) continue;
    seen.add(clean);
    out.push(clean);
    if (out.length >= 8) break;
  }
  return out;
}

function sanitizeIngredients(raw: unknown): AiSuggestedIngredient[] {
  if (!Array.isArray(raw)) return [];
  const seen = new Set<string>();
  const out: AiSuggestedIngredient[] = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== 'object') continue;
    const obj = entry as Record<string, unknown>;
    const name = stripUnsafeText(obj.name, 24);
    if (!name || seen.has(name.toLowerCase())) continue;
    const rawAmount = Number(obj.amount ?? 1);
    const amount = Number.isFinite(rawAmount) && rawAmount > 0 && rawAmount <= 10000
      ? Math.round(rawAmount * 10) / 10
      : 1;
    const unit = stripUnsafeText(obj.unit ?? '份', 10) || '份';
    seen.add(name.toLowerCase());
    out.push({ name, amount, unit });
    if (out.length >= 20) break;
  }
  return out;
}

export function sanitizeImagePaths(raw: unknown, allowedPrefixPaths?: Set<string>): string[] {
  if (!Array.isArray(raw)) return [];
  const out: string[] = [];
  for (const item of raw) {
    const p = String(item ?? '').trim();
    if (!p || p.includes('..') || p.startsWith('/') || p.includes('://')) continue;
    const isValidKey =
      /^[a-zA-Z0-9_-]+\/(?:dishes|kitchens)\/[a-zA-Z0-9._-]+$/.test(p) ||
      /^(?:dishes|covers|kitchens)\/[a-zA-Z0-9._-]+$/.test(p);
    if (!isValidKey) continue;
    if (allowedPrefixPaths && !allowedPrefixPaths.has(p)) continue;
    if (!out.includes(p)) out.push(p);
    if (out.length >= 9) break;
  }
  return out;
}

export function validateAiDishDraftList(
  rawList: unknown,
  options?: { maxDishes?: number; allowedImagePaths?: Set<string> },
): AiDishDraftCandidate[] {
  const maxDishes = Math.min(Math.max(options?.maxDishes ?? 20, 1), 20);
  if (!Array.isArray(rawList)) return [];

  const out: AiDishDraftCandidate[] = [];
  for (const item of rawList) {
    if (!item || typeof item !== 'object') continue;
    const obj = item as Record<string, unknown>;
    const name = stripUnsafeText(obj.name, 40);
    if (!name) continue;
    const categoryName = stripUnsafeText(obj.categoryName ?? obj.category_name ?? '家常热菜', 20) || '家常热菜';
    const description = stripUnsafeText(obj.description, 200);
    const recipe = stripUnsafeText(obj.recipe, 2000);
    const tags = sanitizeTags(obj.tags);
    const imagePaths = sanitizeImagePaths(obj.imagePaths ?? obj.image_paths, options?.allowedImagePaths);
    const suggestedIngredients = sanitizeIngredients(
      obj.suggestedIngredients ?? obj.suggested_ingredients,
    );
    const isSignature = obj.isSignature === true || obj.is_signature === true;
    const rawConf = Number(obj.confidence ?? 0.85);
    const confidence = Number.isFinite(rawConf)
      ? Math.max(0.1, Math.min(1.0, Math.round(rawConf * 100) / 100))
      : 0.85;

    out.push({
      name,
      categoryName,
      description,
      recipe,
      tags,
      imagePaths,
      suggestedIngredients,
      isSignature,
      confidence,
    });
    if (out.length >= maxDishes) break;
  }
  return out;
}

function extractJsonObject(text: string): unknown {
  const trimmed = text.trim();
  // Try direct parse first
  try {
    return JSON.parse(trimmed);
  } catch {
    // Strip markdown code fences if present
    const fenceMatch = trimmed.match(/```(?:json)?\s*([\s\S]*?)```/i);
    if (fenceMatch) {
      return JSON.parse(fenceMatch[1].trim());
    }
    const firstBrace = trimmed.indexOf('{');
    const lastBrace = trimmed.lastIndexOf('}');
    if (firstBrace >= 0 && lastBrace > firstBrace) {
      return JSON.parse(trimmed.slice(firstBrace, lastBrace + 1));
    }
    const firstBracket = trimmed.indexOf('[');
    const lastBracket = trimmed.lastIndexOf(']');
    if (firstBracket >= 0 && lastBracket > firstBracket) {
      return JSON.parse(trimmed.slice(firstBracket, lastBracket + 1));
    }
    throw new Error('invalid_ai_json');
  }
}

// ---------------------------------------------------------------------------
// Deterministic Chinese Culinary Knowledge Base & Fallback Provider
// ---------------------------------------------------------------------------

interface CulinaryTemplate {
  category: string;
  description: string;
  tags: string[];
  ingredients: AiSuggestedIngredient[];
  recipe: string;
  isSignature?: boolean;
}

const KNOWN_DISHES: Record<string, CulinaryTemplate> = {
  红烧肉: {
    category: '招牌硬菜',
    description: '五花肉慢炖收汁，色泽红亮，肥而不腻、入口即化。',
    tags: ['招牌', '家常', '下饭'],
    ingredients: [
      { name: '五花肉', amount: 500, unit: 'g' },
      { name: '冰糖', amount: 25, unit: 'g' },
      { name: '姜片', amount: 4, unit: '片' },
    ],
    recipe: '1. 五花肉切块冷水下锅焯水去腥。\n2. 炒糖色后下肉煸炒至微焦上色。\n3. 加料酒、生抽、老抽与开水，小火慢炖 45 分钟后大火收汁。',
    isSignature: true,
  },
  可乐鸡翅: {
    category: '家常热菜',
    description: '鸡中翅裹满焦糖可乐酱汁，甜咸适口，老少皆宜。',
    tags: ['家常', '甜咸', '快手'],
    ingredients: [
      { name: '鸡中翅', amount: 8, unit: '个' },
      { name: '可乐', amount: 300, unit: 'ml' },
      { name: '姜片', amount: 3, unit: '片' },
    ],
    recipe: '1. 鸡翅两面划刀焯水沥干。\n2. 锅中少油煎至两面金黄，加生抽与姜片翻炒。\n3. 倒入可乐没过鸡翅，中火焖煮 15 分钟收浓汤汁。',
  },
  番茄炒蛋: {
    category: '家常热菜',
    description: '滑嫩蛋花裹满酸甜番茄汁，最治愈的一碗家常下饭菜。',
    tags: ['家常', '酸甜', '快手'],
    ingredients: [
      { name: '番茄', amount: 2, unit: '个' },
      { name: '鸡蛋', amount: 3, unit: '个' },
    ],
    recipe: '1. 鸡蛋打散滑炒成型盛出。\n2. 番茄切块炒出红油沙汁，加少许盐和糖提鲜。\n3. 倒回鸡蛋快速翻匀，撒葱花出锅。',
  },
  西红柿炒鸡蛋: {
    category: '家常热菜',
    description: '滑嫩蛋花裹满酸甜番茄汁，最治愈的一碗家常下饭菜。',
    tags: ['家常', '酸甜', '快手'],
    ingredients: [
      { name: '番茄', amount: 2, unit: '个' },
      { name: '鸡蛋', amount: 3, unit: '个' },
    ],
    recipe: '1. 鸡蛋打散滑炒成型盛出。\n2. 番茄切块炒出沙汁，加少许盐和糖。\n3. 倒回鸡蛋快速翻匀即可。',
  },
  宫保鸡丁: {
    category: '家常热菜',
    description: '嫩滑鸡丁配酥脆花生，糊辣荔枝口，鲜香开胃。',
    tags: ['微辣', '下饭', '川味'],
    ingredients: [
      { name: '鸡胸肉', amount: 300, unit: 'g' },
      { name: '花生米', amount: 50, unit: 'g' },
      { name: '大葱', amount: 1, unit: '根' },
    ],
    recipe: '1. 鸡胸肉切丁上浆腌制，提前调好糖醋宫保汁。\n2. 干辣椒花椒炝锅，滑炒鸡丁至变色。\n3. 下葱段、宫保汁与炸花生米大火翻匀出锅。',
  },
  鱼香肉丝: {
    category: '家常热菜',
    description: '经典酸甜微辣鱼香汁，配木耳胡萝卜丝爽脆下饭。',
    tags: ['微辣', '酸甜', '下饭'],
    ingredients: [
      { name: '猪里脊', amount: 250, unit: 'g' },
      { name: '木耳', amount: 50, unit: 'g' },
      { name: '胡萝卜', amount: 0.5, unit: '根' },
    ],
    recipe: '1. 肉丝加淀粉腌制，配菜切丝备用。\n2. 郫县豆瓣酱与泡椒炒出红油。\n3. 滑入肉丝与配菜，烹入鱼香汁大火收亮。',
  },
  糖醋排骨: {
    category: '招牌硬菜',
    description: '外酥里嫩小排裹上琥珀糖醋汁，酸甜解腻。',
    tags: ['招牌', '酸甜', '下饭'],
    ingredients: [
      { name: '猪小排', amount: 500, unit: 'g' },
      { name: '冰糖', amount: 30, unit: 'g' },
      { name: '陈醋', amount: 30, unit: 'ml' },
    ],
    recipe: '1. 排骨焯水沥干，少油煎至表面金黄。\n2. 按经典糖醋比例调汁倒入，加温水没过排骨。\n3. 小火焖 30 分钟后大火收汁，撒白芝麻。',
    isSignature: true,
  },
  麻婆豆腐: {
    category: '家常热菜',
    description: '嫩豆腐滚烫入味，麻辣鲜香，一勺就能配半碗米饭。',
    tags: ['麻辣', '下饭', '川味'],
    ingredients: [
      { name: '嫩豆腐', amount: 1, unit: '盒' },
      { name: '牛肉末', amount: 80, unit: 'g' },
    ],
    recipe: '1. 豆腐切块淡盐水焯烫去豆腥。\n2. 肉末炒香下豆瓣酱、蒜末炒出红油。\n3. 加水烧开下豆腐焖 5 分钟，分两次勾芡撒花椒粉。',
  },
  拍黄瓜: {
    category: '清爽凉菜',
    description: '现拍脆爽黄瓜拌蒜泥香醋，清口解腻的开胃小菜。',
    tags: ['凉菜', '清爽', '快手'],
    ingredients: [
      { name: '黄瓜', amount: 2, unit: '根' },
      { name: '大蒜', amount: 4, unit: '瓣' },
    ],
    recipe: '1. 黄瓜拍裂切段，撒少许盐杀水 5 分钟。\n2. 淋蒜末、生抽、陈醋、香油与少许辣椒油拌匀。',
  },
  凉拌黄瓜: {
    category: '清爽凉菜',
    description: '清脆爽口，蒜香酸辣开胃，聚餐餐桌必备凉菜。',
    tags: ['凉菜', '清爽', '快手'],
    ingredients: [
      { name: '黄瓜', amount: 2, unit: '根' },
      { name: '大蒜', amount: 4, unit: '瓣' },
    ],
    recipe: '1. 黄瓜拍散切块。\n2. 加蒜末、香醋、生抽、香油与花生碎拌匀即可。',
  },
  酸菜鱼: {
    category: '招牌硬菜',
    description: '鲜嫩鱼片浸在老坛酸菜金汤里，酸爽开胃、汤鲜肉滑。',
    tags: ['招牌', '酸辣', '鲜香'],
    ingredients: [
      { name: '黑鱼', amount: 1, unit: '条' },
      { name: '酸菜', amount: 200, unit: 'g' },
    ],
    recipe: '1. 鱼骨煎香煮出奶白鱼汤，鱼片加蛋清淀粉腌制。\n2. 酸菜炒香入汤煮出酸味。\n3. 滑入鱼片烫熟，热油激香干辣椒与花椒。',
    isSignature: true,
  },
  清蒸鲈鱼: {
    category: '招牌硬菜',
    description: '鲜活鲈鱼大火清蒸，淋葱丝蒸鱼豉油，原汁原味。',
    tags: ['招牌', '清淡', '海鲜'],
    ingredients: [
      { name: '鲈鱼', amount: 1, unit: '条' },
      { name: '大葱', amount: 1, unit: '根' },
      { name: '生姜', amount: 1, unit: '块' },
    ],
    recipe: '1. 鲈鱼改刀抹料酒姜片，水开上锅蒸 8 分钟。\n2. 倒去蒸盘腥水，铺葱姜丝淋热油与蒸鱼豉油。',
    isSignature: true,
  },
  蒜蓉西兰花: {
    category: '清爽素菜',
    description: '翠绿爽脆的西兰花裹满蒜香，简单却百吃不厌。',
    tags: ['素菜', '清淡', '快手'],
    ingredients: [
      { name: '西兰花', amount: 1, unit: '颗' },
      { name: '大蒜', amount: 4, unit: '瓣' },
    ],
    recipe: '1. 西兰花掰小朵，盐水焯 1 分钟捞出。\n2. 蒜末炒香，下西兰花大火翻炒加盐与少许蚝油。',
  },
  酸辣土豆丝: {
    category: '清爽素菜',
    description: '根根爽脆的土豆丝配白醋干辣椒，清脆开胃。',
    tags: ['素菜', '酸辣', '快手'],
    ingredients: [
      { name: '土豆', amount: 2, unit: '个' },
      { name: '青椒', amount: 1, unit: '个' },
    ],
    recipe: '1. 土豆切细丝清水洗去淀粉。\n2. 干辣椒蒜末炝锅，大火爆炒土豆丝，沿锅边烹入白醋出锅。',
  },
  青椒土豆丝: {
    category: '清爽素菜',
    description: '家常脆炒土豆丝，清香爽脆不油腻。',
    tags: ['素菜', '家常', '快手'],
    ingredients: [
      { name: '土豆', amount: 2, unit: '个' },
      { name: '青椒', amount: 1, unit: '个' },
    ],
    recipe: '1. 土豆切丝淘洗沥干。\n2. 蒜片炝锅，先后下土豆丝与青椒丝大火快炒调味。',
  },
  辣椒炒肉: {
    category: '家常热菜',
    description: '湘味干香小炒，螺丝椒微焦带虎皮，配五花肉越嚼越香。',
    tags: ['香辣', '下饭', '湘味'],
    ingredients: [
      { name: '五花肉', amount: 250, unit: 'g' },
      { name: '青椒', amount: 200, unit: 'g' },
    ],
    recipe: '1. 青椒干锅煸出虎皮盛出。\n2. 五花肉煸出油脂，下蒜末豆豉炒香。\n3. 倒回青椒大火翻炒，加生抽蚝油调味。',
  },
  玉米排骨汤: {
    category: '暖胃汤羹',
    description: '甜玉米、胡萝卜与排骨小火慢煲，汤色清甜暖胃。',
    tags: ['汤羹', '清淡', '暖胃'],
    ingredients: [
      { name: '猪排骨', amount: 400, unit: 'g' },
      { name: '甜玉米', amount: 1, unit: '根' },
      { name: '胡萝卜', amount: 1, unit: '根' },
    ],
    recipe: '1. 排骨焯水洗净。\n2. 与玉米段、胡萝卜块、姜片一同入锅加足水。\n3. 大火烧开转小火炖 50 分钟，出锅前加盐调味。',
  },
  紫菜蛋花汤: {
    category: '暖胃汤羹',
    description: '五分钟快手暖胃汤，滴两滴香油鲜掉眉毛。',
    tags: ['汤羹', '清淡', '快手'],
    ingredients: [
      { name: '紫菜', amount: 15, unit: 'g' },
      { name: '鸡蛋', amount: 2, unit: '个' },
    ],
    recipe: '1. 水开下紫菜、虾皮与少许盐。\n2. 淋入搅匀蛋液推成蛋花，关火滴香油撒葱花。',
  },
  蛋炒饭: {
    category: '主食面点',
    description: '粒粒分明的黄金蛋炒饭，葱香扑鼻。',
    tags: ['主食', '家常', '快手'],
    ingredients: [
      { name: '隔夜米饭', amount: 1, unit: '碗' },
      { name: '鸡蛋', amount: 2, unit: '个' },
    ],
    recipe: '1. 鸡蛋炒散盛出，下隔夜饭大火炒松。\n2. 倒回鸡蛋与葱花，加少许盐和生抽翻炒至粒粒跳动。',
  },
  水煮牛肉: {
    category: '招牌硬菜',
    description: '滑嫩牛肉铺在爽脆豆芽上，热油激香蒜末干辣椒，过瘾下饭。',
    tags: ['招牌', '麻辣', '川味'],
    ingredients: [
      { name: '牛里脊', amount: 300, unit: 'g' },
      { name: '豆芽', amount: 150, unit: 'g' },
    ],
    recipe: '1. 牛肉切片上浆腌制，豆芽焯熟垫底。\n2. 豆瓣酱炒红油加水烧开，逐片滑熟牛肉。\n3. 铺蒜末、干辣椒面与花椒，泼热油激香。',
    isSignature: true,
  },
  咖喱鸡: {
    category: '家常热菜',
    description: '浓香微辣日式咖喱裹满嫩鸡腿肉与绵软土豆，拌饭绝配。',
    tags: ['下饭', '暖胃', '家常'],
    ingredients: [
      { name: '鸡腿肉', amount: 350, unit: 'g' },
      { name: '土豆', amount: 2, unit: '个' },
      { name: '咖喱块', amount: 1, unit: '盒' },
    ],
    recipe: '1. 鸡腿肉切块炒变色，下土豆、胡萝卜、洋葱翻炒。\n2. 加水炖煮 15 分钟至软糯，关火溶入咖喱块小火煮稠。',
  },
};

function inferCategoryAndTags(name: string, globalStyleTags: string[]): {
  categoryName: string;
  tags: string[];
  description: string;
  isSignature: boolean;
} {
  const tags = new Set<string>(globalStyleTags);
  let categoryName = '家常热菜';
  let isSignature = false;

  if (/(汤|羹|煲|炖)/.test(name)) {
    categoryName = '暖胃汤羹';
    tags.add('暖胃');
  } else if (/(凉拌|拍|沙拉|口水|皮蛋|蘸酱|白灼)/.test(name)) {
    categoryName = '清爽凉菜';
    tags.add('清爽');
  } else if (/(饭|面|粉|饺|馄饨|包子|饼|馒头|吐司|意面)/.test(name)) {
    categoryName = '主食面点';
    tags.add('主食');
  } else if (/(蛋糕|布丁|提拉米苏|奶茶|咖啡|果汁|柠檬茶|冰粉|糖水|甜品|银耳)/.test(name)) {
    categoryName = '甜品饮品';
    tags.add('甜品');
  } else if (/(青菜|西兰花|生菜|菠菜|油麦菜|空心菜|土豆丝|茄子|豆腐|四季豆|娃娃菜|白菜)/.test(name)) {
    categoryName = '清爽素菜';
    tags.add('素菜');
  } else if (/(红烧肉|排骨|牛排|烤鱼|酸菜鱼|清蒸|水煮|羊排|烧鸡|烤鸭|大盘鸡|佛跳墙|焖锅|寿喜烧)/.test(name)) {
    categoryName = '招牌硬菜';
    tags.add('招牌');
    isSignature = true;
  }

  if (/(辣|麻|湘|川|水煮|口水|毛血旺|尖椒)/.test(name)) tags.add('微辣');
  if (/(糖醋|番茄|西红柿|酸甜|菠萝)/.test(name)) tags.add('酸甜');
  if (/(清蒸|白灼|蒜蓉|清炒|上汤)/.test(name)) tags.add('清淡');
  if (/(鱼|虾|蟹|蛤|贝|鱿鱼|海鲜)/.test(name)) tags.add('海鲜');
  if (tags.size === 0) tags.add('家常');

  const descMap: Record<string, string> = {
    招牌硬菜: `私房拿手「${name}」，火候讲究、香气浓郁，待客聚餐必点。`,
    清爽凉菜: `现拌「${name}」，清爽开胃、解腻提鲜。`,
    暖胃汤羹: `慢火细煲「${name}」，汤鲜味醇、温暖舒心。`,
    主食面点: `现做「${name}」，烟火气满满的踏实美味。`,
    甜品饮品: `手作「${name}」，餐后恰到好处的小甜蜜。`,
    清爽素菜: `时令鲜蔬「${name}」，爽脆清口、保留本味。`,
    家常热菜: `自家小馆现炒「${name}」，热气腾腾的熟悉家常味。`,
  };

  return {
    categoryName,
    tags: Array.from(tags).slice(0, 5),
    description: descMap[categoryName] ?? `私房手作「${name}」，欢迎品尝。`,
    isSignature,
  };
}

function extractGlobalStyleTags(text: string): string[] {
  const found: string[] = [];
  if (/(微辣|偏辣|香辣|川味|湘味)/.test(text)) found.push('微辣');
  if (/(清淡|少油|少盐|养生)/.test(text)) found.push('清淡');
  if (/(快手|简单|工作日)/.test(text)) found.push('快手');
  if (/(家常|下饭)/.test(text)) found.push('家常');
  if (/(聚餐|宴客|周末|请客)/.test(text)) found.push('聚餐');
  return found.slice(0, 3);
}

function splitNaturalLanguageDishes(prompt: string): string[] {
  let cleaned = prompt
    .replace(/\r\n/g, '\n')
    // Remove leading conversational filler (supports stacked time + intent prefixes like "我周末打算做")
    .replace(
      /^(?:请)?(?:帮我)?(?:(?:我们|我)?(?:今天|今晚|明天|这周|周末|平时|家里)?(?:打算|准备|想要|想|要|会|最拿手|拿手)?(?:做|烧|炒|加|添加|创建|生成|建|来)?(?:一下|几个|几道|一份|一些)?(?:拿手菜|私房菜|菜单|菜品|菜)?(?:有|是)?\s*[:：]?\s*)+/g,
      '',
    )
    // Remove trailing style notes after punctuation
    .replace(/[，,。；;]\s*(?:偏|都是|整体|口味|风格|主打|适合)[^，,。；;\n]{0,20}$/g, '')
    .trim();

  // Replace connectors with uniform delimiter
  cleaned = cleaned
    .replace(/(?:^|\n)\s*\d+\s*[\.、)\）]\s*/g, '\n')
    .replace(/[•·●\-–—]\s*/g, '\n')
    .replace(/(?:还有|以及|另外|加上|再来(?:一道|个)?|配(?:一道|个)?|和|跟)/g, '、')
    .replace(/[，,;；。！？!?\n]+/g, '、');

  const rawParts = cleaned
    .split('、')
    .map((s) =>
      s
        .replace(/^(?:一道|一个|一份|再来|想吃|打算做|准备做|要做|做个|炒个|炖个|煮个|拌个|蒸个)/, '')
        .replace(/(?:吧|哦|呀|呢|啦|即可|就行了|就好了)$/, '')
        .trim(),
    )
    .filter((s) => s.length >= 2 && s.length <= 28);

  // Filter out pure preference phrases that aren't dish names
  const noiseRe = /^(?:微辣|偏辣|清淡|家常菜|快手菜|下饭菜|聚餐菜|周末菜单|少油少盐|不吃香菜|不要辣|都可以|随便)$/;
  const seen = new Set<string>();
  const names: string[] = [];
  for (const p of rawParts) {
    if (noiseRe.test(p)) continue;
    if (seen.has(p)) continue;
    seen.add(p);
    names.push(p);
  }
  return names;
}

function matchExistingCategory(suggested: string, existingCategories: string[]): string {
  if (existingCategories.length === 0) return suggested;
  const exact = existingCategories.find((c) => c.trim().toLowerCase() === suggested.trim().toLowerCase());
  if (exact) return exact;
  // Soft keyword matching against existing kitchen categories
  if (/汤|羹/.test(suggested)) {
    const m = existingCategories.find((c) => /汤|羹/.test(c));
    if (m) return m;
  }
  if (/凉|冷/.test(suggested)) {
    const m = existingCategories.find((c) => /凉|冷|开胃/.test(c));
    if (m) return m;
  }
  if (/主食|面|饭/.test(suggested)) {
    const m = existingCategories.find((c) => /主食|面|饭/.test(c));
    if (m) return m;
  }
  if (/甜|饮/.test(suggested)) {
    const m = existingCategories.find((c) => /甜|饮|茶/.test(c));
    if (m) return m;
  }
  if (/素|蔬/.test(suggested)) {
    const m = existingCategories.find((c) => /素|蔬|青菜/.test(c));
    if (m) return m;
  }
  if (/招牌|硬菜|主菜/.test(suggested)) {
    const m = existingCategories.find((c) => /招牌|硬菜|主菜|拿手/.test(c));
    if (m) return m;
  }
  if (/热菜|小炒/.test(suggested)) {
    const m = existingCategories.find((c) => /热菜|小炒|家常/.test(c));
    if (m) return m;
  }
  return suggested;
}

function parseRecipeTextDeterministically(
  rawText: string,
  imagePaths: string[],
  existingCategories: string[],
): AiDishDraftCandidate {
  const lines = rawText
    .replace(/\r\n/g, '\n')
    .split('\n')
    .map((l) => l.trim())
    .filter(Boolean);

  let dishName = '私房菜谱草稿';
  const ingredients: AiSuggestedIngredient[] = [];
  const stepLines: string[] = [];
  let section: 'header' | 'ingredients' | 'steps' = 'header';

  for (const line of lines) {
    if (/^(?:菜名|名称)[:：]\s*(.+)$/.test(line)) {
      dishName = line.replace(/^(?:菜名|名称)[:：]\s*/, '').trim().slice(0, 40);
      continue;
    }
    if (/^(?:食材|用料|主料|配料|材料)[:：]?/.test(line)) {
      section = 'ingredients';
      const rest = line.replace(/^(?:食材|用料|主料|配料|材料)[:：]?\s*/, '').trim();
      if (rest) {
        for (const chunk of rest.split(/[、,，;；]+/)) {
          const parsed = parseSingleIngredientLine(chunk);
          if (parsed) ingredients.push(parsed);
        }
      }
      continue;
    }
    if (/^(?:步骤|做法|制作步骤|方法)[:：]?/.test(line)) {
      section = 'steps';
      const rest = line.replace(/^(?:步骤|做法|制作步骤|方法)[:：]?\s*/, '').trim();
      if (rest) stepLines.push(rest);
      continue;
    }
    if (section === 'header' && dishName === '私房菜谱草稿' && line.length <= 28 && !/^\d+[\.、]/.test(line)) {
      dishName = line.replace(/^[#【\[]+|[】\]]+$/g, '').trim() || dishName;
      continue;
    }
    if (section === 'ingredients') {
      const parsed = parseSingleIngredientLine(line);
      if (parsed) {
        ingredients.push(parsed);
        continue;
      }
      if (/^\d+[\.、)）]/.test(line)) {
        section = 'steps';
        stepLines.push(line);
        continue;
      }
    }
    if (section === 'steps' || /^\d+[\.、)）]/.test(line)) {
      section = 'steps';
      stepLines.push(line);
    } else {
      const parsed = parseSingleIngredientLine(line);
      if (parsed) ingredients.push(parsed);
      else stepLines.push(line);
    }
  }

  const normalizedSteps = stepLines.map((s, idx) =>
    /^\d+[\.、)）]/.test(s) ? s.replace(/^(\d+)[、)）]\s*/, '$1. ') : `${idx + 1}. ${s}`,
  );
  const template = KNOWN_DISHES[dishName];
  const inferred = inferCategoryAndTags(dishName, extractGlobalStyleTags(rawText));

  return {
    name: dishName,
    categoryName: matchExistingCategory(template?.category ?? inferred.categoryName, existingCategories),
    description: template?.description ?? inferred.description,
    recipe: normalizedSteps.join('\n') || template?.recipe || rawText.slice(0, 600),
    tags: template?.tags ?? inferred.tags,
    imagePaths,
    suggestedIngredients: ingredients.length > 0 ? ingredients.slice(0, 20) : (template?.ingredients ?? []),
    isSignature: template?.isSignature ?? inferred.isSignature,
    confidence: ingredients.length > 0 || normalizedSteps.length > 0 ? 0.88 : 0.72,
  };
}

function parseSingleIngredientLine(raw: string): AiSuggestedIngredient | null {
  const s = raw.replace(/^[-•·*\s]+/, '').trim();
  if (!s || s.length > 32) return null;
  // Pattern: "五花肉 500g" or "鸡蛋 3个" or "番茄: 2个"
  const m = s.match(/^([\u4e00-\u9fa5A-Za-z0-9()（）]+?)\s*[:：]?\s*(\d+(?:\.\d+)?)\s*([a-zA-Z\u4e00-\u9fa5]{1,6})$/);
  if (m) {
    const amount = Number.parseFloat(m[2]);
    if (Number.isFinite(amount) && amount > 0) {
      return { name: m[1].trim(), amount, unit: m[3].trim() };
    }
  }
  // Pattern: "适量 / 少许"
  const m2 = s.match(/^([\u4e00-\u9fa5A-Za-z]+?)\s*(?:适量|少许|若干)$/);
  if (m2) {
    return { name: m2[1].trim(), amount: 1, unit: '适量' };
  }
  return null;
}

export class RuleBasedFallbackProvider
  implements TextParserProvider, VisionProvider, RecipeExtractionProvider, ImageGenerationProvider
{
  async parseNaturalLanguageMenu(input: {
    prompt: string;
    existingCategories: string[];
    maxDishes: number;
  }): Promise<AiGenerationResult> {
    const globalTags = extractGlobalStyleTags(input.prompt);
    const names = splitNaturalLanguageDishes(input.prompt).slice(0, input.maxDishes);
    const finalNames = names.length > 0 ? names : [stripUnsafeText(input.prompt, 24) || '今日私房菜'];

    const drafts: AiDishDraftCandidate[] = finalNames.map((name) => {
      const exact = KNOWN_DISHES[name];
      if (exact) {
        return {
          name,
          categoryName: matchExistingCategory(exact.category, input.existingCategories),
          description: exact.description,
          recipe: exact.recipe,
          tags: Array.from(new Set([...exact.tags, ...globalTags])).slice(0, 6),
          imagePaths: [],
          suggestedIngredients: exact.ingredients,
          isSignature: exact.isSignature === true,
          confidence: 0.92,
        };
      }
      const inferred = inferCategoryAndTags(name, globalTags);
      return {
        name,
        categoryName: matchExistingCategory(inferred.categoryName, input.existingCategories),
        description: inferred.description,
        recipe: `1. 准备好「${name}」所需主料与配料，清洗改刀。\n2. 热锅起油，按自家习惯火候烹调调味。\n3. 装盘出锅，趁热上桌。`,
        tags: inferred.tags,
        imagePaths: [],
        suggestedIngredients: [],
        isSignature: inferred.isSignature,
        confidence: 0.78,
      };
    });

    return {
      provider: 'fallback',
      model: 'local-culinary-parser-v1',
      degraded: false,
      warning: '当前使用本地智能菜谱解析（未配置云端大模型密钥），草稿可自由修改后确认入库。',
      drafts,
    };
  }

  async recognizeFoodPhotos(input: {
    images: AiImageInput[];
    hint: string;
    existingCategories: string[];
  }): Promise<AiGenerationResult> {
    const hintNames = input.hint.trim() ? splitNaturalLanguageDishes(input.hint) : [];
    const globalTags = extractGlobalStyleTags(input.hint);

    const drafts: AiDishDraftCandidate[] = input.images.map((img, idx) => {
      const hinted = hintNames[idx];
      const fileHint = (img.filenameHint ?? '')
        .replace(/\.[^.]+$/, '')
        .replace(/^(?:IMG|DSC|PXL|photo|image|dish|upload)[_\-\d]*/i, '')
        .trim();
      const guessedName = hinted || (fileHint.length >= 2 && fileHint.length <= 20 ? fileHint : `待命名菜品 ${idx + 1}`);
      const exact = KNOWN_DISHES[guessedName];
      if (exact) {
        return {
          name: guessedName,
          categoryName: matchExistingCategory(exact.category, input.existingCategories),
          description: exact.description,
          recipe: exact.recipe,
          tags: Array.from(new Set([...exact.tags, ...globalTags])).slice(0, 6),
          imagePaths: [img.path],
          suggestedIngredients: exact.ingredients,
          isSignature: exact.isSignature === true,
          confidence: 0.82,
        };
      }
      const inferred = inferCategoryAndTags(guessedName, globalTags);
      return {
        name: guessedName,
        categoryName: matchExistingCategory(inferred.categoryName, input.existingCategories),
        description: hinted ? inferred.description : '已关联原图，请核对并补充菜名与简短介绍。',
        recipe: '',
        tags: inferred.tags,
        imagePaths: [img.path],
        suggestedIngredients: [],
        isSignature: false,
        confidence: hinted ? 0.74 : 0.45,
      };
    });

    return {
      provider: 'fallback',
      model: 'local-vision-fallback-v1',
      degraded: true,
      warning: '服务端尚未配置云端视觉大模型密钥，已为你保留照片并生成待核对草稿，可直接编辑菜名后确认加入菜单。',
      drafts,
    };
  }

  async extractRecipe(input: {
    recipeText: string;
    images: AiImageInput[];
    existingCategories: string[];
  }): Promise<AiGenerationResult> {
    const imagePaths = input.images.map((i) => i.path);
    if (input.recipeText.trim().length > 0) {
      const draft = parseRecipeTextDeterministically(input.recipeText, imagePaths, input.existingCategories);
      return {
        provider: 'fallback',
        model: 'local-recipe-extractor-v1',
        degraded: false,
        warning:
          imagePaths.length > 0
            ? '已根据粘贴的菜谱文本提取结构化草稿并保留附带截图（未配置云端视觉模型 OCR）。'
            : '当前使用本地结构化菜谱提取，请在确认前检查食材用量与步骤。',
        drafts: [draft],
      };
    }
    return {
      provider: 'fallback',
      model: 'local-recipe-extractor-v1',
      degraded: true,
      warning: '服务端尚未配置云端视觉大模型密钥，暂无法直接识别菜谱截图文字；已为你创建附带原图的草稿，可粘贴菜谱文本或手动编辑。',
      drafts: [
        {
          name: '待整理菜谱',
          categoryName: matchExistingCategory('家常热菜', input.existingCategories),
          description: '由菜谱截图生成的草稿，请补充菜名与步骤。',
          recipe: '',
          tags: ['家常'],
          imagePaths,
          suggestedIngredients: [],
          isSignature: false,
          confidence: 0.4,
        },
      ],
    };
  }

  async generateDishIllustration(): Promise<{ supported: false; reason: string }> {
    return { supported: false, reason: 'ai_image_generation_not_configured' };
  }
}

// ---------------------------------------------------------------------------
// OpenAI-Compatible Cloud Provider (works with OpenAI / Qwen / DeepSeek / OpenRouter)
// ---------------------------------------------------------------------------

export class OpenAiCompatibleAiProvider
  implements TextParserProvider, VisionProvider, RecipeExtractionProvider, ImageGenerationProvider
{
  private readonly fallback = new RuleBasedFallbackProvider();

  constructor(private readonly config: AiRuntimeConfig) {}

  private async callChatCompletion(
    model: string,
    messages: unknown[],
  ): Promise<string> {
    const res = await fetch(`${this.config.apiBaseUrl}/chat/completions`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${this.config.apiKey}`,
      },
      body: JSON.stringify({
        model,
        temperature: 0.3,
        response_format: { type: 'json_object' },
        messages,
      }),
      signal: AbortSignal.timeout(25_000),
    });

    if (!res.ok) {
      throw new Error(`ai_upstream_status_${res.status}`);
    }
    const payload = (await res.json()) as {
      choices?: Array<{ message?: { content?: string } }>;
    };
    const content = payload.choices?.[0]?.message?.content;
    if (!content || typeof content !== 'string') {
      throw new Error('ai_empty_response');
    }
    return content;
  }

  async parseNaturalLanguageMenu(input: {
    prompt: string;
    existingCategories: string[];
    maxDishes: number;
  }): Promise<AiGenerationResult> {
    const systemPrompt = [
      '你是「一桌人 Tablekin」私房家庭菜馆的菜单整理助手。',
      '将用户输入的自然语言菜名/想法整理为结构化 JSON，不要包含 Markdown 解释。',
      '严格返回 JSON 对象格式：{"dishes":[{"name":"菜名","categoryName":"分类名","description":"温暖简短的菜品介绍(15-45字)","recipe":"简明分步做法(1. ...\\n2. ...)","tags":["标签1","标签2"],"suggestedIngredients":[{"name":"食材","amount":200,"unit":"g"}],"isSignature":false,"confidence":0.92}]}',
      `最多返回 ${input.maxDishes} 道菜。优先复用已有分类：${input.existingCategories.join('、') || '招牌硬菜、家常热菜、清爽凉菜、清爽素菜、暖胃汤羹、主食面点、甜品饮品'}。`,
    ].join('\n');

    try {
      const raw = await this.callChatCompletion(this.config.textModel, [
        { role: 'system', content: systemPrompt },
        { role: 'user', content: input.prompt },
      ]);
      const parsed = extractJsonObject(raw) as { dishes?: unknown } | unknown[];
      const list = Array.isArray(parsed) ? parsed : parsed?.dishes;
      const drafts = validateAiDishDraftList(list, { maxDishes: input.maxDishes });
      if (drafts.length === 0) throw new Error('ai_schema_empty');
      return {
        provider: 'openai_compatible',
        model: this.config.textModel,
        degraded: false,
        warning: '',
        drafts,
      };
    } catch (err) {
      console.warn(
        JSON.stringify({
          message: 'ai_text_provider_degraded',
          error: err instanceof Error ? err.message : String(err),
        }),
      );
      const fb = await this.fallback.parseNaturalLanguageMenu(input);
      return {
        ...fb,
        degraded: true,
        warning: '云端 AI 暂时不可用，已自动切换为本地智能解析生成草稿，你可以核对后确认。',
      };
    }
  }

  async recognizeFoodPhotos(input: {
    images: AiImageInput[];
    hint: string;
    existingCategories: string[];
  }): Promise<AiGenerationResult> {
    const allowedPaths = new Set(input.images.map((i) => i.path));
    const systemPrompt = [
      '你是「一桌人 Tablekin」私房家庭菜馆的视觉识菜助手。',
      `共收到 ${input.images.length} 张菜品图片，按顺序索引为 0 到 ${input.images.length - 1}。`,
      '请为每张图识别对应菜品，严格输出 JSON 对象：{"dishes":[{"imageIndex":0,"name":"菜名","categoryName":"分类","description":"温暖诱人的菜品描述","recipe":"简明家庭做法","tags":["家常"],"suggestedIngredients":[{"name":"主料","amount":200,"unit":"g"}],"isSignature":false,"confidence":0.88}]}',
      `优先复用已有分类：${input.existingCategories.join('、') || '招牌硬菜、家常热菜、清爽凉菜、暖胃汤羹、主食面点、甜品饮品'}。`,
    ].join('\n');

    const userContent: unknown[] = [
      {
        type: 'text',
        text: input.hint.trim()
          ? `用户补充说明：${input.hint.trim()}\n请识别以下 ${input.images.length} 张美食照片。`
          : `请识别以下 ${input.images.length} 张美食照片。`,
      },
      ...input.images.map((img) => ({
        type: 'image_url',
        image_url: {
          url: `data:${img.mimeType};base64,${img.base64}`,
          detail: 'low',
        },
      })),
    ];

    try {
      const raw = await this.callChatCompletion(this.config.visionModel, [
        { role: 'system', content: systemPrompt },
        { role: 'user', content: userContent },
      ]);
      const parsed = extractJsonObject(raw) as { dishes?: Array<Record<string, unknown>> } | Array<Record<string, unknown>>;
      const rawItems = Array.isArray(parsed) ? parsed : (parsed?.dishes ?? []);
      const hydrated = rawItems.map((item, idx) => {
        const imgIdx =
          typeof item.imageIndex === 'number' && item.imageIndex >= 0 && item.imageIndex < input.images.length
            ? item.imageIndex
            : Math.min(idx, input.images.length - 1);
        return {
          ...item,
          imagePaths: [input.images[imgIdx].path],
        };
      });
      const drafts = validateAiDishDraftList(hydrated, {
        maxDishes: Math.max(input.images.length, 9),
        allowedImagePaths: allowedPaths,
      });
      if (drafts.length === 0) throw new Error('ai_vision_schema_empty');
      return {
        provider: 'openai_compatible',
        model: this.config.visionModel,
        degraded: false,
        warning: '',
        drafts,
      };
    } catch (err) {
      console.warn(
        JSON.stringify({
          message: 'ai_vision_provider_degraded',
          error: err instanceof Error ? err.message : String(err),
        }),
      );
      const fb = await this.fallback.recognizeFoodPhotos(input);
      return {
        ...fb,
        degraded: true,
        warning: '云端视觉识菜暂时不可用，已为你保留上传的原图草稿，请核对补充菜名后确认。',
      };
    }
  }

  async extractRecipe(input: {
    recipeText: string;
    images: AiImageInput[];
    existingCategories: string[];
  }): Promise<AiGenerationResult> {
    const allowedPaths = new Set(input.images.map((i) => i.path));
    const systemPrompt = [
      '你是「一桌人 Tablekin」的菜谱结构化提取助手。',
      '从用户提供的菜谱文字或菜谱截图中提取一道或多道菜品，严格输出 JSON 对象：',
      '{"dishes":[{"name":"菜名","categoryName":"分类","description":"简短介绍","recipe":"1. ...\\n2. ...","tags":["标签"],"suggestedIngredients":[{"name":"食材","amount":100,"unit":"g"}],"isSignature":false,"confidence":0.9}]}',
      `优先复用已有分类：${input.existingCategories.join('、') || '招牌硬菜、家常热菜、清爽凉菜、暖胃汤羹、主食面点'}。`,
    ].join('\n');

    const userContent: unknown[] = [];
    if (input.recipeText.trim()) {
      userContent.push({ type: 'text', text: `菜谱文本如下：\n${input.recipeText.trim()}` });
    } else {
      userContent.push({ type: 'text', text: '请从以下菜谱截图中提取菜名、食材清单和步骤。' });
    }
    for (const img of input.images.slice(0, 3)) {
      userContent.push({
        type: 'image_url',
        image_url: {
          url: `data:${img.mimeType};base64,${img.base64}`,
          detail: 'high',
        },
      });
    }

    try {
      const model = input.images.length > 0 ? this.config.visionModel : this.config.textModel;
      const raw = await this.callChatCompletion(model, [
        { role: 'system', content: systemPrompt },
        { role: 'user', content: input.images.length > 0 ? userContent : input.recipeText.trim() },
      ]);
      const parsed = extractJsonObject(raw) as { dishes?: Array<Record<string, unknown>> } | Array<Record<string, unknown>>;
      const rawItems = Array.isArray(parsed) ? parsed : (parsed?.dishes ?? []);
      const hydrated = rawItems.map((item) => ({
        ...item,
        imagePaths: input.images.slice(0, 3).map((i) => i.path),
      }));
      const drafts = validateAiDishDraftList(hydrated, {
        maxDishes: 5,
        allowedImagePaths: allowedPaths,
      });
      if (drafts.length === 0) throw new Error('ai_recipe_schema_empty');
      return {
        provider: 'openai_compatible',
        model,
        degraded: false,
        warning: '',
        drafts,
      };
    } catch (err) {
      console.warn(
        JSON.stringify({
          message: 'ai_recipe_provider_degraded',
          error: err instanceof Error ? err.message : String(err),
        }),
      );
      const fb = await this.fallback.extractRecipe(input);
      return {
        ...fb,
        degraded: true,
        warning: '云端菜谱解析暂时不可用，已自动切换为本地结构化提取，请在确认前检查草稿。',
      };
    }
  }

  async generateDishIllustration(): Promise<{ supported: false; reason: string }> {
    return { supported: false, reason: 'ai_image_generation_not_configured' };
  }
}

export function createAiService(config: AiRuntimeConfig): TextParserProvider &
  VisionProvider &
  RecipeExtractionProvider &
  ImageGenerationProvider {
  if (config.provider === 'openai_compatible' && config.apiKey) {
    return new OpenAiCompatibleAiProvider(config);
  }
  return new RuleBasedFallbackProvider();
}
