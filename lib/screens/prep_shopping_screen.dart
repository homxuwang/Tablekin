import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../widgets/common_widgets.dart';

class PrepShoppingScreen extends StatefulWidget {
  final int kitchenId;
  final int initialSegment; // 0 = prep recommendations, 1 = shopping list

  const PrepShoppingScreen({
    super.key,
    required this.kitchenId,
    this.initialSegment = 0,
  });

  @override
  State<PrepShoppingScreen> createState() => _PrepShoppingScreenState();
}

class _PrepShoppingScreenState extends State<PrepShoppingScreen> {
  late int _segment;
  Kitchen? _kitchen;
  PrepRecommendations _recs = const PrepRecommendations();
  ShoppingListBundle _shopping = const ShoppingListBundle();

  final _addNameCtrl = TextEditingController();
  final _addAmountCtrl = TextEditingController();
  final _addUnitCtrl = TextEditingController();

  bool _loading = true;
  bool _generating = false;
  bool _adding = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _segment = widget.initialSegment.clamp(0, 1);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _addNameCtrl.dispose();
    _addAmountCtrl.dispose();
    _addUnitCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final backend = AppStateScope.read(context).backend;
      final kitchen = await backend.fetchKitchen(widget.kitchenId);
      final recs = await backend.fetchPrepRecommendations(widget.kitchenId);
      final shopping = await backend.fetchShoppingList(widget.kitchenId);
      if (!mounted) return;
      setState(() {
        _kitchen = kitchen;
        _recs = recs;
        _shopping = shopping;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _switchInventoryMode() async {
    final kitchen = _kitchen;
    if (kitchen == null || !kitchen.isOwner) return;
    final picked = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('切换库存管理模式'),
        message: const Text('按自家下厨习惯选择，随时可无缝切换，不会丢失已有菜品和食材数据。'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'light'),
            child: const Text('轻量模式（推荐）· 手动标可做/需买菜'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'smart'),
            child: const Text('智能模式 · 食材标有/快用完/没有'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'exact'),
            child: const Text('精确模式 · 数值余量、预约预留与核销'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
      ),
    );
    if (picked == null || picked == kitchen.inventoryMode || !mounted) return;
    try {
      await AppStateScope.read(context).backend.updateKitchenInventoryMode(widget.kitchenId, picked);
      if (!mounted) return;
      AppStateScope.read(context).bumpDataVersion();
      await _load();
      if (mounted) showAppToast(context, '已切换库存模式');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _changeDishPrepStatus(PrepRecommendationItem item) async {
    final picked = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text('设置「${item.dishName}」状态'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'ready'),
            child: const Text('今日可做'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'need_buy'),
            child: const Text('需买菜'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'reservation'),
            child: const Text('接受预约'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, 'unavailable'),
            child: const Text('暂不可做'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
      ),
    );
    if (picked == null || picked == item.prepStatus || !mounted) return;
    try {
      await AppStateScope.read(context).backend.updateDishPrepStatus(item.dishId, picked);
      await _load();
      if (mounted) showAppToast(context, '已更新「${item.dishName}」备菜状态');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _quickAddMissingToShopping(PrepMissingIngredient ing, String dishName) async {
    try {
      await AppStateScope.read(context).backend.addShoppingListItem(
            widget.kitchenId,
            name: ing.name.replaceAll('（已过期）', ''),
            amount: ing.shortAmount,
            unit: ing.unit,
            note: '用于：$dishName',
            ingredientId: ing.ingredientId > 0 ? ing.ingredientId : null,
          );
      await _load();
      if (mounted) showAppToast(context, '已加入采购清单：${ing.name}');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _generateFromOrders() async {
    setState(() => _generating = true);
    try {
      final bundle = await AppStateScope.read(context).backend.generateShoppingList(widget.kitchenId);
      if (!mounted) return;
      setState(() => _shopping = bundle);
      showAppToast(
        context,
        bundle.mergedOrderNeeds.isEmpty
            ? '当前进行中订单暂无缺少的食材'
            : '已合并生成 ${bundle.mergedOrderNeeds.length} 项待采购食材',
      );
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _addManualItem() async {
    final name = _addNameCtrl.text.trim();
    if (name.isEmpty) {
      showAppToast(context, '请先输入要买的食材名称', isError: true);
      return;
    }
    final amount = double.tryParse(_addAmountCtrl.text.trim());
    setState(() => _adding = true);
    try {
      await AppStateScope.read(context).backend.addShoppingListItem(
            widget.kitchenId,
            name: name,
            amount: amount != null && amount > 0 ? amount : null,
            unit: _addUnitCtrl.text.trim(),
          );
      _addNameCtrl.clear();
      _addAmountCtrl.clear();
      _addUnitCtrl.clear();
      await _load();
      if (mounted) showAppToast(context, '已添加「$name」');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _toggleItemChecked(ShoppingListItem item, {bool restock = false}) async {
    try {
      await AppStateScope.read(context).backend.updateShoppingListItem(
            item.id,
            checked: !item.checked,
            restock: restock,
          );
      await _load();
      if (mounted && restock && !item.checked) {
        showAppToast(context, '已勾选「${item.name}」并同步入库');
      }
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _deleteShoppingItem(ShoppingListItem item) async {
    try {
      await AppStateScope.read(context).backend.deleteShoppingListItem(item.id);
      await _load();
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _clearChecked() async {
    try {
      await AppStateScope.read(context).backend.clearCheckedShoppingItems(widget.kitchenId);
      await _load();
      if (mounted) showAppToast(context, '已清空已买齐项目');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final kitchen = _kitchen;

    return Scaffold(
      appBar: AppBar(
        title: const Text('智能备菜与采购'),
        actions: [
          if (kitchen != null && kitchen.isOwner)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              onPressed: _switchInventoryMode,
              child: Text(
                kitchen.inventoryModeText,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.accent,
                ),
              ),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 10),
            child: SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<int>(
                backgroundColor: isDark ? AppColors.darkSurfaceSoft : AppColors.surfaceSoft,
                thumbColor: isDark ? AppColors.darkSurface : AppColors.surface,
                groupValue: _segment,
                children: const {
                  0: Padding(
                    padding: EdgeInsets.symmetric(vertical: 7),
                    child: Text('今日可做推荐', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                  ),
                  1: Padding(
                    padding: EdgeInsets.symmetric(vertical: 7),
                    child: Text('多订单采购清单', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                  ),
                },
                onValueChanged: (v) {
                  if (v != null) setState(() => _segment = v);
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
                    child: _segment == 0 ? _buildRecommendationsTab() : _buildShoppingTab(),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildRecommendationsTab() {
    final kitchen = _kitchen;
    final isLight = _recs.inventoryMode == 'light';

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 44),
      children: [
        if (_error != null) InfoBanner(message: _error!),
        if (kitchen != null)
          AppCard(
            onTap: kitchen.isOwner ? _switchInventoryMode : null,
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: AppColors.oliveSoft,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: const Icon(CupertinoIcons.slider_horizontal_3, color: AppColors.olive, size: 19),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '当前：${kitchen.inventoryModeText}',
                            style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(width: 6),
                          const SmallTag(label: '确定性规则', bg: AppColors.oliveSoft, fg: AppColors.olive),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        kitchen.inventoryModeSubtitle,
                        style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                if (kitchen.isOwner)
                  const Icon(CupertinoIcons.chevron_right, size: 15, color: AppColors.textMuted),
              ],
            ),
          ),

        if (_recs.isEmpty) ...[
          const SizedBox(height: 30),
          const EmptyStateView(
            icon: CupertinoIcons.book,
            title: '暂无可推荐菜品',
            subtitle: '先在菜单里添加几道拿手菜，这里会自动按家里食材状态为你分类。',
          ),
        ],

        if (_recs.expiringPriority.isNotEmpty) ...[
          SectionHeader(title: '临期优先做 · ${_recs.expiringPriority.length} 道'),
          ..._recs.expiringPriority.map(
            (item) => _buildRecCard(
              item,
              accentBg: AppColors.amberSoft,
              accentFg: AppColors.amber,
              badge: '清冰箱优先',
              isLight: isLight,
            ),
          ),
        ],

        if (_recs.canMakeNow.isNotEmpty) ...[
          SectionHeader(title: '现在就能做 · ${_recs.canMakeNow.length} 道'),
          ..._recs.canMakeNow.map(
            (item) => _buildRecCard(
              item,
              accentBg: AppColors.oliveSoft,
              accentFg: AppColors.olive,
              badge: isLight ? '今日可做' : (item.canMake != null ? '可做 ${item.canMake} 份' : '食材齐全'),
              isLight: isLight,
            ),
          ),
        ],

        if (_recs.almostReady.isNotEmpty) ...[
          SectionHeader(title: '只差 1–2 样食材 · ${_recs.almostReady.length} 道'),
          ..._recs.almostReady.map(
            (item) => _buildRecCard(
              item,
              accentBg: AppColors.accentSoft,
              accentFg: AppColors.accent,
              badge: '顺手买齐',
              isLight: isLight,
            ),
          ),
        ],

        if (_recs.needBuy.isNotEmpty) ...[
          SectionHeader(title: '需买菜 / 接受预约 · ${_recs.needBuy.length} 道'),
          ..._recs.needBuy.map(
            (item) => _buildRecCard(
              item,
              accentBg: AppColors.surfaceSoft,
              accentFg: AppColors.textSecondary,
              badge: item.prepStatus == 'reservation' ? '接受预约' : '需备料',
              isLight: isLight,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildRecCard(
    PrepRecommendationItem item, {
    required Color accentBg,
    required Color accentFg,
    required String badge,
    required bool isLight,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          item.dishName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (item.isSignature) ...[
                        const SizedBox(width: 6),
                        const SignatureBadge(),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: isLight ? () => _changeDishPrepStatus(item) : null,
                  child: SmallTag(label: isLight ? '$badge ▾' : badge, bg: accentBg, fg: accentFg),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              item.reason,
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            if (item.missingIngredients.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: item.missingIngredients.map((m) {
                  final amt = m.shortAmount != null && m.shortAmount! > 0
                      ? ' 缺${m.shortAmount == m.shortAmount!.roundToDouble() ? m.shortAmount!.toInt() : m.shortAmount}${m.unit}'
                      : '';
                  return GestureDetector(
                    onTap: () => _quickAddMissingToShopping(m, item.dishName),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.accentSoft,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: AppColors.accentBorder),
                      ),
                      child: Text(
                        '+ 采购 ${m.name}$amt',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.accent,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildShoppingTab() {
    final pending = _shopping.items.where((i) => !i.checked).toList();
    final done = _shopping.items.where((i) => i.checked).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 44),
      children: [
        if (_error != null) InfoBanner(message: _error!),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(CupertinoIcons.cart_fill, size: 18, color: AppColors.accent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '当前有 ${_shopping.activeOrderCount} 笔进行中 / 预约订单',
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 5),
              const Text(
                '同类且单位一致的食材会自动合并总量；无法可靠换算的不同单位（如「克」与「条」）会清晰分列，绝不强行合并。',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.4),
              ),
              const SizedBox(height: 12),
              PrimaryPillButton(
                label: '从订单合并生成采购清单',
                icon: CupertinoIcons.arrow_merge,
                loading: _generating,
                onPressed: _generateFromOrders,
              ),
            ],
          ),
        ),

        const SectionHeader(title: '手动记一笔要买的菜'),
        AppCard(
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: _addNameCtrl,
                      decoration: const InputDecoration(
                        hintText: '食材名（如：小葱、五花肉）',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 1,
                    child: TextField(
                      controller: _addAmountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(hintText: '数量', isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 1,
                    child: TextField(
                      controller: _addUnitCtrl,
                      decoration: const InputDecoration(hintText: '单位', isDense: true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _adding ? null : _addManualItem,
                  icon: const Icon(CupertinoIcons.plus, size: 16),
                  label: Text(_adding ? '添加中…' : '加入采购清单'),
                ),
              ),
            ],
          ),
        ),

        SectionHeader(
          title: '待采购 · ${pending.length} 项',
        ),
        if (pending.isEmpty)
          const AppCard(
            child: Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  '采购清单空空的，家里备菜很齐全',
                  style: TextStyle(fontSize: 13.5, color: AppColors.textMuted),
                ),
              ),
            ),
          )
        else
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < pending.length; i++) ...[
                  if (i > 0) const Divider(indent: 46),
                  _buildShoppingRow(pending[i]),
                ],
              ],
            ),
          ),

        if (done.isNotEmpty) ...[
          SectionHeader(
            title: '已买齐 · ${done.length} 项',
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: Size.zero,
              onPressed: _clearChecked,
              child: const Text(
                '清空已买',
                style: TextStyle(fontSize: 12.5, color: AppColors.danger, fontWeight: FontWeight.w600),
              ),
            ),
          ),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < done.length; i++) ...[
                  if (i > 0) const Divider(indent: 46),
                  _buildShoppingRow(done[i]),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildShoppingRow(ShoppingListItem item) {
    final isUnmerged = item.note.contains('单位不同未强合并');
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: () => _toggleItemChecked(item),
            child: Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                item.checked ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                color: item.checked ? AppColors.olive : AppColors.textMuted,
                size: 22,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        item.name,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          decoration: item.checked ? TextDecoration.lineThrough : null,
                          color: item.checked ? AppColors.textMuted : null,
                        ),
                      ),
                    ),
                    if (item.quantityText.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      SmallTag(
                        label: item.quantityText,
                        bg: item.checked ? AppColors.surfaceSoft : AppColors.primaryLight,
                        fg: item.checked ? AppColors.textMuted : AppColors.primary,
                      ),
                    ],
                  ],
                ),
                if (item.note.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    item.note,
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
                if (isUnmerged) ...[
                  const SizedBox(height: 4),
                  const SmallTag(
                    label: '不同单位独立展示',
                    bg: AppColors.amberSoft,
                    fg: AppColors.amber,
                  ),
                ],
              ],
            ),
          ),
          if (!item.checked && item.ingredientId != null)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              minimumSize: Size.zero,
              onPressed: () => _toggleItemChecked(item, restock: true),
              child: const Text(
                '买好入库',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.olive),
              ),
            ),
          IconButton(
            icon: const Icon(CupertinoIcons.trash, size: 16, color: AppColors.textMuted),
            onPressed: () => _deleteShoppingItem(item),
          ),
        ],
      ),
    );
  }
}
