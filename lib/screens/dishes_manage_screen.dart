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

  Widget _buildDishesTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 44),
      children: [
        if (_error != null) InfoBanner(message: _error!),
        if (!_sortingDishes && _error == null) ...[
          Wrap(spacing: 8, children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.playlist_add),
              label: Text(copyFor(context, 'Quick menu', '快速建菜单')),
              onPressed: () async {
                await pushCupertino(context, QuickMenuScreen(kitchenId: widget.kitchenId));
                if (mounted) _load();
              },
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
                ? '试试 AI 一句话批量生成整份菜单，或手动添加第一道拿手菜。'
                : '添加你的第一道拿手菜，亲友进来就能点菜。',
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
                  )
                : PrimaryPillButton(
                    label: '新增第一道菜',
                    icon: CupertinoIcons.plus,
                    onPressed: () async {
                      final res = await pushCupertino(
                        context,
                        DishFormScreen(kitchenId: widget.kitchenId),
                      );
                      if (res != null) _load();
                    },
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
          if (!_sortingDishes) ...[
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
    final imageUrl = dish.coverImage != null ? _signedUrls[dish.coverImage!] : null;
    final meta = [
      _categoryName(dish.categoryId),
      dish.isPublic ? '公开' : '仅成员',
      dish.recipe.trim().isNotEmpty ? '已写做法' : '未写做法',
      if (!dish.isAvailable) '暂不做',
    ].join(' · ');

    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      leading: DishCover(imageUrl: imageUrl, initial: dish.initial, size: 46, radius: 10),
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
                                c.isPublic ? '所有人可见' : '仅成员可见',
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
