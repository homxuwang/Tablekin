import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../utils/meal_time.dart';
import '../widgets/common_widgets.dart';

class IngredientsScreen extends StatefulWidget {
  final int kitchenId;

  const IngredientsScreen({super.key, required this.kitchenId});

  @override
  State<IngredientsScreen> createState() => _IngredientsScreenState();
}

class _IngredientsScreenState extends State<IngredientsScreen> {
  Kitchen? _kitchen;
  List<Ingredient> _list = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final backend = AppStateScope.read(context).backend;
      final kitchen = await backend.fetchKitchen(widget.kitchenId);
      final rows = await backend.fetchIngredients(widget.kitchenId);
      if (mounted) {
        setState(() {
          _kitchen = kitchen;
          _list = rows;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _quickChangeSmartStatus(Ingredient item) async {
    final picked = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text('更新「${item.name}」余量状态'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'in_stock'),
            child: const Text('家里有（充足）'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'low'),
            child: const Text('快用完（提醒补货）'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, 'out'),
            child: const Text('没有了（自动进采购清单）'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'unknown'),
            child: const Text('不确定'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
      ),
    );
    if (picked == null || picked == item.stockStatus || !mounted) return;
    try {
      await AppStateScope.read(context).backend.updateIngredientStatus(item.id, picked);
      await _load();
      if (mounted) showAppToast(context, '已更新「${item.name}」状态');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<DateTime?> _pickExpiryDate(DateTime? current) async {
    final now = DateTime.now();
    DateTime temp = current ?? now.add(const Duration(days: 3));
    DateTime? picked;
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => Container(
        height: 280,
        color: AppColors.surface,
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                CupertinoButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
                CupertinoButton(
                  onPressed: () {
                    picked = DateTime(temp.year, temp.month, temp.day);
                    Navigator.pop(ctx);
                  },
                  child: const Text('确定', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
              ],
            ),
            Expanded(
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.date,
                initialDateTime: temp,
                minimumDate: now.subtract(const Duration(days: 365)),
                maximumDate: now.add(const Duration(days: 365 * 3)),
                onDateTimeChanged: (d) => temp = d,
              ),
            ),
          ],
        ),
      ),
    );
    return picked;
  }

  Future<void> _openEditor([Ingredient? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final unitCtrl = TextEditingController(text: existing?.unit ?? '克');
    final stockCtrl = TextEditingController(text: existing == null ? '0' : existing.stockText);
    final alertCtrl = TextEditingController(text: existing?.alertText ?? '0');
    DateTime? expiresAt = existing?.expiresAt;
    bool clearedExpiry = false;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.skin.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        bool saving = false;
        String? localErr;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final expiryLabel = expiresAt == null
                ? '不设置'
                : '${expiresAt!.year}-${expiresAt!.month.toString().padLeft(2, '0')}-${expiresAt!.day.toString().padLeft(2, '0')}';
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    existing == null ? '新增食材' : '编辑食材',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 14),
                  if (localErr != null) InfoBanner(message: localErr!),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: '食材名称', hintText: '例如：五花肉、鸡蛋'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: unitCtrl,
                    decoration: const InputDecoration(labelText: '单位', hintText: '克 / 个 / 盒 / 瓶'),
                  ),
                  if (existing == null) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: stockCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: '家里现有数量', hintText: '0'),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: alertCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: '快用完提醒线（填 0 不提醒）',
                      hintText: '例如：200',
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        const Text('过期日期（选填）', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500)),
                        const Spacer(),
                        GestureDetector(
                          onTap: () async {
                            final picked = await _pickExpiryDate(expiresAt);
                            if (picked != null) {
                              setSheetState(() {
                                expiresAt = picked;
                                clearedExpiry = false;
                              });
                            }
                          },
                          child: Text(
                            expiryLabel,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: expiresAt != null ? AppColors.textPrimary : AppColors.textMuted,
                            ),
                          ),
                        ),
                        if (expiresAt != null) ...[
                          const SizedBox(width: 8),
                          GestureDetector(
                            onTap: () => setSheetState(() {
                              expiresAt = null;
                              clearedExpiry = true;
                            }),
                            child: const Icon(CupertinoIcons.xmark_circle_fill, size: 17, color: AppColors.textMuted),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  PrimaryPillButton(
                    label: existing == null ? '添加食材' : '保存修改',
                    loading: saving,
                    onPressed: () async {
                      final name = nameCtrl.text.trim();
                      final unit = unitCtrl.text.trim();
                      if (name.isEmpty) {
                        setSheetState(() => localErr = '请输入食材名称');
                        return;
                      }
                      final initial = double.tryParse(stockCtrl.text.trim()) ?? 0;
                      final alert = double.tryParse(alertCtrl.text.trim()) ?? 0;
                      setSheetState(() {
                        saving = true;
                        localErr = null;
                      });
                      try {
                        final backend = AppStateScope.read(context).backend;
                        if (existing == null) {
                          await backend.createIngredient(
                            kitchenId: widget.kitchenId,
                            name: name,
                            unit: unit.isEmpty ? '份' : unit,
                            initialStock: initial,
                            alertThreshold: alert,
                            expiresAt: expiresAt,
                          );
                        } else {
                          await backend.updateIngredient(
                            existing.id,
                            name: name,
                            unit: unit.isEmpty ? '份' : unit,
                            alertThreshold: alert,
                            expiresAt: expiresAt,
                            clearExpiresAt: clearedExpiry,
                          );
                        }
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        setSheetState(() {
                          saving = false;
                          localErr = friendlyError(e);
                        });
                      }
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (saved == true) {
      await _load();
      if (mounted) showAppToast(context, existing == null ? '食材已添加' : '食材已更新');
    }
  }

  Future<void> _adjustStock(Ingredient item, String mode) async {
    final isDelta = mode == 'delta';
    final valueCtrl = TextEditingController(text: isDelta ? '' : item.stockText);
    final reasonCtrl = TextEditingController();

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.skin.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        bool busy = false;
        String? err;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.border,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    '${isDelta ? '添食材' : '改余量'} · ${item.name}',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '当前余量：${item.stockText}${item.unit}',
                    style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  if (err != null) InfoBanner(message: err!),
                  TextField(
                    controller: valueCtrl,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: isDelta ? '新增数量（${item.unit}）' : '实际余量（${item.unit}）',
                      hintText: isDelta ? '例如：500' : '输入当前余量',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: reasonCtrl,
                    decoration: InputDecoration(
                      labelText: '备注（选填）',
                      hintText: isDelta ? '例如：买菜' : '例如：核对余量',
                    ),
                  ),
                  const SizedBox(height: 18),
                  PrimaryPillButton(
                    label: isDelta ? '确认添加' : '保存余量',
                    loading: busy,
                    onPressed: () async {
                      final val = double.tryParse(valueCtrl.text.trim());
                      if (val == null || val < 0 || (isDelta && val == 0)) {
                        setSheetState(() => err = '请输入有效数字');
                        return;
                      }
                      setSheetState(() {
                        busy = true;
                        err = null;
                      });
                      try {
                        await AppStateScope.read(context).backend.adjustStock(
                              ingredientId: item.id,
                              mode: mode,
                              value: val,
                              expectedStock: isDelta ? null : item.stock,
                              reason: reasonCtrl.text.trim(),
                            );
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        setSheetState(() {
                          busy = false;
                          err = friendlyError(e);
                        });
                      }
                    },
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    if (ok == true) {
      await _load();
      if (mounted) showAppToast(context, isDelta ? '已添加' : '已更新');
    }
  }

  Future<void> _showLogs(Ingredient item) async {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: context.skin.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return FutureBuilder<List<StockLog>>(
          future: AppStateScope.read(context).backend.fetchStockLogs(item.id),
          builder: (ctx, snap) {
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${item.name} · 增减记录',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 12),
                    if (snap.connectionState == ConnectionState.waiting)
                      const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CupertinoActivityIndicator()),
                      )
                    else if ((snap.data ?? const []).isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 28),
                        child: Center(
                          child: Text('还没有变动记录', style: TextStyle(color: AppColors.textMuted)),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: snap.data!.length,
                          separatorBuilder: (_, _) => const Divider(),
                          itemBuilder: (_, idx) {
                            final log = snap.data![idx];
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(log.reason, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
                                        const SizedBox(height: 2),
                                        Text(
                                          '${formatMonthDay(log.createdAt)} ${formatTimeHm(log.createdAt)}',
                                          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        '${log.changeText}${item.unit}',
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: log.isPositive ? AppColors.textPrimary : AppColors.danger,
                                        ),
                                      ),
                                      Text(
                                        '${log.balanceText}${item.unit}',
                                        style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showMoreSheet(Ingredient item) async {
    final action = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(item.name),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'logs'),
            child: const Text('查看增减记录'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'edit'),
            child: const Text('编辑食材信息'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, 'delete'),
            child: const Text('删除食材'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'logs') _showLogs(item);
    if (action == 'edit') _openEditor(item);
    if (action == 'delete') _deleteItem(item);
  }

  Future<void> _deleteItem(Ingredient item) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text('删除「${item.name}」？'),
        content: const Text('删除后菜品配方里关联的这项食材也会移除。'),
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
      await AppStateScope.read(context).backend.deleteIngredient(item.id);
      await _load();
      if (mounted) showAppToast(context, '已删除 ${item.name}');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lowItems = _list.where((e) => e.isLow).toList();
    final expiredItems = _list.where((e) => e.isExpired).toList();
    final soonItems = _list.where((e) => e.isExpiringSoon).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('家里食材'),
        actions: [
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            onPressed: () => _openEditor(),
            child: const Text('新增', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CupertinoActivityIndicator())
          : RefreshIndicator(
              color: AppColors.primary,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 44),
                children: [
                  if (_error != null) InfoBanner(message: _error!),
                  if (expiredItems.isNotEmpty || soonItems.isNotEmpty) ...[
                    AppCard(
                      color: expiredItems.isNotEmpty ? AppColors.dangerBg : AppColors.accentSoft,
                      border: Border.all(
                        color: expiredItems.isNotEmpty ? AppColors.dangerBorder : AppColors.accentBorder,
                        width: 0.8,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            expiredItems.isNotEmpty
                                ? '食材已过期 · ${expiredItems.length} 种'
                                : '食材临期 · ${soonItems.length} 种',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: expiredItems.isNotEmpty ? AppColors.danger : AppColors.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          if (expiredItems.isNotEmpty)
                            Text(
                              expiredItems.map((i) => '${i.name}（${i.expiryStatusText}）').join('、'),
                              style: const TextStyle(fontSize: 13, color: AppColors.textPrimary, height: 1.45),
                            ),
                          if (soonItems.isNotEmpty) ...[
                            if (expiredItems.isNotEmpty) const SizedBox(height: 4),
                            Text(
                              '临期：${soonItems.map((i) => '${i.name}（${i.expiryStatusText}）').join('、')}',
                              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.4),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  if (lowItems.isNotEmpty)
                    AppCard(
                      color: AppColors.accentSoft,
                      border: Border.all(color: AppColors.accentBorder, width: 0.8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '快用完了 · ${lowItems.length} 种',
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: AppColors.accent,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            lowItems.map((i) => '${i.name}（剩 ${i.stockText}${i.unit}）').join('、'),
                            style: const TextStyle(fontSize: 13, color: AppColors.textPrimary, height: 1.45),
                          ),
                        ],
                      ),
                    ),
                  SectionHeader(title: '所有食材 · ${_list.length}'),
                  if (_list.isEmpty)
                    EmptyStateView(
                      icon: CupertinoIcons.cube_box,
                      title: '还没有食材',
                      subtitle: '添加食材并在菜品里关联用量，即可自动计算可做份数。',
                      action: PrimaryPillButton(
                        label: '新增食材',
                        onPressed: () => _openEditor(),
                      ),
                    )
                  else
                    AppCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (var i = 0; i < _list.length; i++) ...[
                            if (i > 0) const Divider(indent: 16),
                            _buildIngredientRow(_list[i]),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _buildIngredientRow(Ingredient item) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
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
                        item.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (item.isExpired) ...[
                      const SizedBox(width: 6),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(color: AppColors.danger, shape: BoxShape.circle),
                      ),
                    ] else if (item.isLow) ...[
                      const SizedBox(width: 6),
                      Container(
                        width: 6,
                        height: 6,
                        decoration: const BoxDecoration(color: AppColors.accent, shape: BoxShape.circle),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                if (_kitchen?.isSmartMode == true)
                  Row(
                    children: [
                      SmallTag(
                        label: item.stockStatusText,
                        bg: item.stockStatus == 'out'
                            ? AppColors.dangerBg
                            : (item.stockStatus == 'low' ? AppColors.amberSoft : AppColors.oliveSoft),
                        fg: item.stockStatus == 'out'
                            ? AppColors.danger
                            : (item.stockStatus == 'low' ? AppColors.amber : AppColors.olive),
                      ),
                    ],
                  )
                else ...[
                  Text(
                    item.isLow
                        ? '剩 ${item.stockText}${item.unit} · 低于 ${item.alertText}${item.unit}'
                        : '剩 ${item.stockText}${item.unit}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: item.isLow ? AppColors.accent : AppColors.textSecondary,
                    ),
                  ),
                  if (item.reservedStock > 0) ...[
                    const SizedBox(height: 2),
                    Text(
                      '预约已预留 ${item.reservedText}${item.unit} · 当前可用 ${item.availableText}${item.unit}',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.amber,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
                if (item.expiresAt != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    item.expiryStatusText,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: item.isExpired || item.isExpiringSoon ? FontWeight.w600 : FontWeight.w400,
                      color: item.isExpired
                          ? AppColors.danger
                          : (item.isExpiringSoon ? AppColors.textPrimary : AppColors.textMuted),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (_kitchen?.isSmartMode == true)
            GestureDetector(
              onTap: () => _quickChangeSmartStatus(item),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Text(
                  '改状态',
                  style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            )
          else ...[
            GestureDetector(
              onTap: () => _adjustStock(item, 'delta'),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Text(
                  '添食材',
                  style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(width: 6),
            GestureDetector(
              onTap: () => _adjustStock(item, 'recount'),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSoft,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: const Text(
                  '改余量',
                  style: TextStyle(color: AppColors.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w500),
                ),
              ),
            ),
          ],
          IconButton(
            icon: const Icon(CupertinoIcons.ellipsis, size: 18, color: AppColors.textMuted),
            onPressed: () => _showMoreSheet(item),
          ),
        ],
      ),
    );
  }
}
