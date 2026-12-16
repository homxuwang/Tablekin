import 'quick_menu_screen.dart';
import 'guest_preview_screen.dart';
import '../utils/language.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../widgets/common_widgets.dart';
import 'ai_menu_wizard_screen.dart';
import 'dish_form_screen.dart';

class DishesManageScreen extends StatefulWidget {
  final int kitchenId;
  final int initialSegment; // 0 = dishes, 1 = categories

  const DishesManageScreen({
    super.key,
    required this.kitchenId,
    this.initialSegment = 0,
  });

  @override
  State<DishesManageScreen> createState() => _DishesManageScreenState();
}

class _DishesManageScreenState extends State<DishesManageScreen> {
  late int _segment;
  List<Category> _categories = [];
  List<Dish> _dishes = [];
  Map<String, String> _signedUrls = {};

  final _newCatCtrl = TextEditingController();
  bool _sortingDishes = false;
  bool _sortingCategories = false;
  bool _todayMenuMode = false;
  bool _savingTodayMenu = false;
  final Map<int, bool> _draftAvailable = {};
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _segment = widget.initialSegment;
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _newCatCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final backend = AppStateScope.read(context).backend;
      final cats = await backend.fetchCategories(widget.kitchenId);
      final dishes = await backend.fetchDishes(widget.kitchenId);
      final coverPaths = dishes.map((d) => d.coverImage).whereType<String>().toList();
      final signed = coverPaths.isNotEmpty
          ? await backend.signImageUrls(coverPaths)
          : <String, String>{};
      if (!mounted) return;
      setState(() {
        _categories = cats;
        _dishes = dishes;
        _signedUrls = signed;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addCategory() async {
    final name = _newCatCtrl.text.trim();
    if (name.isEmpty) return;
    try {
      await AppStateScope.read(context).backend.createCategory(widget.kitchenId, name);
      _newCatCtrl.clear();
      await _load();
      if (mounted) showAppToast(context, '已添加分类「$name」');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _toggleCategory(Category cat, bool value) async {
    try {
      await AppStateScope.read(context).backend.updateCategory(cat.id, isPublic: value);
      await _load();
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _deleteCategory(Category cat) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text('删除分类「${cat.name}」？'),
        content: const Text('分类下的菜品不会被删除，会变为未分类。'),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await AppStateScope.read(context).backend.deleteCategory(cat.id);
      await _load();
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _saveDishOrder() async {
    final ids = _dishes.map((d) => d.id).toList();
    try {
      await AppStateScope.read(context)
          .backend
          .reorderKitchenItems(widget.kitchenId, 'dishes', ids, ids);
      if (mounted) {
        setState(() => _sortingDishes = false);
        showAppToast(context, '菜品顺序已保存');
      }
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _saveCategoryOrder() async {
    final ids = _categories.map((c) => c.id).toList();
    try {
      await AppStateScope.read(context)
          .backend
          .reorderKitchenItems(widget.kitchenId, 'categories', ids, ids);
      if (mounted) {
        setState(() => _sortingCategories = false);
        showAppToast(context, '分类顺序已保存');
      }
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  String _categoryName(int? categoryId) {
    if (categoryId == null) return '未分类';
    final match = _categories.where((c) => c.id == categoryId).firstOrNull;
    return match?.name ?? '未分类';
  }

  @override
  Widget build(BuildContext context) {
    final isDishes = _segment == 0;
    final canSort = isDishes ? _dishes.length > 1 : _categories.length > 1;
    final isSorting = isDishes ? _sortingDishes : _sortingCategories;

    return Scaffold(
      appBar: AppBar(
        title: const Text('菜品与分类'),
        actions: [
          if (AppConfig.enableAiMenu && isDishes && !_sortingDishes)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              onPressed: () async {
                final changed = await pushCupertino(
                  context,
                  AiMenuWizardScreen(kitchenId: widget.kitchenId),
                );
                if (changed == true) _load();
              },
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(CupertinoIcons.sparkles, size: 15, color: AppColors.accent),
                  SizedBox(width: 3),
                  Text(
                    'AI建菜',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: AppColors.accent,
                    ),
                  ),
                ],
              ),
            ),
          if (canSort)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              onPressed: () {
                if (isDishes) {
                  if (_sortingDishes) {
                    _saveDishOrder();
                  } else {
                    setState(() => _sortingDishes = true);
                  }
                } else {
                  if (_sortingCategories) {
                    _saveCategoryOrder();
                  } else {
                    setState(() => _sortingCategories = true);
                  }
                }
              },
              child: Text(
                isSorting ? '完成' : '排序',
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
            child: SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<int>(
                backgroundColor: context.skin.segmentedTrackColor,
                thumbColor: context.skin.segmentedThumbColor,
                groupValue: _segment,
                children: {
                  0: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      '菜品 · ${_dishes.length}',
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                  1: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(
                      '分类 · ${_categories.length}',
                      style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                },
                onValueChanged: (v) {
                  if (v == null) return;
                  setState(() {
                    _segment = v;
                    _sortingDishes = false;
                    _sortingCategories = false;
                  });
                },
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CupertinoActivityIndicator())
                : RefreshIndicator(
                    color: AppColors.primary,
                    onRefresh: _load,
                    child: isDishes ? _buildDishesTab() : _buildCategoriesTab(),
                  ),
          ),
        ],
      ),
    );
  }

  void _enterTodayMenuMode() {
    HapticFeedback.selectionClick();
    setState(() {
      _sortingDishes = false;
      _todayMenuMode = true;
      _draftAvailable
        ..clear()
        ..addEntries(_dishes.map((d) => MapEntry(d.id, d.isAvailable)));
    });
  }

  Future<void> _saveTodayMenu() async {
    if (_savingTodayMenu) return;
    setState(() => _savingTodayMenu = true);
    try {
      final state = AppStateScope.read(context);
      final changed = _dishes.where((d) {
        final next = _draftAvailable[d.id] ?? d.isAvailable;
        return next != d.isAvailable;
      }).toList();
      for (final d in changed) {
        await state.backend.updateDish(
          d.id,
          isAvailable: _draftAvailable[d.id] ?? d.isAvailable,
        );
      }
      final availableCount =
          _dishes.where((d) => _draftAvailable[d.id] ?? d.isAvailable).length;
      state.bumpDataVersion();
      state.trackFunnelEvent(
        'today_menu_updated',
        properties: {'dish_count': availableCount},
      );
      if (!mounted) return;
      setState(() {
        _todayMenuMode = false;
        _savingTodayMenu = false;
      });
      showAppToast(context, '已更新今日菜单（$availableCount 道今日可点）');
      await _load();
    } catch (e) {
      if (mounted) {
        setState(() => _savingTodayMenu = false);
        showAppToast(context, friendlyError(e), isError: true);
      }
    }
  }

  Widget _buildDishesTab() {
    final skin = context.skin;
    final selectedTodayCount = _todayMenuMode
        ? _dishes.where((d) => _draftAvailable[d.id] ?? d.isAvailable).length
        : 0;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 44),
      children: [
        if (_error != null) InfoBanner(message: _error!),
        if (_todayMenuMode) ...[
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: Border.all(color: skin.accentColor.withValues(alpha: 0.4), width: 1),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(CupertinoIcons.checkmark_seal_fill, size: 17, color: skin.accentColor),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        '今日可做 · $selectedTodayCount / ${_dishes.length} 道',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: skin.inkColor,
                        ),
                      ),
                    ),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      minimumSize: const Size(0, 26),
                      onPressed: _savingTodayMenu
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                for (final d in _dishes) {
                                  _draftAvailable[d.id] = true;
                                }
                              });
                            },
                      child: Text('全开', style: TextStyle(fontSize: 13, color: skin.accentColor, fontWeight: FontWeight.w600)),
                    ),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      minimumSize: const Size(0, 26),
                      onPressed: _savingTodayMenu
                          ? null
                          : () {
                              HapticFeedback.selectionClick();
                              setState(() {
                                for (final d in _dishes) {
                                  _draftAvailable[d.id] = false;
                                }
                              });
                            },
                      child: Text('全暂停', style: TextStyle(fontSize: 13, color: skin.secondaryInkColor)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '快速勾选今天冰箱备齐、可以做的菜，关闭的菜会临时标为「暂不做」。',
                  style: TextStyle(fontSize: 12, color: skin.secondaryInkColor),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ] else if (!_sortingDishes && _error == null) ...[
          Wrap(spacing: 8, runSpacing: 6, children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.playlist_add),
              label: Text(copyFor(context, 'Common dishes', '从常见菜库加菜')),
              onPressed: () async {
                await pushCupertino(context, QuickMenuScreen(kitchenId: widget.kitchenId));
                if (mounted) _load();
              },
            ),
            if (_dishes.isNotEmpty)
              OutlinedButton.icon(
                key: const ValueKey('dishes.today_mode'),
                icon: const Icon(CupertinoIcons.checkmark_square, size: 17),
                label: Text(copyFor(context, 'Today’s menu', '今日可做')),
                onPressed: _enterTodayMenuMode,
              ),
            if (_dishes.isNotEmpty)
              TextButton.icon(
                icon: const Icon(Icons.visibility_outlined),
                label: Text(copyFor(context, 'Guest preview', '食客预览')),
                onPressed: () => pushCupertino(context, GuestPreviewScreen(kitchenId: widget.kitchenId)),
              ),
          ]),
          const SizedBox(height: 10),
        ],
        if (_dishes.isEmpty)
          EmptyStateView(
            icon: CupertinoIcons.square_list,
            title: '还没有菜品',
            subtitle: AppConfig.enableAiMenu
                ? '试试 AI 一句话批量生成整份菜单，或直接从常见菜库批量勾选。'
                : '可以从中餐、西餐、烘焙等常见菜库里一键批量加入，也可以手动添加。',
            action: AppConfig.enableAiMenu
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PrimaryPillButton(
                        label: 'AI 极速建菜',
                        icon: CupertinoIcons.sparkles,
                        onPressed: () async {
                          final changed = await pushCupertino(
                            context,
                            AiMenuWizardScreen(kitchenId: widget.kitchenId),
                          );
                          if (changed == true) _load();
                        },
                      ),
                      const SizedBox(height: 10),
                      GhostPillButton(
                        label: '从常见菜库批量加菜',
                        onPressed: () async {
                          await pushCupertino(context, QuickMenuScreen(kitchenId: widget.kitchenId));
                          if (mounted) _load();
                        },
                      ),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      PrimaryPillButton(
                        label: '从常见菜库批量加菜',
                        icon: CupertinoIcons.square_list,
                        onPressed: () async {
                          await pushCupertino(context, QuickMenuScreen(kitchenId: widget.kitchenId));
                          if (mounted) _load();
                        },
                      ),
                      const SizedBox(height: 10),
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        onPressed: () async {
                          final res = await pushCupertino(
                            context,
                            DishFormScreen(kitchenId: widget.kitchenId),
                          );
                          if (res != null) _load();
                        },
                        child: const Text(
                          '或手动新增一道菜',
                          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
          )
        else ...[
          AppCard(
            padding: EdgeInsets.zero,
            child: _sortingDishes
                ? ReorderableListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _dishes.length,
                    onReorderItem: (oldIndex, newIndex) {
                      HapticFeedback.lightImpact();
                      setState(() {
                        final item = _dishes.removeAt(oldIndex);
                        _dishes.insert(newIndex, item);
                      });
                    },
                    itemBuilder: (_, idx) {
                      final d = _dishes[idx];
                      return ListTile(
                        key: ValueKey('dish-${d.id}'),
                        leading: const Icon(CupertinoIcons.line_horizontal_3, color: AppColors.textMuted),
                        title: Text(d.name, style: const TextStyle(fontWeight: FontWeight.w500)),
                        trailing: Text('${idx + 1}', style: const TextStyle(color: AppColors.textMuted)),
                      );
                    },
                  )
                : Column(
                    children: [
                      for (var i = 0; i < _dishes.length; i++) ...[
                        if (i > 0) const Divider(indent: 72),
                        _buildDishRow(_dishes[i]),
                      ],
                    ],
                  ),
          ),
          if (_todayMenuMode) ...[
            const SizedBox(height: 18),
            PrimaryPillButton(
              key: const ValueKey('dishes.today.save'),
              label: '保存今日供应（$selectedTodayCount 道可点）',
              icon: CupertinoIcons.checkmark_alt,
              loading: _savingTodayMenu,
              onPressed: _saveTodayMenu,
            ),
            const SizedBox(height: 8),
            GhostPillButton(
              label: '取消',
              onPressed: _savingTodayMenu
                  ? null
                  : () => setState(() => _todayMenuMode = false),
            ),
          ] else if (!_sortingDishes) ...[
            const SizedBox(height: 18),
            PrimaryPillButton(
              label: '新增菜品',
              icon: CupertinoIcons.plus,
              onPressed: () async {
                final res = await pushCupertino(
                  context,
                  DishFormScreen(kitchenId: widget.kitchenId),
                );
                if (res != null) _load();
              },
            ),
          ],
        ],
      ],
    );
  }

  Widget _buildDishRow(Dish dish) {
    final skin = context.skin;
    final imageUrl = dish.coverImage != null ? _signedUrls[dish.coverImage!] : null;
    if (_todayMenuMode) {
      final enabled = _draftAvailable[dish.id] ?? dish.isAvailable;
      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Opacity(
          opacity: enabled ? 1.0 : 0.45,
          child: DishCover(
            imageUrl: imageUrl,
            initial: dish.initial,
            dishName: dish.name,
            tags: dish.tags,
            size: 46,
            radius: 10,
          ),
        ),
        title: Text(
          dish.name,
          style: TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w600,
            color: enabled ? skin.inkColor : skin.mutedInkColor,
          ),
        ),
        subtitle: Text(
          enabled ? '${_categoryName(dish.categoryId)} · 今日可点' : '${_categoryName(dish.categoryId)} · 今日暂不做',
          style: TextStyle(
            fontSize: 12.5,
            color: enabled ? skin.secondaryInkColor : AppColors.danger,
          ),
        ),
        trailing: CupertinoSwitch(
          key: ValueKey('dishes.today.switch.${dish.id}'),
          value: enabled,
          activeTrackColor: skin.switchActiveColor,
          inactiveTrackColor: skin.switchInactiveColor,
          onChanged: _savingTodayMenu
              ? null
              : (v) {
                  HapticFeedback.selectionClick();
                  setState(() => _draftAvailable[dish.id] = v);
                },
        ),
        onTap: _savingTodayMenu
            ? null
            : () {
                HapticFeedback.selectionClick();
                setState(() => _draftAvailable[dish.id] = !enabled);
              },
      );
    }

    final meta = [
      _categoryName(dish.categoryId),
      if (dish.tags.isNotEmpty) dish.tags.take(2).join('·'),
      if (!dish.isPublic) '仅成员',
      if (dish.recipe.trim().isNotEmpty) '已写做法',
      if (!dish.isAvailable) '暂不做',
    ].join(' · ');

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      leading: DishCover(
        imageUrl: imageUrl,
        initial: dish.initial,
        dishName: dish.name,
        tags: dish.tags,
        size: 46,
        radius: 10,
      ),
      title: Text(
        dish.name,
        style: TextStyle(
          fontSize: 15.5,
          fontWeight: FontWeight.w500,
          color: dish.isAvailable ? AppColors.textPrimary : AppColors.textMuted,
        ),
      ),
      subtitle: Text(
        meta,
        style: TextStyle(
          fontSize: 12.5,
          color: dish.isAvailable ? AppColors.textSecondary : AppColors.danger,
        ),
      ),
      trailing: const Icon(CupertinoIcons.chevron_right, size: 15, color: AppColors.textMuted),
      onTap: () async {
        final res = await pushCupertino(
          context,
          DishFormScreen(kitchenId: widget.kitchenId, existing: dish),
        );
        if (res != null) _load();
      },
    );
  }

  Widget _buildCategoriesTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 44),
      children: [
        if (_error != null) InfoBanner(message: _error!),
        AppCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              if (_categories.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text('还没有分类，先添加一个分类', style: TextStyle(color: AppColors.textMuted)),
                )
              else if (_sortingCategories)
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _categories.length,
                  onReorderItem: (oldIndex, newIndex) {
                    HapticFeedback.lightImpact();
                    setState(() {
                      final item = _categories.removeAt(oldIndex);
                      _categories.insert(newIndex, item);
                    });
                  },
                  itemBuilder: (_, idx) {
                    final c = _categories[idx];
                    return ListTile(
                      key: ValueKey('cat-${c.id}'),
                      dense: true,
                      leading: const Icon(CupertinoIcons.line_horizontal_3, color: AppColors.textMuted),
                      title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w500)),
                      trailing: Text('${idx + 1}', style: const TextStyle(color: AppColors.textMuted)),
                    );
                  },
                )
              else
                ..._categories.map(
                  (c) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(c.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                              Text(
                                c.isPublic ? '食客可见' : '仅管理者可见',
                                style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                              ),
                            ],
                          ),
                        ),
                        CupertinoSwitch(
                          value: c.isPublic,
                          activeTrackColor: context.skin.switchActiveColor,
                          inactiveTrackColor: context.skin.switchInactiveColor,
                          onChanged: (v) => _toggleCategory(c, v),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          icon: const Icon(CupertinoIcons.trash, size: 17, color: AppColors.textMuted),
                          onPressed: () => _deleteCategory(c),
                        ),
                      ],
                    ),
                  ),
                ),
              const Divider(height: 18),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _newCatCtrl,
                      maxLength: 12,
                      decoration: const InputDecoration(
                        hintText: '新分类名称，例如家常小炒',
                        counterText: '',
                        isDense: true,
                      ),
                      onSubmitted: (_) => _addCategory(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: _addCategory,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                      decoration: BoxDecoration(
                        color: AppColors.primary,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Text(
                        '添加',
                        style: TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}
