import 'dart:ui';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/availability.dart';
import '../utils/dietary_rules.dart';
import '../utils/error_messages.dart';
import '../widgets/common_widgets.dart';
import '../widgets/nosh_journal_widgets.dart';
import '../widgets/share_card_sheet.dart';
import 'cart_screen.dart';
import 'dish_detail_screen.dart';
import 'manage_screen.dart';
import 'search_screen.dart';
import 'wish_pool_screen.dart';

class MenuScreen extends StatefulWidget {
  final int kitchenId;

  const MenuScreen({super.key, required this.kitchenId});

  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen> {
  Kitchen? _kitchen;
  List<Category> _categories = [];
  List<Dish> _dishes = [];
  List<Ingredient> _ingredients = [];
  List<DishIngredient> _recipes = [];
  List<TagCount> _allTags = [];
  List<KitchenHouseholdProfile> _householdProfiles = [];
  Map<String, String> _signedUrls = {};
  Map<int, DishAvailability> _availability = {};

  int _activeCategoryId = 0;
  bool _onlyFavorites = false;
  Set<int> _favoriteDishIds = {};
  final Set<String> _pickedTags = {};
  final Set<int> _viewedDishIds = {};
  String _menuStyle = 'list';
  KitchenInviteLink? _activeGuestInvite;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppStateScope.read(context).setLastKitchenId(widget.kitchenId);
      _load();
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final backend = AppStateScope.read(context).backend;
      final kitchen = await backend.fetchKitchen(widget.kitchenId);
      final canManage = kitchen?.canManage == true;
      final cats = await backend.fetchCategories(widget.kitchenId, publicOnly: !canManage);
      final dishes = await backend.fetchDishes(widget.kitchenId, publicOnly: !canManage);
      final List<Ingredient> ings;
      final List<DishIngredient> recipes;
      final Map<int, DishAvailability> avail;
      if (canManage) {
        ings = await backend.fetchIngredients(widget.kitchenId);
        recipes = await backend.fetchRecipes(kitchenId: widget.kitchenId);
        avail = buildAvailability(
          dishes,
          ings,
          recipes,
          linkIngredients: kitchen?.linkIngredients ?? true,
          smart: kitchen?.isSmartMode ?? false,
        );
      } else {
        ings = const <Ingredient>[];
        recipes = const <DishIngredient>[];
        avail = await backend.fetchKitchenAvailability(widget.kitchenId);
      }
      final tags = await backend.listKitchenTags(kitchenId: widget.kitchenId);
      Set<int> favoriteIds = _favoriteDishIds;
      try {
        final favs = await backend.fetchFavoriteDishes();
        favoriteIds = favs.map((d) => d.id).toSet();
      } catch (_) {}
      List<KitchenHouseholdProfile> householdProfiles = const [];
      try {
        householdProfiles = await backend.fetchHouseholdProfiles(widget.kitchenId);
      } catch (_) {}
      KitchenInviteLink? activeGuestInvite;
      if (kitchen?.isOwner == true) {
        try {
          final links = await backend.fetchKitchenInvites(widget.kitchenId);
          activeGuestInvite = links.where((l) => l.isActive && l.isGuestInvite).firstOrNull;
        } catch (_) {}
      }

      final imagePaths = <String>[
        if (kitchen?.coverPath != null && kitchen!.coverPath!.isNotEmpty) kitchen.coverPath!,
        ...dishes.map((d) => d.coverImage).whereType<String>(),
      ];
      final signed = imagePaths.isNotEmpty
          ? await backend.signImageUrls(imagePaths)
          : <String, String>{};

      if (!mounted) return;
      setState(() {
        _kitchen = kitchen;
        _menuStyle = kitchen?.menuStyle ?? _menuStyle;
        _activeGuestInvite = activeGuestInvite;
        _categories = cats;
        _dishes = dishes;
        _ingredients = ings;
        _recipes = recipes;
        _allTags = tags;
        _favoriteDishIds = favoriteIds;
        _householdProfiles = householdProfiles;
        _signedUrls = signed;
        _availability = avail;
      });
      _recordVisibleDishes();
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _recordVisibleDishes() {
    for (final d in _filteredDishes) {
      _viewedDishIds.add(d.id);
    }
  }

  void _flushSeenDishes() {
    if (_viewedDishIds.isEmpty || !mounted) return;
    AppStateScope.read(context).markDishesSeen(_viewedDishIds);
  }

  List<DietaryConflict> _dishDietaryConflicts(Dish dish) {
    if (_householdProfiles.isEmpty) return const [];
    final ingById = {for (final ing in _ingredients) ing.id: ing.name};
    final recipeIngNames = _recipes
        .where((r) => r.dishId == dish.id)
        .map((r) => ingById[r.ingredientId])
        .whereType<String>();
    return matchDishDietaryConflicts(
      dish,
      _householdProfiles,
      ingredientNames: recipeIngNames,
    );
  }

  Future<void> _toggleFavorite(Dish dish) async {
    HapticFeedback.selectionClick();
    final wasFav = _favoriteDishIds.contains(dish.id);
    setState(() {
      if (wasFav) {
        _favoriteDishIds.remove(dish.id);
      } else {
        _favoriteDishIds.add(dish.id);
      }
    });
    try {
      final state = AppStateScope.read(context);
      await state.backend.toggleDishReaction(dish.id, 'favorite');
      state.trackFunnelEvent(
        'dish_favorited',
        properties: {'action': wasFav ? 'remove' : 'add'},
      );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (wasFav) {
          _favoriteDishIds.add(dish.id);
        } else {
          _favoriteDishIds.remove(dish.id);
        }
      });
    }
  }

  List<Dish> get _filteredDishes {
    return _dishes.where((d) {
      if (_onlyFavorites && !_favoriteDishIds.contains(d.id)) return false;
      if (_activeCategoryId != 0 && d.categoryId != _activeCategoryId) return false;
      if (_pickedTags.isNotEmpty && !_pickedTags.every((t) => d.tags.contains(t))) {
        return false;
      }
      return true;
    }).toList();
  }

  bool _hasUnseenInCategory(AppState state, int categoryId, bool isOwner) {
    return _dishes.any((d) {
      if (categoryId != 0 && d.categoryId != categoryId) return false;
      return state.isDishUnseen(d, isOwnKitchen: isOwner);
    });
  }

  Future<void> _explainShortage(Dish dish) async {
    final avail = _availability[dish.id];
    final lacks = avail?.lacks ?? const <DishShortageDetail>[];
    final expired = avail?.expiredIngredients ?? const <Ingredient>[];
    final state = AppStateScope.read(context);

    final lines = <String>[
      ...expired.map((i) => '• ${i.name}：${i.expiryStatusText}（${i.expiryDateText}）'),
      ...lacks.map((l) => '• ${l.ingredientName}：需要 ${l.needed}${l.unit}，目前剩 ${l.stock}${l.unit}'),
    ];
    final title = (expired.isNotEmpty || avail?.hasExpired == true) && lacks.isNotEmpty
        ? '「${dish.name}」食材过期且不足'
        : (expired.isNotEmpty || avail?.hasExpired == true)
            ? '「${dish.name}」食材暂不可用'
            : '「${dish.name}」食材暂时不够';
    final text = lines.isEmpty ? '这道菜当前暂时缺料，可以提醒大厨提前备菜。' : lines.join('\n');

    final reportItems = <DishShortageDetail>[
      ...lacks,
      for (final i in expired)
        if (!lacks.any((l) => l.ingredientId == i.id))
          DishShortageDetail(
            ingredientId: i.id,
            ingredientName: '${i.name}（已过期）',
            unit: i.unit,
            needed: 1,
            stock: 0,
            short: 1,
            dishes: dish.name,
          ),
      if (lacks.isEmpty && expired.isEmpty)
        DishShortageDetail(
          ingredientId: 0,
          ingredientName: '所需食材',
          unit: '份',
          needed: 1,
          stock: 0,
          short: 1,
          dishes: dish.name,
        ),
    ];

    final report = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(title),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(text),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('知道了')),
          if (reportItems.isNotEmpty)
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('提醒买食材'),
            ),
        ],
      ),
    );

    if (report == true && mounted) {
      try {
        await state.backend.reportShortage(
          kitchenId: widget.kitchenId,
          dinerName: state.dinerName.isNotEmpty ? state.dinerName : (state.currentUser?.displayName ?? '朋友'),
          problems: reportItems,
        );
        if (mounted) showAppToast(context, '已发送提醒');
      } catch (e) {
        if (mounted) showAppToast(context, friendlyError(e), isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final canManage = _kitchen?.canManage == true;
    final isOwner = _kitchen?.isOwner == true;
    final isClosedForGuest = _kitchen?.isClosed == true && !canManage;
    final preset = KitchenThemePreset.byId(_kitchen?.themeId ?? 'retro_bistro');
    final signatureDishes = _dishes.where((d) => d.isSignature && d.isAvailable).toList();
    final cartCount = state.cartTotalCount(widget.kitchenId);
    final shown = _filteredDishes;
    final blockedCount = _dishes.where((d) => _availability[d.id]?.blocked == true).length;
    final expiredCount = _dishes.where((d) => _availability[d.id]?.hasExpired == true).length;
    final shortCount = _dishes.where((d) => _availability[d.id]?.soldOut == true).length;
    final coverUrl = _kitchen?.coverPath != null ? _signedUrls[_kitchen!.coverPath!] : null;
    final hasCover = coverUrl != null && coverUrl.isNotEmpty;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return PopScope(
      onPopInvokedWithResult: (_, _) => _flushSeenDishes(),
      child: Scaffold(
        backgroundColor: isDark ? AppColors.darkBackground : preset.paper,
        body: Stack(
          children: [
            RefreshIndicator(
              color: AppColors.primary,
              onRefresh: _load,
              child: CustomScrollView(
                slivers: [
                  SliverAppBar(
                    pinned: true,
                    expandedHeight: hasCover ? 256 : 196,
                    backgroundColor: isDark ? AppColors.darkSurface : preset.paper,
                    foregroundColor: isDark ? const Color(0xFFF4EDE2) : preset.ink,
                    leading: Padding(
                      padding: const EdgeInsets.all(8),
                      child: CircleIconButton(
                        icon: CupertinoIcons.back,
                        bg: hasCover ? Colors.black.withValues(alpha: 0.36) : AppColors.surfaceSoft,
                        iconColor: hasCover ? Colors.white : AppColors.textPrimary,
                        onTap: () {
                          _flushSeenDishes();
                          Navigator.of(context).pop();
                        },
                      ),
                    ),
                    actions: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(0, 8, 8, 8),
                        child: CircleIconButton(
                          icon: CupertinoIcons.search,
                          bg: hasCover ? Colors.black.withValues(alpha: 0.36) : AppColors.surface,
                          iconColor: hasCover ? Colors.white : AppColors.textPrimary,
                          onTap: () => pushCupertino(
                            context,
                            SearchScreen(kitchenId: widget.kitchenId, kitchenName: _kitchen?.name),
                          ),
                        ),
                      ),
                      if (canManage)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(0, 8, 8, 8),
                          child: CircleIconButton(
                            icon: CupertinoIcons.slider_horizontal_3,
                            bg: hasCover ? Colors.black.withValues(alpha: 0.36) : AppColors.surface,
                            iconColor: hasCover ? Colors.white : AppColors.textPrimary,
                            onTap: () async {
                              await pushCupertino(context, ManageScreen(kitchenId: widget.kitchenId));
                              _load();
                            },
                          ),
                        ),
                      if (_kitchen != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(0, 8, 12, 8),
                          child: CircleIconButton(
                            icon: CupertinoIcons.ellipsis,
                            bg: hasCover ? Colors.black.withValues(alpha: 0.36) : AppColors.surface,
                            iconColor: hasCover ? Colors.white : AppColors.textPrimary,
                            onTap: () => showCupertinoModalPopup<void>(
                              context: context,
                              builder: (ctx) => CupertinoActionSheet(
                                actions: [
                                  CupertinoActionSheetAction(
                                    onPressed: () {
                                      Navigator.pop(ctx);
                                      pushCupertino(
                                        context,
                                        WishPoolScreen(
                                          kitchenId: widget.kitchenId,
                                          kitchenName: _kitchen!.name,
                                          canManage: canManage,
                                          existingDishes: _dishes,
                                        ),
                                      );
                                    },
                                    child: const Text('美食许愿池'),
                                  ),
                                  CupertinoActionSheetAction(
                                    onPressed: () {
                                      Navigator.pop(ctx);
                                      showMenuShareCardSheet(
                                        context,
                                        kitchen: _kitchen!,
                                        categories: _categories,
                                        dishes: _dishes,
                                        signedUrls: _signedUrls,
                                        activeGuestInvite: _activeGuestInvite,
                                      );
                                    },
                                    child: const Text('生成菜单分享卡'),
                                  ),
                                ],
                                cancelButton: CupertinoActionSheetAction(
                                  isDefaultAction: true,
                                  onPressed: () => Navigator.pop(ctx),
                                  child: const Text('取消'),
                                ),
                              ),
                            ),
                          ),
                        )
                      else
                        const SizedBox(width: 4),
                    ],
                    flexibleSpace: FlexibleSpaceBar(
                      collapseMode: CollapseMode.parallax,
                      background: hasCover
                          ? Stack(
                              fit: StackFit.expand,
                              children: [
                                AppImage(
                                  source: coverUrl,
                                  fit: BoxFit.cover,
                                  fallback: Container(color: AppColors.surfaceSoft),
                                ),
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        Colors.black.withValues(alpha: 0.25),
                                        Colors.black.withValues(alpha: 0.08),
                                        Colors.black.withValues(alpha: 0.74),
                                      ],
                                      stops: const [0, 0.38, 1],
                                    ),
                                  ),
                                ),
                                Positioned(
                                  left: 20,
                                  right: 20,
                                  bottom: 18,
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      if (_kitchen != null) ...[
                                        OpenStatusBadge(status: _kitchen!.openStatus, onDark: true),
                                        const SizedBox(height: 8),
                                      ],
                                      Text(
                                        _kitchen?.name ?? '今日菜单',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 25,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.5,
                                        ),
                                      ),
                                      if ((_kitchen?.chefBio ?? '').isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          '主厨 · ${_kitchen!.chefBio}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white.withValues(alpha: 0.92),
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                      if ((_kitchen?.story ?? '').isNotEmpty || (_kitchen?.description ?? '').isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          (_kitchen?.story ?? '').isNotEmpty ? _kitchen!.story : _kitchen!.description,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white.withValues(alpha: 0.86),
                                            fontSize: 13,
                                            height: 1.4,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            )
                          : Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: isDark
                                      ? [AppColors.darkSurface, AppColors.darkBackground]
                                      : [preset.headerBg.withValues(alpha: 0.09), preset.paper],
                                ),
                              ),
                              child: SafeArea(
                                bottom: false,
                                child: Padding(
                                  padding: const EdgeInsets.fromLTRB(20, 52, 20, 14),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.end,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (_kitchen != null) ...[
                                        Row(
                                          children: [
                                            OpenStatusBadge(status: _kitchen!.openStatus),
                                            if (_kitchen!.bookingHours.isNotEmpty) ...[
                                              const SizedBox(width: 8),
                                              Expanded(
                                                child: Text(
                                                  _kitchen!.bookingHours,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                      ],
                                      Text(
                                        _kitchen?.name ?? '今日菜单',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 23,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -0.5,
                                          color: isDark ? const Color(0xFFF4EDE2) : preset.ink,
                                        ),
                                      ),
                                      if ((_kitchen?.chefBio ?? '').isNotEmpty) ...[
                                        const SizedBox(height: 2),
                                        Text(
                                          '主厨 · ${_kitchen!.chefBio}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color: preset.accent,
                                          ),
                                        ),
                                      ],
                                      if ((_kitchen?.story ?? '').isNotEmpty || (_kitchen?.description ?? '').isNotEmpty) ...[
                                        const SizedBox(height: 3),
                                        Text(
                                          (_kitchen?.story ?? '').isNotEmpty ? _kitchen!.story : _kitchen!.description,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.35),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ),
                    ),
                  ),

                  // Bistro highlights: closed notice, signature dishes carousel, category bar & style switcher
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (isClosedForGuest)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                            child: AppCard(
                              color: AppColors.accentSoft,
                              border: Border.all(color: AppColors.accentBorder),
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                              child: const Row(
                                children: [
                                  Icon(CupertinoIcons.moon_stars, size: 16, color: AppColors.accent),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '小馆目前暂时打烊，可以先逛逛菜单，营业后再来点餐。',
                                      style: TextStyle(fontSize: 13, color: AppColors.primary, fontWeight: FontWeight.w500),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (_kitchen != null && hasCover && _kitchen!.bookingHours.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 10, 20, 0),
                            child: Row(
                              children: [
                                const Icon(CupertinoIcons.clock, size: 13, color: AppColors.textMuted),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    '营业/预约时段：${_kitchen!.bookingHours}',
                                    style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (signatureDishes.isNotEmpty) ...[
                          const Padding(
                            padding: EdgeInsets.fromLTRB(20, 16, 20, 10),
                            child: Row(
                              children: [
                                Icon(CupertinoIcons.star_fill, size: 14, color: AppColors.accent),
                                SizedBox(width: 6),
                                Text(
                                  '主厨招牌推荐',
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(
                            height: 156,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(horizontal: 20),
                              itemCount: signatureDishes.length,
                              separatorBuilder: (_, _) => const SizedBox(width: 12),
                              itemBuilder: (_, idx) => _buildSignatureCard(
                                signatureDishes[idx],
                                state,
                                preset,
                                isClosedForGuest: isClosedForGuest,
                              ),
                            ),
                          ),
                        ],
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                            child: InfoBanner(message: _error!),
                          ),
                        if (blockedCount > 0)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                            child: Row(
                              children: [
                                Container(
                                  width: 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: expiredCount > 0 ? AppColors.danger : AppColors.accent,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    expiredCount > 0 && shortCount > 0
                                        ? '$expiredCount 道菜食材过期、$shortCount 道缺料，点标签查看并提醒'
                                        : expiredCount > 0
                                            ? '$expiredCount 道菜食材已过期，点「过期」可提醒换新'
                                            : '$blockedCount 道菜家里暂时缺料，点「缺料」可提醒买食材',
                                    style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: 36,
                                child: ListView(
                                  scrollDirection: Axis.horizontal,
                                  padding: const EdgeInsets.only(left: 20, right: 8),
                                  children: [
                                    _categoryTab(0, '全部', hasNew: _hasUnseenInCategory(state, 0, isOwner)),
                                    _favoritesTab(),
                                    ..._categories.map(
                                      (c) => _categoryTab(
                                        c.id,
                                        c.name,
                                        hasNew: _hasUnseenInCategory(state, c.id, isOwner),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.only(right: 16),
                              child: GestureDetector(
                                key: const ValueKey('menu.style.toggle'),
                                onTap: () {
                                  HapticFeedback.selectionClick();
                                  setState(() {
                                    _menuStyle = switch (_menuStyle) {
                                      'list' => 'sticker',
                                      'sticker' => 'card',
                                      _ => 'list',
                                    };
                                  });
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                  decoration: BoxDecoration(
                                    color: _menuStyle == 'sticker'
                                        ? AppColors.amberSoft
                                        : AppColors.surfaceSoft,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color: _menuStyle == 'sticker'
                                          ? AppColors.amberBorder
                                          : AppColors.border,
                                      width: 0.7,
                                    ),
                                  ),
                                  child: Icon(
                                    switch (_menuStyle) {
                                      'list' => CupertinoIcons.sparkles,
                                      'sticker' => CupertinoIcons.square_grid_2x2,
                                      _ => CupertinoIcons.list_bullet,
                                    },
                                    size: 16,
                                    color: _menuStyle == 'sticker'
                                        ? AppColors.amber
                                        : AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (_allTags.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          SizedBox(
                            height: 30,
                            child: ListView(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(horizontal: 20),
                              children: _allTags.map((t) {
                                final picked = _pickedTags.contains(t.name);
                                return GestureDetector(
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() {
                                      if (picked) {
                                        _pickedTags.remove(t.name);
                                      } else {
                                        _pickedTags.add(t.name);
                                      }
                                    });
                                  },
                                  child: Container(
                                    margin: const EdgeInsets.only(right: 8),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: picked ? AppColors.accentSoft : Colors.transparent,
                                      borderRadius: BorderRadius.circular(999),
                                      border: Border.all(
                                        color: picked ? AppColors.accentBorder : AppColors.border,
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Text(
                                      '#${t.name}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: picked ? FontWeight.w600 : FontWeight.w400,
                                        color: picked ? AppColors.accent : AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        const Divider(),
                      ],
                    ),
                  ),

                  if (_loading)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(child: CupertinoActivityIndicator()),
                    )
                  else if (shown.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: EmptyStateView(
                        icon: CupertinoIcons.square_list,
                        title: _pickedTags.isNotEmpty ? '没有符合所选标签的菜' : '这个分类下还没有菜',
                        subtitle: canManage ? '点右上角管理按钮即可添加新菜' : '试试切换其他分类或标签',
                      ),
                    )
                  else if (_menuStyle == 'sticker')
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 120),
                        child: LinedPaperCard(
                          padding: const EdgeInsets.fromLTRB(22, 16, 14, 18),
                          child: GridView.builder(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              mainAxisSpacing: 16,
                              crossAxisSpacing: 12,
                              childAspectRatio: 0.68,
                            ),
                            itemCount: shown.length,
                            itemBuilder: (_, idx) => _buildDishStickerTile(
                              shown[idx],
                              isClosedForGuest: isClosedForGuest,
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
                      sliver: SliverList.separated(
                        itemCount: shown.length,
                        separatorBuilder: (_, _) =>
                            _menuStyle == 'card' ? const SizedBox(height: 14) : const Divider(),
                        itemBuilder: (_, idx) => _menuStyle == 'card'
                            ? _buildDishCard(shown[idx], isClosedForGuest: isClosedForGuest)
                            : _buildDishRow(shown[idx], canManage, isClosedForGuest: isClosedForGuest),
                      ),
                    ),
                ],
              ),
            ),

            if (cartCount > 0)
              Positioned(
                left: 20,
                right: 20,
                bottom: MediaQuery.of(context).padding.bottom + 14,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: BackdropFilter(
                    filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
                    child: GestureDetector(
                      onTap: () async {
                        HapticFeedback.mediumImpact();
                        await pushCupertino(
                          context,
                          CartScreen(
                            kitchenId: widget.kitchenId,
                            kitchenName: _kitchen?.name ?? '点菜清单',
                            dishes: _dishes,
                            ingredients: _ingredients,
                            recipes: _recipes,
                            reservationOnly: !canManage && _kitchen?.isReservationOnly == true,
                            linkIngredients: _kitchen?.isExactMode ?? true,
                          ),
                        );
                        _load();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.16),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '$cartCount',
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 13.5),
                              ),
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                '份已选菜品',
                                style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w500),
                              ),
                            ),
                            const Text(
                              '选好了',
                              style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(width: 4),
                            const Icon(CupertinoIcons.chevron_right, color: Colors.white70, size: 15),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _favoritesTab() {
    final active = _onlyFavorites;
    final favInKitchen = _dishes.where((d) => _favoriteDishIds.contains(d.id)).length;
    return GestureDetector(
      key: const ValueKey('menu.filter.favorites'),
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() {
          _onlyFavorites = !_onlyFavorites;
          if (_onlyFavorites) _activeCategoryId = 0;
        });
        _recordVisibleDishes();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 13),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppColors.danger : AppColors.surfaceSoft,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              active ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
              size: 13.5,
              color: active ? Colors.white : AppColors.danger,
            ),
            const SizedBox(width: 4),
            Text(
              favInKitchen > 0 ? '收藏 · $favInKitchen' : '收藏',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? Colors.white : AppColors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _categoryTab(int id, String name, {bool hasNew = false}) {
    final active = !_onlyFavorites && _activeCategoryId == id;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() {
          _onlyFavorites = false;
          _activeCategoryId = id;
        });
        _recordVisibleDishes();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? AppColors.primary : AppColors.surfaceSoft,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              name,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? Colors.white : AppColors.textSecondary,
              ),
            ),
            if (hasNew) ...[
              const SizedBox(width: 5),
              const RedDotBadge(size: 6),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSignatureCard(
    Dish dish,
    AppState state,
    KitchenThemePreset preset, {
    bool isClosedForGuest = false,
  }) {
    final avail = _availability[dish.id];
    final soldOut = !dish.isAvailable || (avail?.blocked == true);
    final count = state.dishCartCount(widget.kitchenId, dish.id);
    final imageUrl = dish.coverImage != null ? _signedUrls[dish.coverImage!] : null;

    return SizedBox(
      width: 184,
      child: AppCard(
        padding: EdgeInsets.zero,
        radius: 16,
        onTap: () async {
          final res = await pushCupertino(
            context,
            DishDetailScreen(dishId: dish.id, canEdit: _kitchen?.canManage == true),
          );
          if (res != null) _load();
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: 86,
              width: double.infinity,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  AppImage(
                    source: imageUrl,
                    fit: BoxFit.cover,
                    fallback: Container(
                      color: preset.headerBg.withValues(alpha: 0.14),
                      alignment: Alignment.center,
                      child: Text(
                        dish.initial,
                        style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, color: preset.ink),
                      ),
                    ),
                  ),
                  const Positioned(left: 8, top: 8, child: SignatureBadge(label: '招牌')),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          dish.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                        ),
                        if (dish.description.isNotEmpty)
                          Text(
                            dish.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (!isClosedForGuest && !soldOut)
                    GestureDetector(
                      onTap: () {
                        HapticFeedback.lightImpact();
                        state.addToCart(widget.kitchenId, dish);
                      },
                      child: Container(
                        width: 26,
                        height: 26,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: count > 0 ? AppColors.accent : AppColors.primary,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          count > 0 ? '$count' : '+',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDishCard(Dish dish, {bool isClosedForGuest = false}) {
    final state = AppStateScope.of(context);
    final avail = _availability[dish.id];
    final hasExpired = avail?.hasExpired == true;
    final soldOut = !dish.isAvailable || (avail?.blocked == true);
    final soldOutLabel = !dish.isAvailable
        ? '暂不做'
        : hasExpired
            ? '过期'
            : '缺料';
    final count = state.dishCartCount(widget.kitchenId, dish.id);
    final imageUrl = dish.coverImage != null ? _signedUrls[dish.coverImage!] : null;
    final conflicts = _dishDietaryConflicts(dish);

    return AppCard(
      padding: EdgeInsets.zero,
      radius: 18,
      onTap: () async {
        final res = await pushCupertino(
          context,
          DishDetailScreen(dishId: dish.id, canEdit: _kitchen?.canManage == true),
        );
        if (res != null) _load();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: 164,
            width: double.infinity,
            child: Stack(
              fit: StackFit.expand,
              children: [
                DishCover(
                  imageUrl: imageUrl,
                  initial: dish.initial,
                  dishName: dish.name,
                  tags: dish.tags,
                  width: double.infinity,
                  height: 164,
                  radius: 0,
                ),
                if (dish.isSignature)
                  const Positioned(left: 12, top: 12, child: SignatureBadge()),
                Positioned(
                  right: 10,
                  top: 10,
                  child: GestureDetector(
                    key: ValueKey('menu.fav.card.${dish.id}'),
                    onTap: () => _toggleFavorite(dish),
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.9),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Icon(
                        _favoriteDishIds.contains(dish.id)
                            ? CupertinoIcons.heart_fill
                            : CupertinoIcons.heart,
                        size: 16,
                        color: _favoriteDishIds.contains(dish.id)
                            ? AppColors.danger
                            : AppColors.textSecondary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dish.name,
                  style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
                ),
                if (dish.description.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    dish.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.4),
                  ),
                ],
                if (conflicts.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(CupertinoIcons.exclamationmark_triangle_fill, size: 12, color: AppColors.amber),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          '忌口提醒：${conflicts.take(2).map((c) => c.shortLabel).join('、')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11.5, color: AppColors.amber, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (avail != null && avail.text.isNotEmpty)
                            SmallTag(label: avail.text),
                          ...dish.tags.take(3).map((t) => SmallTag(label: t)),
                        ],
                      ),
                    ),
                    if (!isClosedForGuest)
                      InlineCartStepper(
                        count: count,
                        soldOut: soldOut,
                        soldOutLabel: soldOutLabel,
                        soldOutDanger: hasExpired,
                        onAdd: () => state.addToCart(widget.kitchenId, dish),
                        onRemove: () => state.decreaseFromCart(widget.kitchenId, dish.id),
                        onSoldOutTap: () => _explainShortage(dish),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDishRow(Dish dish, bool isMember, {bool isClosedForGuest = false}) {
    final state = AppStateScope.of(context);
    final avail = _availability[dish.id];
    final hasExpired = avail?.hasExpired == true;
    final soldOut = !dish.isAvailable || (avail?.blocked == true);
    final soldOutLabel = !dish.isAvailable
        ? '暂不做'
        : hasExpired
            ? '过期'
            : '缺料';
    final count = state.dishCartCount(widget.kitchenId, dish.id);
    final imageUrl = dish.coverImage != null ? _signedUrls[dish.coverImage!] : null;
    final isNew = state.isDishUnseen(dish, isOwnKitchen: _kitchen?.canManage == true);
    final conflicts = _dishDietaryConflicts(dish);

    final metaParts = <String>[
      if (conflicts.isNotEmpty) '⚠ ${conflicts.first.shortLabel}',
      if (!dish.isAvailable)
        '暂不做'
      else if (avail != null && avail.text.isNotEmpty)
        avail.text,
      ...dish.tags.take(3),
    ];

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () async {
        if (isNew) {
          AppStateScope.read(context).markDishesSeen([dish.id]);
        }
        final res = await pushCupertino(
          context,
          DishDetailScreen(dishId: dish.id, canEdit: _kitchen?.canManage == true),
        );
        if (res != null) _load();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Opacity(
              opacity: soldOut ? 0.5 : 1,
              child: DishCover(
                imageUrl: imageUrl,
                initial: dish.initial,
                dishName: dish.name,
                tags: dish.tags,
                size: 84,
                radius: 14,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: SizedBox(
                height: 84,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            dish.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.2,
                              color: soldOut ? AppColors.textMuted : AppColors.textPrimary,
                            ),
                          ),
                        ),
                        if (dish.isSignature) ...[
                          const SizedBox(width: 6),
                          const SignatureBadge(label: '招牌'),
                        ],
                        if (isNew) ...[
                          const SizedBox(width: 6),
                          const RedDotBadge(size: 6),
                          const SizedBox(width: 4),
                          const Text(
                            '上新',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppColors.danger,
                            ),
                          ),
                        ],
                        const Spacer(),
                        GestureDetector(
                          key: ValueKey('menu.fav.${dish.id}'),
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _toggleFavorite(dish),
                          child: Padding(
                            padding: const EdgeInsets.only(left: 8, top: 2, bottom: 2),
                            child: Icon(
                              _favoriteDishIds.contains(dish.id)
                                  ? CupertinoIcons.heart_fill
                                  : CupertinoIcons.heart,
                              size: 17,
                              color: _favoriteDishIds.contains(dish.id)
                                  ? AppColors.danger
                                  : AppColors.textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (dish.description.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        dish.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textSecondary,
                          height: 1.3,
                        ),
                      ),
                    ],
                    const Spacer(),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            metaParts.join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: hasExpired
                                  ? AppColors.danger
                                  : (avail?.soldOut == true)
                                      ? AppColors.accent
                                      : AppColors.textMuted,
                              fontWeight: (avail?.blocked == true) ? FontWeight.w500 : FontWeight.w400,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (!isClosedForGuest)
                          InlineCartStepper(
                            count: count,
                            soldOut: soldOut,
                            soldOutLabel: soldOutLabel,
                            soldOutDanger: hasExpired,
                            onAdd: () => state.addToCart(widget.kitchenId, dish),
                            onRemove: () => state.decreaseFromCart(widget.kitchenId, dish.id),
                            onSoldOutTap: () => _explainShortage(dish),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDishStickerTile(Dish dish, {bool isClosedForGuest = false}) {
    final state = AppStateScope.of(context);
    final skin = context.skin;
    final avail = _availability[dish.id];
    final hasExpired = avail?.hasExpired == true;
    final soldOut = !dish.isAvailable || (avail?.blocked == true);
    final soldOutLabel = !dish.isAvailable
        ? '暂不做'
        : hasExpired
            ? '过期'
            : '缺料';
    final count = state.dishCartCount(widget.kitchenId, dish.id);
    final imageUrl = dish.coverImage != null ? _signedUrls[dish.coverImage!] : null;
    final conflicts = _dishDietaryConflicts(dish);
    final isFav = _favoriteDishIds.contains(dish.id);
    final subtitle = conflicts.isNotEmpty
        ? '⚠ ${conflicts.first.shortLabel}'
        : !dish.isAvailable
            ? '暂不做'
            : (avail != null && avail.text.isNotEmpty)
                ? avail.text
                : (dish.tags.isNotEmpty ? dish.tags.first : dish.description);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () async {
        final res = await pushCupertino(
          context,
          DishDetailScreen(dishId: dish.id, canEdit: _kitchen?.canManage == true),
        );
        if (res != null) _load();
      },
      child: Opacity(
        opacity: soldOut ? 0.58 : 1.0,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 118,
              height: 98,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  DishStickerHero(
                    imageUrl: imageUrl,
                    dishName: dish.name,
                    tags: dish.tags,
                    size: 92,
                    showHalo: false,
                    showSparkles: false,
                  ),
                  if (dish.isSignature)
                    const Positioned(
                      left: 0,
                      top: 2,
                      child: SignatureBadge(label: '招牌'),
                    ),
                  Positioned(
                    right: 0,
                    top: 0,
                    child: GestureDetector(
                      key: ValueKey('menu.fav.sticker.${dish.id}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _toggleFavorite(dish),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: skin.surfaceColor.withValues(alpha: 0.94),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: skin.cardBorderColor,
                            width: 0.7,
                          ),
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          isFav ? CupertinoIcons.heart_fill : CupertinoIcons.heart,
                          size: 14,
                          color: isFav ? AppColors.danger : skin.mutedInkColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              dish.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w700,
                color: soldOut ? skin.mutedInkColor : skin.inkColor,
              ),
            ),
            if (subtitle.isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 11.5,
                  color: hasExpired
                      ? AppColors.danger
                      : (avail?.soldOut == true
                          ? AppColors.accent
                          : skin.mutedInkColor),
                ),
              ),
            ],
            if (!isClosedForGuest) ...[
              const SizedBox(height: 4),
              InlineCartStepper(
                count: count,
                soldOut: soldOut,
                soldOutLabel: soldOutLabel,
                soldOutDanger: hasExpired,
                onAdd: () => state.addToCart(widget.kitchenId, dish),
                onRemove: () => state.decreaseFromCart(widget.kitchenId, dish.id),
                onSoldOutTap: () => _explainShortage(dish),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
