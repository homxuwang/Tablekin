import '../models/models.dart';

/// Parsed result of a single-line shopping quick-add entry such as
/// "小葱 2把", "五花肉 500g", "牛奶 1.5L", or "香菜".
class ParsedQuickShoppingInput {
  final String name;
  final double? amount;
  final String unit;

  const ParsedQuickShoppingInput({
    required this.name,
    this.amount,
    this.unit = '',
  });
}

/// Parses a single-line grocery string into `(name, amount, unit)` so cooks can
/// type naturally and press Enter with zero modal forms.
ParsedQuickShoppingInput parseQuickShoppingInput(String raw) {
  final clean = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (clean.isEmpty) {
    return const ParsedQuickShoppingInput(name: '');
  }

  // Pattern 1: trailing number + optional unit, e.g. "五花肉 500g", "小葱 2 把", "鸡蛋 6个"
  final trailing = RegExp(
    r'^(.+?)\s+(\d+(?:\.\d+)?)\s*([^\d\s]{0,8})$',
  ).firstMatch(clean);
  if (trailing != null) {
    final name = trailing.group(1)!.trim();
    final amount = double.tryParse(trailing.group(2)!);
    final unit = (trailing.group(3) ?? '').trim();
    if (name.isNotEmpty && amount != null && amount > 0) {
      return ParsedQuickShoppingInput(name: name, amount: amount, unit: unit);
    }
  }

  // Pattern 2: compact trailing number+unit without space for Chinese/Latin mix, e.g. "五花肉500g" or "小葱2把"
  final compact = RegExp(
    r'^([\u4e00-\u9fa5A-Za-z·]+?)(\d+(?:\.\d+)?)([\u4e00-\u9fa5A-Za-z]{1,6})$',
  ).firstMatch(clean);
  if (compact != null) {
    final name = compact.group(1)!.trim();
    final amount = double.tryParse(compact.group(2)!);
    final unit = compact.group(3)!.trim();
    if (name.isNotEmpty && amount != null && amount > 0) {
      return ParsedQuickShoppingInput(name: name, amount: amount, unit: unit);
    }
  }

  return ParsedQuickShoppingInput(name: clean);
}

/// Common household dietary restrictions & allergen presets for 1-tap selection.
const List<String> kPresetFoodRulesZh = [
  '不吃辣',
  '不吃香菜',
  '不吃葱姜蒜',
  '海鲜过敏',
  '花生/坚果过敏',
  '牛奶/乳制品',
  '小麦/麸质',
  '素食',
  '少盐少油',
  '不吃内脏',
];

const List<String> kPresetFoodRulesEn = [
  'No spicy',
  'No cilantro',
  'Seafood allergy',
  'Peanut / nut allergy',
  'Dairy-free',
  'Gluten-free',
  'Vegetarian',
  'Low sodium',
];

class DietaryConflict {
  final String personName;
  final String rule;
  final bool isNonApp;

  const DietaryConflict({
    required this.personName,
    required this.rule,
    required this.isNonApp,
  });

  String get shortLabel => '$personName · $rule';
}

const Map<String, List<String>> _kRuleKeywordGroups = {
  'spicy': [
    '辣',
    '麻辣',
    '水煮',
    '剁椒',
    '泡椒',
    '藤椒',
    '花椒',
    '干锅',
    '川',
    '湘',
    'spicy',
    'chili',
    'chilli',
    'mala',
    'sichuan',
    'peppercorn',
    'jalapeno',
  ],
  'cilantro': ['香菜', '芫荽', 'cilantro', 'coriander'],
  'allium': ['葱', '姜', '蒜', '洋葱', '韭菜', 'garlic', 'onion', 'scallion', 'chive'],
  'seafood': [
    '鱼',
    '虾',
    '蟹',
    '贝',
    '蛤',
    '蚝',
    '鱿',
    '鲍',
    '海鲜',
    '海参',
    '三文鱼',
    '金枪鱼',
    'fish',
    'shrimp',
    'prawn',
    'crab',
    'shellfish',
    'seafood',
    'tuna',
    'salmon',
    'oyster',
  ],
  'nut': [
    '花生',
    '核桃',
    '腰果',
    '杏仁',
    '榛子',
    '开心果',
    '坚果',
    '芝麻酱',
    'peanut',
    'nut',
    'almond',
    'walnut',
    'cashew',
  ],
  'dairy': ['奶', '芝士', '奶酪', '黄油', '奶油', '酸奶', 'dairy', 'milk', 'cheese', 'butter', 'cream'],
  'gluten': ['面', '面条', '拉面', '拌面', '馒头', '包子', '饺子', '馄饨', '面包', '意面', 'wheat', 'gluten', 'pasta', 'noodle', 'bread'],
  'meat': [
    '牛',
    '猪',
    '五花肉',
    '排骨',
    '肉',
    '鸡',
    '鸭',
    '鹅',
    '羊',
    '鱼',
    '虾',
    '蟹',
    '培根',
    '火腿',
    'beef',
    'pork',
    'chicken',
    'lamb',
    'duck',
    'meat',
    'bacon',
    'turkey',
  ],
  'offal': ['肝', '肚', '肠', '腰', '心', '脑花', '毛肚', '黄喉', '鸭血', '内脏', 'offal', 'tripe', 'liver'],
};

List<String> _expandRuleKeywords(String rule) {
  final lower = rule.trim().toLowerCase();
  if (lower.isEmpty) return const [];

  if (lower.contains('辣') || lower.contains('spicy') || lower.contains('chili')) {
    return _kRuleKeywordGroups['spicy']!;
  }
  if (lower.contains('香菜') || lower.contains('cilantro') || lower.contains('coriander')) {
    return _kRuleKeywordGroups['cilantro']!;
  }
  if (lower.contains('葱姜蒜') || lower.contains('五辛')) {
    return _kRuleKeywordGroups['allium']!;
  }
  if (lower.contains('海鲜') || lower.contains('鱼') || lower.contains('虾') || lower.contains('seafood') || lower.contains('fish') || lower.contains('shellfish')) {
    return _kRuleKeywordGroups['seafood']!;
  }
  if (lower.contains('花生') || lower.contains('坚果') || lower.contains('peanut') || lower.contains('nut')) {
    return _kRuleKeywordGroups['nut']!;
  }
  if (lower.contains('奶') || lower.contains('乳') || lower.contains('dairy') || lower.contains('milk') || lower.contains('lactose')) {
    return _kRuleKeywordGroups['dairy']!;
  }
  if (lower.contains('小麦') || lower.contains('麸质') || lower.contains('wheat') || lower.contains('gluten')) {
    return _kRuleKeywordGroups['gluten']!;
  }
  if (lower.contains('素食') || lower.contains('吃素') || lower.contains('vegetarian') || lower.contains('vegan')) {
    return _kRuleKeywordGroups['meat']!;
  }
  if (lower.contains('内脏') || lower.contains('offal')) {
    return _kRuleKeywordGroups['offal']!;
  }

  // Generic rule extraction: strip leading/trailing Chinese or English negations
  var stem = lower
      .replaceFirst(RegExp(r'^(不吃|忌吃|忌口|忌|不能吃|少吃|no\s+|avoid\s+|without\s+)'), '')
      .replaceFirst(RegExp(r'(过敏|allergy|-free|\s+free)$'), '')
      .trim();
  if (stem.isEmpty) return const [];
  return stem
      .split(RegExp(r'[/、,，\s]+'))
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();
}

/// Matches a dish (and optional recipe ingredient names) against kitchen household
/// dietary profiles and returns deduplicated per-person reminders.
List<DietaryConflict> matchDishDietaryConflicts(
  Dish dish,
  List<KitchenHouseholdProfile> profiles, {
  Iterable<String> ingredientNames = const [],
}) {
  if (profiles.isEmpty) return const [];
  final haystack = [
    dish.name,
    dish.description,
    ...dish.tags,
    ...ingredientNames,
  ].join(' ').toLowerCase();
  if (haystack.trim().isEmpty) return const [];

  final conflicts = <DietaryConflict>[];
  final seenKeys = <String>{};

  for (final profile in profiles) {
    for (final rule in profile.foodRules) {
      // Soft lifestyle preferences like "少盐少油" / "low sodium" are reminders for cooking,
      // not dish-ingredient exclusions unless explicitly matched.
      if (rule.contains('少盐') || rule.contains('少油') || rule.toLowerCase().contains('low sodium')) {
        continue;
      }
      final keywords = _expandRuleKeywords(rule);
      final matched = keywords.any((kw) => kw.isNotEmpty && haystack.contains(kw));
      if (matched) {
        final key = '${profile.id}:$rule';
        if (seenKeys.add(key)) {
          conflicts.add(
            DietaryConflict(
              personName: profile.name,
              rule: rule,
              isNonApp: profile.isNonApp,
            ),
          );
        }
      }
    }
  }
  return conflicts;
}
