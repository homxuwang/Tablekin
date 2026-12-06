import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/availability.dart';
import '../utils/error_messages.dart';
import '../widgets/common_widgets.dart';
import 'cart_screen.dart';
import 'dish_detail_screen.dart';
import 'manage_screen.dart';
import 'search_screen.dart';
import 'stats_screen.dart';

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
  Map<String, String> _signedUrls = {};
  Map<int, DishAvailability> _availability = {};
  Map<int, DishStats> _dishStats = {};

  int _activeCategoryId = 0;
  final Set<String> _pickedTags = {};
  final Set<int> _viewedDishIds = {};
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
        );
      } else {
        ings = const <Ingredient>[];
        recipes = const <DishIngredient>[];
        avail = await backend.fetchKitchenAvailability(widget.kitchenId);
      }
      final tags = await backend.listKitchenTags(kitchenId: widget.kitchenId);
      final stats = await backend.fetchDishStats(kitchenId: widget.kitchenId);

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
        _categories = cats;
        _dishes = dishes;
        _ingredients = ings;
        _recipes = recipes;
        _allTags = tags;
        _signedUrls = signed;
        _availability = avail;
        _dishStats = {for (final s in stats) s.dishId: s};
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

  List<Dish> get _filteredDishes {
    return _dishes.where((d) {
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
    final cartCount = state.cartTotalCount(widget.kitchenId);
    final shown = _filteredDishes;
    final blockedCount = _dishes.where((d) => _availability[d.id]?.blocked == true).length;
    final expiredCount = _dishes.where((d) => _availability[d.id]?.hasExpired == true).length;
    final shortCount = _dishes.where((d) => _availability[d.id]?.soldOut == true).length;
    final coverUrl = _kitchen?.coverPath != null ? _signedUrls[_kitchen!.coverPath!] : null;
    final hasCover = coverUrl != null && coverUrl.isNotEmpty;

    return PopScope(
      onPopInvokedWithResult: (_, _) => _flushSeenDishes(),
      child: Scaffold(
        backgroundColor: AppColors.surface,
        body: Stack(
          children: [
            RefreshIndicator(
              color: AppColors.primary,
              onRefresh: _load,
              child: CustomScrollView(
                slivers: [
                  SliverAppBar(
                    pinned: true,
                    expandedHeight: hasCover ? 228 : 132,
                    backgroundColor: AppColors.surface,
                    foregroundColor: AppColors.textPrimary,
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
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: CircleIconButton(
                          icon: CupertinoIcons.chart_bar,
                          bg: hasCover ? Colors.black.withValues(alpha: 0.36) : AppColors.surfaceSoft,
                          iconColor: hasCover ? Colors.white : AppColors.textPrimary,
                          onTap: () => pushCupertino(
                            context,
                            StatsScreen(kitchenId: widget.kitchenId, kitchenName: _kitchen?.name),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 8, 0, 8),
                        child: CircleIconButton(
                          icon: CupertinoIcons.search,
                          bg: hasCover ? Colors.black.withValues(alpha: 0.36) : AppColors.surfaceSoft,
                          iconColor: hasCover ? Colors.white : AppColors.textPrimary,
                          onTap: () => pushCupertino(
                            context,
                            SearchScreen(kitchenId: widget.kitchenId, kitchenName: _kitchen?.name),
                          ),
                        ),
                      ),
                      if (canManage)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 8, 12, 8),
                          child: CircleIconButton(
                            icon: CupertinoIcons.slider_horizontal_3,
                            bg: hasCover ? Colors.black.withValues(alpha: 0.36) : AppColors.surfaceSoft,
                            iconColor: hasCover ? Colors.white : AppColors.textPrimary,
                            onTap: () async {
                              await pushCupertino(context, ManageScreen(kitchenId: widget.kitchenId));
                              _load();
                            },
                          ),
                        )
                      else
                        const SizedBox(width: 12),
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
                                        Colors.black.withValues(alpha: 0.2),
                                        Colors.transparent,
                                        Colors.black.withValues(alpha: 0.62),
                                      ],
                                      stops: const [0, 0.4, 1],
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
                                      Text(
                                        _kitchen?.name ?? '今日菜单',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 25,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: -0.5,
                                        ),
                                      ),
                                      if ((_kitchen?.description ?? '').isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          _kitchen!.description,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: Colors.white.withValues(alpha: 0.88),
                                            fontSize: 13.5,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            )
                          : SafeArea(
                              bottom: false,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(20, 56, 20, 12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    Text(
                                      _kitchen?.name ?? '今日菜单',
                                      style: const TextStyle(
                                        fontSize: 25,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.5,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    if ((_kitchen?.description ?? '').isNotEmpty) ...[
                                      const SizedBox(height: 4),
                                      Text(
                                        _kitchen!.description,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                    ),
                  ),

                  // Horizontal category bar with per-category red dot
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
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
                        SizedBox(
                          height: 36,
                          child: ListView(
                            scrollDirection: Axis.horizontal,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            children: [
                              _categoryTab(0, '全部', hasNew: _hasUnseenInCategory(state, 0, isOwner)),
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
                  else
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
                      sliver: SliverList.separated(
                        itemCount: shown.length,
                        separatorBuilder: (_, _) => const Divider(),
                        itemBuilder: (_, idx) => _buildDishRow(shown[idx], canManage),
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
                            linkIngredients: _kitchen?.linkIngredients ?? true,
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

  Widget _categoryTab(int id, String name, {bool hasNew = false}) {
    final active = _activeCategoryId == id;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _activeCategoryId = id);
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

  Widget _buildDishRow(Dish dish, bool isMember) {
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
    final stat = _dishStats[dish.id];

    final metaParts = <String>[
      if (stat != null && stat.ratingCount > 0) '★ ${stat.avgText}',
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
              child: DishCover(imageUrl: imageUrl, initial: dish.initial, size: 84, radius: 14),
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
}
