import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/common_dishes_catalog.dart';
import '../models/models.dart';
import '../services/dish_catalog_service.dart';
import '../services/kitchen_backend.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/language.dart';
import '../widgets/common_widgets.dart';
import '../widgets/sticker_art.dart';
import 'dish_form_screen.dart';
import 'guest_preview_screen.dart';

const int _maxBatchLimit = 50;
const int _pageSize = 30;

List<String> newDishNames(Iterable<String> names, Iterable<String> existing) {
  final used = existing.map((name) => name.trim().toLowerCase()).toSet();
  return names
      .map((name) => name.trim())
      .where((name) => name.isNotEmpty && used.add(name.toLowerCase()))
      .toList();
}

/// Re-read before each attempt so a partial save or lost reply can be retried.
Future<int> addMenuItems(
  KitchenBackend backend,
  int kitchenId,
  List<String> names,
  ValueChanged<int> onSaved,
) async {
  final existing = await backend.fetchDishes(kitchenId);
  final pending = newDishNames(names, existing.map((dish) => dish.name));
  var count = 0;
  for (final name in pending) {
    await backend.createDish(kitchenId: kitchenId, name: name);
    onSaved(++count);
  }
  return count;
}

/// Imports curated catalog dishes (plus optional custom dish names),
/// skipping any dish names already present in the kitchen and auto-creating
/// clean cuisine categories when requested.
Future<int> addCatalogDishes(
  KitchenBackend backend,
  int kitchenId, {
  required List<CommonDishTemplate> templates,
  List<String> customNames = const [],
  required bool isEnglish,
  bool autoCreateCategories = true,
  bool autoLinkIngredients = true,
  ValueChanged<int>? onSaved,
  ValueChanged<Dish>? onDishCreated,
}) async {
  final existingDishes = await backend.fetchDishes(kitchenId);
  final usedNames = existingDishes.map((d) => d.name.trim().toLowerCase()).toSet();

  final categoryIdsByName = <String, int>{};
  if (autoCreateCategories && templates.isNotEmpty) {
    final existingCats = await backend.fetchCategories(kitchenId);
    for (final cat in existingCats) {
      categoryIdsByName[cat.name.trim().toLowerCase()] = cat.id;
    }
  }

  final ingredientByName = <String, Ingredient>{};
  final shouldLinkIngredients =
      autoLinkIngredients && templates.any((t) => t.ingredientsZh.isNotEmpty);
  if (shouldLinkIngredients) {
    try {
      final existingIngs = await backend.fetchIngredients(kitchenId);
      for (final ing in existingIngs) {
        ingredientByName[ing.name.trim().toLowerCase()] = ing;
      }
    } catch (_) {}
  }

  var savedCount = 0;

  for (final tpl in templates) {
    final name = tpl.localizedName(isEnglish).trim();
    if (name.isEmpty || !usedNames.add(name.toLowerCase())) continue;

    int? categoryId;
    if (autoCreateCategories) {
      final catName = tpl.localizedMenuCategory(isEnglish).trim();
      if (catName.isNotEmpty) {
        final catKey = catName.toLowerCase();
        categoryId = categoryIdsByName[catKey];
        if (categoryId == null) {
          final created = await backend.createCategory(kitchenId, catName);
          categoryId = created.id;
          categoryIdsByName[catKey] = created.id;
        }
      }
    }

    final createdDish = await backend.createDish(
      kitchenId: kitchenId,
      categoryId: categoryId,
      name: name,
      description: tpl.localizedDescription(isEnglish),
      tags: tpl.localizedTags(isEnglish),
      isSignature: tpl.isSignature,
    );

    if (shouldLinkIngredients && tpl.ingredientsZh.isNotEmpty) {
      try {
        final recipeRows = <DishIngredient>[];
        for (final rawIng in tpl.ingredientsZh) {
          final ingName = rawIng.trim();
          if (ingName.isEmpty) continue;
          final key = ingName.toLowerCase();
          var ing = ingredientByName[key];
          if (ing == null) {
            ing = await backend.createIngredient(
              kitchenId: kitchenId,
              name: ingName,
              unit: '份',
              initialStock: 10,
              alertThreshold: 1,
            );
            ingredientByName[key] = ing;
          }
          recipeRows.add(
            DishIngredient(
              kitchenId: kitchenId,
              dishId: createdDish.id,
              ingredientId: ing.id,
              amount: 1,
            ),
          );
        }
        if (recipeRows.isNotEmpty) {
          await backend.replaceDishIngredients(createdDish.id, kitchenId, recipeRows);
        }
      } catch (_) {
        // Best-effort ingredient linking; dish itself is already saved.
      }
    }

    savedCount++;
    onDishCreated?.call(createdDish);
    onSaved?.call(savedCount);
  }

  final pendingCustom = newDishNames(customNames, usedNames);
  for (final name in pendingCustom) {
    final createdDish = await backend.createDish(kitchenId: kitchenId, name: name);
    savedCount++;
    onDishCreated?.call(createdDish);
    onSaved?.call(savedCount);
  }

  return savedCount;
}

class QuickMenuScreen extends StatefulWidget {
  const QuickMenuScreen({super.key, required this.kitchenId});
  final int kitchenId;

  @override
  State<QuickMenuScreen> createState() => _QuickMenuScreenState();
}

class _QuickMenuScreenState extends State<QuickMenuScreen> {
  final _searchCtrl = TextEditingController();
  final _customCtrl = TextEditingController();

  final Map<String, CommonDishTemplate> _selectedMap = {};
  final List<String> _customAddedNames = [];
  final List<Dish> _importedDishes = [];
  final Map<String, String> _signedImageUrls = {};

  Set<String> _existingDishNamesLower = {};
  List<CommonDishCategory> _categories = List<CommonDishCategory>.from(commonDishCategories);
  List<CommonDishTemplate> _visibleDishes = const [];
  int _totalAvailable = 0;
  bool _hasMore = false;
  bool _fromCloud = false;

  String _activeCategoryId = commonDishCategories.first.id;
  String _query = '';
  bool _autoCategorize = true;
  bool _showCustomInput = false;
  bool _loadingList = true;
  bool _loadingMore = false;
  int _saved = 0;
  int _totalToSave = 0;
  bool _busy = false;
  bool _failed = false;
  bool _done = false;

  Timer? _searchDebounce;
  int _requestSeq = 0;

  @override
  void initState() {
    super.initState();
    // Instant local starter paint before async D1 query finishes
    _visibleDishes = commonDishCategories.first.dishes;
    _totalAvailable = _visibleDishes.length;
    WidgetsBinding.instance.addPostFrameCallback((_) => _initLoad());
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    _customCtrl.dispose();
    super.dispose();
  }

  Future<void> _initLoad() async {
    final state = AppStateScope.read(context);
    await Future.wait([
      _loadExistingDishes(state),
      _fetchCatalog(reset: true, includeCategories: true),
    ]);
  }

  Future<void> _loadExistingDishes(AppState state) async {
    try {
      final dishes = await state.backend.fetchDishes(widget.kitchenId);
      if (!mounted) return;
      setState(() {
        _existingDishNamesLower = dishes.map((d) => d.name.trim().toLowerCase()).toSet();
      });
    } catch (_) {}
  }

  Future<void> _fetchCatalog({
    required bool reset,
    bool includeCategories = false,
  }) async {
    final reqId = ++_requestSeq;
    final state = AppStateScope.read(context);
    final nextOffset = reset ? 0 : _visibleDishes.length;

    if (reset) {
      setState(() => _loadingList = true);
    } else {
      setState(() => _loadingMore = true);
    }

    final page = await DishCatalogService.instance.query(
      apiBaseUrl: state.apiBaseUrl,
      categoryId: _query.trim().isNotEmpty ? 'all' : _activeCategoryId,
      query: _query,
      limit: _pageSize,
      offset: nextOffset,
      includeCategories: includeCategories,
    );

    if (!mounted || reqId != _requestSeq) return;
    setState(() {
      if (page.categories != null && page.categories!.isNotEmpty) {
        _categories = page.categories!;
      }
      if (reset) {
        _visibleDishes = page.dishes;
      } else {
        final seenIds = _visibleDishes.map((d) => d.id).toSet();
        _visibleDishes = [
          ..._visibleDishes,
          ...page.dishes.where((d) => seenIds.add(d.id)),
        ];
      }
      _totalAvailable = page.total;
      _hasMore = page.hasMore;
      _fromCloud = page.fromCloud;
      _loadingList = false;
      _loadingMore = false;
    });
  }

  void _onSearchChanged(String val) {
    setState(() => _query = val);
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 220), () {
      if (mounted) _fetchCatalog(reset: true);
    });
  }

  bool _isAlreadyInKitchen(CommonDishTemplate dish, bool isEn) {
    return _existingDishNamesLower.contains(dish.localizedName(isEn).trim().toLowerCase()) ||
        _existingDishNamesLower.contains(dish.nameZh.trim().toLowerCase()) ||
        _existingDishNamesLower.contains(dish.nameEn.trim().toLowerCase());
  }

  List<CommonDishTemplate> _selectedTemplates(bool isEn) {
    return _selectedMap.values.where((d) => !_isAlreadyInKitchen(d, isEn)).toList();
  }

  List<String> _customPendingNames(bool isEn) {
    final used = <String>{
      ..._existingDishNamesLower,
      ..._selectedTemplates(isEn).map((d) => d.localizedName(isEn).trim().toLowerCase()),
    };
    return newDishNames([..._customAddedNames, ..._customCtrl.text.split('\n')], used);
  }

  void _toggleDish(CommonDishTemplate dish, bool isEn) {
    if (_busy || _isAlreadyInKitchen(dish, isEn)) return;
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedMap.containsKey(dish.id)) {
        _selectedMap.remove(dish.id);
      } else {
        _selectedMap[dish.id] = dish;
      }
    });
  }

  void _toggleSelectAllVisible(bool isEn) {
    if (_busy) return;
    HapticFeedback.selectionClick();
    final selectable = _visibleDishes.where((d) => !_isAlreadyInKitchen(d, isEn)).toList();
    if (selectable.isEmpty) return;
    final allSelected = selectable.every((d) => _selectedMap.containsKey(d.id));
    setState(() {
      if (allSelected) {
        for (final d in selectable) {
          _selectedMap.remove(d.id);
        }
      } else {
        for (final d in selectable) {
          _selectedMap[d.id] = d;
        }
      }
    });
  }

  void _quickAddCustomFromQuery(String name, bool isEn) {
    final clean = name.trim();
    if (clean.isEmpty) return;
    final lower = clean.toLowerCase();
    if (_existingDishNamesLower.contains(lower)) {
      showAppToast(context, copyFor(context, 'Already in your menu', '「$clean」已在你的菜单中'));
      return;
    }
    if (_customAddedNames.any((n) => n.trim().toLowerCase() == lower)) {
      return;
    }
    HapticFeedback.selectionClick();
    setState(() {
      _customAddedNames.add(clean);
      _searchCtrl.clear();
      _query = '';
    });
    _fetchCatalog(reset: true);
  }

  Future<void> _openManualCreate({String? initialName}) async {
    final state = AppStateScope.read(context);
    final created = await pushCupertino(
      context,
      DishFormScreen(kitchenId: widget.kitchenId, initialName: initialName),
    );
    if (!mounted || created == null) return;
    await _loadExistingDishes(state);
    state.bumpDataVersion();
    if (mounted) {
      showAppToast(
        context,
        copyFor(context, 'Dish added to your menu', '已自主添加菜品到菜单'),
      );
    }
  }

  Future<void> _save(bool isEn) async {
    final templates = _selectedTemplates(isEn);
    final customNames = _customPendingNames(isEn);
    final total = templates.length + customNames.length;
    if (_busy || total == 0 || total > _maxBatchLimit) return;

    setState(() {
      _busy = true;
      _failed = false;
      _totalToSave = _saved + total;
    });

    final state = AppStateScope.read(context);
    try {
      final prior = _saved;
      await addCatalogDishes(
        state.backend,
        widget.kitchenId,
        templates: templates,
        customNames: customNames,
        isEnglish: isEn,
        autoCreateCategories: _autoCategorize,
        onDishCreated: (dish) {
          _importedDishes.add(dish);
        },
        onSaved: (count) {
          if (mounted) setState(() => _saved = prior + count);
        },
      );
      _done = true;
      state.trackFunnelEvent(
        'catalog_imported',
        properties: {
          'dish_count': _importedDishes.length,
          'source': customNames.isNotEmpty && templates.isEmpty ? 'custom' : 'catalog',
        },
      );
    } catch (_) {
      _failed = true;
    } finally {
      if (mounted) {
        state.bumpDataVersion();
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEn = !useChinese(context);
    String t(String en, String zh) => copyFor(context, en, zh);
    final skin = context.skin;

    final selectedTemplates = _selectedTemplates(isEn);
    final customNames = _customPendingNames(isEn);
    final totalSelected = selectedTemplates.length + customNames.length;
    final overLimit = totalSelected > _maxBatchLimit;
    final trimmedQuery = _query.trim();
    final hasExactMatch = trimmedQuery.isNotEmpty &&
        _visibleDishes.any(
          (d) =>
              d.nameZh.trim().toLowerCase() == trimmedQuery.toLowerCase() ||
              d.nameEn.trim().toLowerCase() == trimmedQuery.toLowerCase(),
        );
    final queryAlreadyQueued = trimmedQuery.isNotEmpty &&
        (_existingDishNamesLower.contains(trimmedQuery.toLowerCase()) ||
            _customAddedNames.any((n) => n.trim().toLowerCase() == trimmedQuery.toLowerCase()));

    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(
          title: Text(t('Common Dishes', '从常见菜库加菜')),
          actions: [
            if (!_done && !_busy)
              CupertinoButton(
                key: const ValueKey('quick_menu.manual_add'),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                onPressed: () => _openManualCreate(
                  initialName: trimmedQuery.isNotEmpty ? trimmedQuery : null,
                ),
                child: Text(
                  t('Custom', '自主添加'),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: skin.accentColor,
                  ),
                ),
              ),
          ],
        ),
        body: SkinPaperBackground(
          child: SafeArea(
            child: _done
                ? _buildSuccessView(context, t, skin)
                : Column(
                    children: [
                      // Top search & category filters
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Search bar
                            Container(
                              height: 42,
                              padding: const EdgeInsets.symmetric(horizontal: 12),
                              decoration: BoxDecoration(
                                color: skin.surfaceColor,
                                borderRadius: BorderRadius.circular(13),
                                border: Border.all(
                                  color: skin.pillBorderColor,
                                  width: skin.pillBorderWidth,
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(CupertinoIcons.search, size: 16, color: skin.mutedInkColor),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: TextField(
                                      key: const ValueKey('quick_menu.search'),
                                      controller: _searchCtrl,
                                      enabled: !_busy,
                                      style: TextStyle(fontSize: 14, color: skin.inkColor),
                                      decoration: InputDecoration(
                                        isDense: true,
                                        border: InputBorder.none,
                                        enabledBorder: InputBorder.none,
                                        focusedBorder: InputBorder.none,
                                        filled: false,
                                        contentPadding: EdgeInsets.zero,
                                        hintText: t(
                                          'Search dishes or type your own...',
                                          '搜索菜名/口味，搜不到可直接自主添加',
                                        ),
                                        hintStyle: TextStyle(
                                          fontSize: 13.5,
                                          color: skin.mutedInkColor,
                                        ),
                                      ),
                                      onChanged: _onSearchChanged,
                                    ),
                                  ),
                                  if (_query.isNotEmpty)
                                    GestureDetector(
                                      onTap: () {
                                        _searchCtrl.clear();
                                        _onSearchChanged('');
                                      },
                                      child: Icon(
                                        CupertinoIcons.xmark_circle_fill,
                                        size: 16,
                                        color: skin.mutedInkColor,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            // Category filter chips
                            SizedBox(
                              height: 36,
                              child: ListView(
                                scrollDirection: Axis.horizontal,
                                clipBehavior: Clip.none,
                                children: [
                                  _categoryPill(
                                    id: 'all',
                                    label: t('Popular', '热门全部'),
                                    selectedCount: selectedTemplates.length,
                                    active: trimmedQuery.isEmpty && _activeCategoryId == 'all',
                                    skin: skin,
                                  ),
                                  const SizedBox(width: 7),
                                  for (final cat in _categories) ...[
                                    _categoryPill(
                                      id: cat.id,
                                      label: cat.localizedTitle(isEn),
                                      selectedCount: selectedTemplates
                                          .where((d) => d.categoryId == cat.id)
                                          .length,
                                      active: trimmedQuery.isEmpty && _activeCategoryId == cat.id,
                                      skin: skin,
                                    ),
                                    const SizedBox(width: 7),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      // Custom quick-added chips bar
                      if (_customAddedNames.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                          child: SizedBox(
                            width: double.infinity,
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final customName in _customAddedNames)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: skin.accentSoftColor,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: skin.accentColor.withValues(alpha: 0.4),
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          customName,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color: skin.accentColor,
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        GestureDetector(
                                          onTap: () => setState(
                                            () => _customAddedNames.remove(customName),
                                          ),
                                          child: Icon(
                                            CupertinoIcons.xmark,
                                            size: 12,
                                            color: skin.accentColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),

                      // Toolbar row: count + select all + clear
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 2, 18, 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                trimmedQuery.isNotEmpty
                                    ? t(
                                        '$_totalAvailable matches${_fromCloud ? '' : ' (cached)'}',
                                        '找到 $_totalAvailable 道相关菜品',
                                      )
                                    : t(
                                        '$_totalAvailable dishes · tap to pick',
                                        '本类共 $_totalAvailable 道，点击即可多选',
                                      ),
                                style: TextStyle(fontSize: 12.5, color: skin.secondaryInkColor),
                              ),
                            ),
                            if (totalSelected > 0 && !_busy)
                              GestureDetector(
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    _selectedMap.clear();
                                    _customAddedNames.clear();
                                    _customCtrl.clear();
                                  });
                                },
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  child: Text(
                                    t('Clear', '清空已选'),
                                    style: TextStyle(fontSize: 12.5, color: skin.mutedInkColor),
                                  ),
                                ),
                              ),
                            if (_visibleDishes.any((d) => !_isAlreadyInKitchen(d, isEn)))
                              GestureDetector(
                                onTap: () => _toggleSelectAllVisible(isEn),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                                  child: Text(
                                    _visibleDishes
                                            .where((d) => !_isAlreadyInKitchen(d, isEn))
                                            .every((d) => _selectedMap.containsKey(d.id))
                                        ? t('Unselect', '取消本页')
                                        : t('Select page', '全选本页'),
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: skin.accentColor,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),

                      // Scrollable dish list + search-to-custom-add + pagination
                      Expanded(
                        child: _loadingList && _visibleDishes.isEmpty
                            ? const Center(child: CupertinoActivityIndicator())
                            : IgnorePointer(
                                ignoring: _busy,
                                child: ListView(
                                  padding: const EdgeInsets.fromLTRB(18, 2, 18, 24),
                                  children: [
                                    // Instant search-to-custom-add card when searching
                                    if (trimmedQuery.isNotEmpty &&
                                        !hasExactMatch &&
                                        !queryAlreadyQueued) ...[
                                      _buildCustomSearchPromptCard(trimmedQuery, isEn, t, skin),
                                      const SizedBox(height: 10),
                                    ],

                                    if (_loadingList)
                                      const Padding(
                                        padding: EdgeInsets.symmetric(vertical: 16),
                                        child: Center(child: CupertinoActivityIndicator()),
                                      )
                                    else if (_visibleDishes.isEmpty)
                                      Padding(
                                        padding: const EdgeInsets.symmetric(vertical: 20),
                                        child: Column(
                                          children: [
                                            Icon(
                                              CupertinoIcons.search,
                                              size: 30,
                                              color: skin.mutedInkColor,
                                            ),
                                            const SizedBox(height: 8),
                                            Text(
                                              t('Not in the catalog yet', '常见菜库暂未收录这道菜'),
                                              style: TextStyle(
                                                fontSize: 15,
                                                fontWeight: FontWeight.w600,
                                                color: skin.inkColor,
                                              ),
                                            ),
                                            const SizedBox(height: 4),
                                            Text(
                                              t(
                                                'Use the card above to add it right away.',
                                                '可以直接点上方卡片一键加入，或自主填写图片和做法。',
                                              ),
                                              style: TextStyle(
                                                fontSize: 13,
                                                color: skin.secondaryInkColor,
                                              ),
                                            ),
                                          ],
                                        ),
                                      )
                                    else ...[
                                      for (final dish in _visibleDishes) ...[
                                        _buildDishCard(dish, isEn, t, skin),
                                        const SizedBox(height: 8),
                                      ],
                                      if (_hasMore)
                                        Padding(
                                          padding: const EdgeInsets.only(top: 4, bottom: 8),
                                          child: GhostPillButton(
                                            key: const ValueKey('quick_menu.load_more'),
                                            label: _loadingMore
                                                ? t('Loading...', '加载中...')
                                                : t(
                                                    'Load more (${_visibleDishes.length}/$_totalAvailable)',
                                                    '加载更多菜品（已显示 ${_visibleDishes.length}/$_totalAvailable）',
                                                  ),
                                            onPressed: _loadingMore
                                                ? null
                                                : () => _fetchCatalog(reset: false),
                                          ),
                                        ),
                                    ],

                                    const SizedBox(height: 8),
                                    // Auto-categorize & batch paste options
                                    AppCard(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 10,
                                      ),
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      t('Auto-group by cuisine', '自动按菜系建分类'),
                                                      style: TextStyle(
                                                        fontSize: 14,
                                                        fontWeight: FontWeight.w600,
                                                        color: skin.inkColor,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      t(
                                                        'Creates clean sections like Chinese, Pasta & Baking',
                                                        '导入后自动分好家常菜、西餐、烘焙等分类',
                                                      ),
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        color: skin.secondaryInkColor,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              CupertinoSwitch(
                                                value: _autoCategorize,
                                                activeTrackColor: skin.switchActiveColor,
                                                inactiveTrackColor: skin.switchInactiveColor,
                                                onChanged: (v) =>
                                                    setState(() => _autoCategorize = v),
                                              ),
                                            ],
                                          ),
                                          const Padding(
                                            padding: EdgeInsets.symmetric(vertical: 8),
                                            child: Divider(),
                                          ),
                                          GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTap: () => setState(
                                              () => _showCustomInput = !_showCustomInput,
                                            ),
                                            child: Row(
                                              children: [
                                                Icon(
                                                  CupertinoIcons.text_badge_plus,
                                                  size: 16,
                                                  color: skin.accentColor,
                                                ),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Text(
                                                    t(
                                                      'Paste multiple custom dish names',
                                                      '批量粘贴多道自定义菜名（每行一道）',
                                                    ),
                                                    style: TextStyle(
                                                      fontSize: 13.5,
                                                      fontWeight: FontWeight.w600,
                                                      color: skin.inkColor,
                                                    ),
                                                  ),
                                                ),
                                                Icon(
                                                  _showCustomInput
                                                      ? CupertinoIcons.chevron_up
                                                      : CupertinoIcons.chevron_down,
                                                  size: 14,
                                                  color: skin.mutedInkColor,
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (_showCustomInput) ...[
                                            const SizedBox(height: 10),
                                            TextField(
                                              controller: _customCtrl,
                                              minLines: 3,
                                              maxLines: 6,
                                              readOnly: _busy,
                                              decoration: InputDecoration(
                                                labelText: t('One dish per line', '每行一道菜名'),
                                                hintText: t(
                                                  'Garlic bread\nLemon tart',
                                                  '外婆红烧茄子\n秘制卤牛肉',
                                                ),
                                              ),
                                              onChanged: (_) => setState(() {}),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),

                      // Sticky bottom action bar
                      Container(
                        padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
                        decoration: BoxDecoration(
                          color: skin.surfaceColor,
                          border: Border(
                            top: BorderSide(color: skin.cardBorderColor, width: 0.7),
                          ),
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (overLimit)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: Text(
                                  t(
                                    'Add up to $_maxBatchLimit dishes at a time.',
                                    '一次最多批量加入 $_maxBatchLimit 道菜，可分批添加。',
                                  ),
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    color: AppColors.danger,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            if (_failed)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 8),
                                child: InfoBanner(
                                  message: t(
                                    'Saved $_saved. Retry to add the rest.',
                                    '已保存 $_saved 道，点击重试会跳过已保存的菜。',
                                  ),
                                ),
                              ),
                            PrimaryPillButton(
                              key: const ValueKey('quick_menu.submit'),
                              label: _busy
                                  ? t(
                                      'Adding $_saved / $_totalToSave...',
                                      '正在加入菜单 $_saved / $_totalToSave...',
                                    )
                                  : totalSelected == 0
                                      ? t('Pick dishes to add', '勾选想加入的菜品')
                                      : t(
                                          'Add $totalSelected dishes to menu',
                                          '一键加入菜单 · $totalSelected 道',
                                        ),
                              icon: _busy ? null : CupertinoIcons.plus_circle_fill,
                              loading: _busy,
                              onPressed: _busy || totalSelected == 0 || overLimit
                                  ? null
                                  : () => _save(isEn),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildCustomSearchPromptCard(
    String query,
    bool isEn,
    String Function(String, String) t,
    AppSkinData skin,
  ) {
    return AppCard(
      padding: const EdgeInsets.all(14),
      border: Border.all(color: skin.accentColor.withValues(alpha: 0.45), width: 1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(CupertinoIcons.sparkles, size: 16, color: skin.accentColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  t('Add "$query" as your own dish', '自主添加「$query」'),
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: skin.inkColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  key: const ValueKey('quick_menu.add_custom_quick'),
                  onTap: () => _quickAddCustomFromQuery(query, isEn),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    decoration: BoxDecoration(
                      color: skin.accentSoftColor,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      t('+ Quick add to batch', '＋ 加入本次批量清单'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: skin.accentColor,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: GestureDetector(
                  key: const ValueKey('quick_menu.add_custom_full'),
                  onTap: () => _openManualCreate(initialName: query),
                  child: Container(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    decoration: BoxDecoration(
                      color: skin.surfaceSoftColor,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: skin.cardBorderColor, width: 0.8),
                    ),
                    alignment: Alignment.center,
                    child: Text(
                      t('Full details & photo', '去配图和写简介'),
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: skin.inkColor,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _categoryPill({
    required String id,
    required String label,
    required int selectedCount,
    required bool active,
    required AppSkinData skin,
  }) {
    return GestureDetector(
      onTap: _busy
          ? null
          : () {
              HapticFeedback.selectionClick();
              _searchDebounce?.cancel();
              setState(() {
                _activeCategoryId = id;
                if (_query.isNotEmpty) {
                  _searchCtrl.clear();
                  _query = '';
                }
              });
              _fetchCatalog(reset: true);
            },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: active ? skin.primaryButtonBg : skin.surfaceColor,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active ? skin.primaryButtonBg : skin.pillBorderColor,
            width: active ? 1.0 : skin.pillBorderWidth,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: active ? skin.primaryButtonFg : skin.inkColor,
              ),
            ),
            if (selectedCount > 0) ...[
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1),
                decoration: BoxDecoration(
                  color: active
                      ? skin.primaryButtonFg.withValues(alpha: 0.22)
                      : skin.accentSoftColor,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$selectedCount',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: active ? skin.primaryButtonFg : skin.accentColor,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildDishCard(
    CommonDishTemplate dish,
    bool isEn,
    String Function(String, String) t,
    AppSkinData skin,
  ) {
    final alreadyAdded = _isAlreadyInKitchen(dish, isEn);
    final selected = !alreadyAdded && _selectedMap.containsKey(dish.id);
    final tags = dish.localizedTags(isEn);
    final desc = dish.localizedDescription(isEn);

    return GestureDetector(
      key: ValueKey('quick_menu.dish.${dish.id}'),
      behavior: HitTestBehavior.opaque,
      onTap: () => _toggleDish(dish, isEn),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? skin.accentSoftColor.withValues(alpha: 0.55) : skin.surfaceColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? skin.accentColor : skin.cardBorderColor,
            width: selected ? 1.4 : skin.cardBorderWidth,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          dish.localizedName(isEn),
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: alreadyAdded ? skin.mutedInkColor : skin.inkColor,
                          ),
                        ),
                      ),
                      if (dish.isSignature && !alreadyAdded) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: skin.accentSoftColor,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            t('Popular', '人气'),
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: skin.accentColor,
                            ),
                          ),
                        ),
                      ],
                      if (alreadyAdded) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                          decoration: BoxDecoration(
                            color: skin.surfaceSoftColor,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            t('In menu', '已在菜单'),
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: skin.mutedInkColor,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (desc.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      desc,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: alreadyAdded ? skin.mutedInkColor : skin.secondaryInkColor,
                      ),
                    ),
                  ],
                  if (tags.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      children: [
                        for (final tag in tags.take(3))
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: skin.surfaceSoftColor,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              tag,
                              style: TextStyle(fontSize: 11, color: skin.secondaryInkColor),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Icon(
              alreadyAdded
                  ? CupertinoIcons.checkmark_circle
                  : (selected ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle),
              size: 23,
              color: alreadyAdded
                  ? skin.mutedInkColor.withValues(alpha: 0.6)
                  : (selected ? skin.accentColor : skin.mutedInkColor),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editImportedDish(int index) async {
    final dish = _importedDishes[index];
    final state = AppStateScope.read(context);
    final res = await pushCupertino(
      context,
      DishFormScreen(kitchenId: widget.kitchenId, existing: dish),
    );
    if (!mounted || res == null) return;
    final refreshed = await state.backend.fetchDish(dish.id);
    if (!mounted) return;
    if (refreshed == null) {
      setState(() {
        _importedDishes.removeAt(index);
        _saved = _importedDishes.length;
      });
      state.bumpDataVersion();
      return;
    }
    if (refreshed.coverImage != null && !_signedImageUrls.containsKey(refreshed.coverImage!)) {
      try {
        final urls = await state.backend.signImageUrls([refreshed.coverImage!]);
        if (mounted) _signedImageUrls.addAll(urls);
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _importedDishes[index] = refreshed;
    });
    state.bumpDataVersion();
  }

  Widget _buildSuccessView(
    BuildContext context,
    String Function(String, String) t,
    AppSkinData skin,
  ) {
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
            children: [
              Column(
                children: [
                  Container(
                    width: 60,
                    height: 60,
                    decoration: BoxDecoration(
                      color: skin.accentSoftColor,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      CupertinoIcons.checkmark_alt,
                      size: 30,
                      color: skin.accentColor,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    t('Menu saved · $_saved new dishes', '菜单已更新 · 新增 $_saved 道菜'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: skin.inkColor,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    t(
                      'Tap any dish below to add photos, edit tags, description, or recipe.',
                      '点击下方任意菜品，可立即补充图片、修改标签、简介与做法。',
                    ),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13.5, color: skin.secondaryInkColor, height: 1.45),
                  ),
                ],
              ),
              if (_importedDishes.isNotEmpty) ...[
                const SizedBox(height: 20),
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (var i = 0; i < _importedDishes.length; i++) ...[
                        if (i > 0) const Divider(indent: 72),
                        _buildImportedDishRow(_importedDishes[i], i, t, skin),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 14),
          decoration: BoxDecoration(
            color: skin.surfaceColor,
            border: Border(top: BorderSide(color: skin.cardBorderColor, width: 0.7)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              PrimaryPillButton(
                label: t('Preview as a guest', '预览朋友看到的菜单'),
                icon: CupertinoIcons.eye,
                onPressed: () => Navigator.pushReplacement(
                  context,
                  MaterialPageRoute(
                    builder: (_) => GuestPreviewScreen(kitchenId: widget.kitchenId),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              GhostPillButton(
                label: t('Done', '完成并返回'),
                onPressed: () => Navigator.pop(context, true),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildImportedDishRow(
    Dish dish,
    int index,
    String Function(String, String) t,
    AppSkinData skin,
  ) {
    final coverUrl = dish.coverImage != null ? _signedImageUrls[dish.coverImage!] : null;
    final hasPhoto = dish.coverImage != null && dish.coverImage!.isNotEmpty;
    return ListTile(
      key: ValueKey('quick_menu.imported.${dish.id}'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      leading: DishCover(
        imageUrl: coverUrl,
        initial: dish.initial,
        dishName: dish.name,
        tags: dish.tags,
        size: 46,
        radius: 10,
      ),
      title: Text(
        dish.name,
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w700,
          color: skin.inkColor,
        ),
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (dish.description.trim().isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              dish.description,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: skin.secondaryInkColor),
            ),
          ],
          if (dish.tags.isNotEmpty) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final tag in dish.tags.take(3))
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                    decoration: BoxDecoration(
                      color: skin.surfaceSoftColor,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Text(
                      tag,
                      style: TextStyle(fontSize: 10.5, color: skin.secondaryInkColor),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: hasPhoto ? skin.surfaceSoftColor : skin.accentSoftColor,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              hasPhoto ? t('Edit', '编辑') : t('Add photo / Edit', '补图·编辑'),
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: hasPhoto ? skin.secondaryInkColor : skin.accentColor,
              ),
            ),
          ),
          const SizedBox(width: 4),
          Icon(CupertinoIcons.chevron_right, size: 14, color: skin.mutedInkColor),
        ],
      ),
      onTap: () => _editImportedDish(index),
    );
  }
}
