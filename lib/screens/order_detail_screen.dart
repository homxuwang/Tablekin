import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../utils/meal_time.dart';
import '../widgets/common_widgets.dart';
import 'cart_screen.dart';
import 'food_memories_screen.dart';
import 'menu_screen.dart';

class OrderDetailScreen extends StatefulWidget {
  final int orderId;

  const OrderDetailScreen({super.key, required this.orderId});

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen> {
  KitchenOrder? _order;
  final _ratings = <int, DishRating>{};

  Future<void> _rate(KitchenOrder order, OrderItem item) async {
    final saved = await showDishRatingSheet(
      context, kitchenId: order.kitchenId, orderId: order.id,
      dishId: item.dishId!, dishName: item.dishName, existing: _ratings[item.dishId],
    );
    if (mounted && saved != null) setState(() => _ratings[saved.dishId] = saved);
  }

  bool _isChef = false;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _reorder(KitchenOrder order) async {
    if (_busy || order.items.isEmpty) return;
    setState(() => _busy = true);
    try {
      final state = AppStateScope.read(context);
      final dishes = await state.backend.fetchDishes(
        order.kitchenId,
        publicOnly: !_isChef,
      );
      final byId = {for (final d in dishes) d.id: d};
      final byName = {for (final d in dishes) d.name.trim().toLowerCase(): d};

      var addedDishes = 0;
      var skipped = 0;
      for (final item in order.items) {
        final match = (item.dishId != null ? byId[item.dishId!] : null) ??
            byName[item.dishName.trim().toLowerCase()];
        if (match == null || !match.isAvailable) {
          skipped++;
          continue;
        }
        final qty = item.quantity < 1 ? 1 : item.quantity;
        for (var i = 0; i < qty; i++) {
          state.addToCart(order.kitchenId, match);
        }
        addedDishes++;
      }

      if (!mounted) return;
      if (addedDishes == 0) {
        showAppToast(context, '原点单里的菜品目前暂不可点，去看看最新菜单吧');
        await pushCupertino(context, MenuScreen(kitchenId: order.kitchenId));
        return;
      }
      HapticFeedback.mediumImpact();
      showAppToast(
        context,
        skipped > 0
            ? '已将 $addedDishes 道菜加入餐篮（$skipped 道暂不可点已跳过）'
            : '已将全部 $addedDishes 道菜加入餐篮',
      );
      final kitchen = await state.backend.fetchKitchen(order.kitchenId);
      final ingredients = _isChef
          ? await state.backend.fetchIngredients(order.kitchenId)
          : const <Ingredient>[];
      final recipes = _isChef
          ? await state.backend.fetchRecipes(kitchenId: order.kitchenId)
          : const <DishIngredient>[];
      if (!mounted) return;
      await pushCupertino(
        context,
        CartScreen(
          kitchenId: order.kitchenId,
          kitchenName: kitchen?.name ?? order.kitchenName,
          dishes: dishes,
          ingredients: ingredients,
          recipes: recipes,
          reservationOnly: kitchen?.isReservationOnly ?? false,
          linkIngredients: kitchen?.linkIngredients ?? true,
        ),
      );
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final backend = AppStateScope.read(context).backend;
      final order = await backend.fetchOrder(widget.orderId);
      if (order != null && order.status == 'done' && order.dinerId == backend.currentUser?.id) {
        try {
          final rows = await backend.fetchDishRatings(orderId: order.id);
          _ratings.addEntries(rows.where((r) => r.userId == order.dinerId).map((r) => MapEntry(r.dishId, r)));
        } catch (_) {
          // A ratings outage should not block viewing the order.
        }
      }
      bool isChef = false;
      if (order != null) {
        final myKitchens = await backend.fetchMyKitchens();
        isChef = myKitchens.any((k) => k.id == order.kitchenId && k.canManage);
      }
      if (!mounted) return;
      setState(() {
        _order = order;
        _isChef = isChef;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _runAction(Future<void> Function() action, String successMsg) async {
    final state = AppStateScope.read(context);
    setState(() => _busy = true);
    try {
      await action();
      await state.refreshBadges();
      await _load();
      if (mounted) showAppToast(context, successMsg);
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _accept() async {
    setState(() => _busy = true);
    try {
      final res = await AppStateScope.read(context).backend.acceptOrder(widget.orderId);
      if (!mounted) return;
      if (!res.ok) {
        final msg = res.problems.map((p) => '${p.ingredientName} 不足（需 ${p.needed}，剩 ${p.stock}）').join('\n');
        showCupertinoDialog<void>(
          context: context,
          builder: (ctx) => CupertinoAlertDialog(
            title: const Text('家里食材不够，暂时做不了'),
            content: Text(msg),
            actions: [
              CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('知道了')),
            ],
          ),
        );
      } else {
        await AppStateScope.read(context).refreshBadges();
        await _load();
        if (mounted) {
          final msg = res.isReservation
              ? (res.shoppingAdded > 0
                  ? '已接预约单，预留 ${res.reservedCount} 项并将 ${res.shoppingAdded} 项缺料加入采购清单'
                  : '已接预约单，已为你预留所需食材')
              : (res.shoppingAdded > 0
                  ? '已接单，${res.shoppingAdded} 项缺料已加入采购清单'
                  : '已开始制作');
          showAppToast(context, msg);
        }
      }
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reject() async {
    final ctrl = TextEditingController();
    final reason = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('这单做不了'),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: CupertinoTextField(
            controller: ctrl,
            placeholder: '原因（选填），例如没买到排骨',
          ),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('确认回复'),
          ),
        ],
      ),
    );
    if (reason == null || !mounted) return;
    await _runAction(
      () => AppStateScope.read(context).backend.rejectOrder(widget.orderId, reason: reason),
      '已回复对方',
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final order = _order;
    final isMine = order != null && order.dinerId == state.currentUser?.id;

    return Scaffold(
      appBar: AppBar(title: const Text('点单详情')),
      body: _loading
          ? const Center(child: CupertinoActivityIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(20), child: InfoBanner(message: _error!)))
              : order == null
                  ? const EmptyStateView(icon: CupertinoIcons.doc_text, title: '找不到这一单')
                  : RefreshIndicator(
                      color: AppColors.primary,
                      onRefresh: _load,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 44),
                        children: [
                          AppCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    StatusPill(status: order.statusInfo),
                                    const Spacer(),
                                    Text(
                                      formatMonthDay(order.createdAt),
                                      style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                                _infoRow('厨房', order.kitchenName.isEmpty ? '厨房' : order.kitchenName),
                                _infoRow('谁点的', order.dinerName),
                                _infoRow(
                                  '想吃时间',
                                  mealScheduleText(
                                    orderDate: order.orderDate,
                                    mealTimeType: order.mealTimeType,
                                    start: order.mealTimeStart,
                                    end: order.mealTimeEnd,
                                  ),
                                ),
                                _infoRow('点单时间', '${formatMonthDay(order.createdAt)} ${formatTimeHm(order.createdAt)}'),
                                if (order.note.isNotEmpty) ...[
                                  const Divider(height: 22),
                                  Text('备注：${order.note}', style: const TextStyle(fontSize: 14, color: AppColors.textPrimary)),
                                ],
                                if (order.rejectReason.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    '对方回复：${order.rejectReason}',
                                    style: const TextStyle(fontSize: 14, color: AppColors.danger, fontWeight: FontWeight.w500),
                                  ),
                                ],
                              ],
                            ),
                          ),

                          SectionHeader(title: '${order.items.length} 道菜 · 共 ${order.totalPortions} 份'),
                          AppCard(
                            child: Column(
                              children: [
                                for (var i = 0; i < order.items.length; i++) ...[
                                  if (i > 0) const Divider(height: 20),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          order.items[i].dishName,
                                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                                        ),
                                      ),
                                      if (isMine && order.status == 'done' && order.items[i].dishId != null)
                                        TextButton(
                                          onPressed: () => _rate(order, order.items[i]),
                                          child: Text(_ratings.containsKey(order.items[i].dishId) ? '修改评分' : '打分'),
                                        ),
                                      Text(
                                        '×${order.items[i].quantity}',
                                        style: const TextStyle(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textSecondary,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),

                          const SectionHeader(title: '做菜进度'),
                          AppCard(
                            child: Column(
                              children: [
                                for (var i = 0; i < order.steps.length; i++)
                                  _buildStepRow(order.steps[i], isLast: i == order.steps.length - 1),
                              ],
                            ),
                          ),

                          const SizedBox(height: 22),
                          if (_isChef && order.status == 'pending') ...[
                            PrimaryPillButton(
                              label: '开始做',
                              loading: _busy,
                              onPressed: _accept,
                            ),
                            const SizedBox(height: 10),
                            if (order.ackedAt == null) ...[
                              GhostPillButton(
                                label: '标记已看',
                                onPressed: _busy
                                    ? null
                                    : () => _runAction(
                                          () => state.backend.ackOrder(order.id),
                                          '已标记已看',
                                        ),
                              ),
                              const SizedBox(height: 10),
                            ],
                            GhostPillButton(
                              label: '做不了',
                              danger: true,
                              onPressed: _busy ? null : _reject,
                            ),
                            const SizedBox(height: 10),
                          ],
                          if (_isChef && order.status == 'accepted') ...[
                            PrimaryPillButton(
                              label: '标记已做好',
                              loading: _busy,
                              onPressed: () => _runAction(
                                () async {
                                  await state.backend.finishOrder(order.id);
                                  state.trackFunnelEvent('order_completed', properties: {'source': 'order_detail'});
                                },
                                '已标记做好',
                              ),
                            ),
                            const SizedBox(height: 10),
                          ],
                          if (isMine && order.status == 'pending') ...[
                            GhostPillButton(
                              label: '撤销这一单',
                              danger: true,
                              onPressed: _busy
                                  ? null
                                  : () => _runAction(
                                        () => state.backend.cancelOrder(order.id),
                                        '已撤销点单',
                                      ),
                            ),
                            const SizedBox(height: 10),
                          ],
                          if (order.status == 'done') ...[
                            PrimaryPillButton(
                              label: '沉淀为美食回忆',
                              icon: CupertinoIcons.book_fill,
                              onPressed: () => showCaptureMemorySheet(
                                context,
                                orderId: order.id,
                                defaultTitle: '${order.kitchenName.isNotEmpty ? order.kitchenName : '私房小馆'}的一顿饭',
                                defaultStory: order.note,
                              ),
                            ),
                            const SizedBox(height: 10),
                          ],
                          if (order.items.isNotEmpty) ...[
                            PrimaryPillButton(
                              key: const ValueKey('order.reorder'),
                              label: '照这样再来一单',
                              icon: CupertinoIcons.arrow_2_circlepath,
                              loading: _busy,
                              onPressed: () => _reorder(order),
                            ),
                            const SizedBox(height: 10),
                          ],
                          GhostPillButton(
                            label: '复制这份点单',
                            icon: CupertinoIcons.doc_on_doc,
                            onPressed: () {
                              final text = [
                                '【${order.kitchenName}】${order.dinerName} 的点单',
                                ...order.items.map((e) => '• ${e.dishName} ×${e.quantity}'),
                                if (order.note.isNotEmpty) '备注：${order.note}',
                              ].join('\n');
                              Clipboard.setData(ClipboardData(text: text));
                              showAppToast(context, '已复制点单内容');
                            },
                          ),
                          const SizedBox(height: 10),
                          GhostPillButton(
                            label: '再去点菜',
                            onPressed: () => pushCupertino(context, MenuScreen(kitchenId: order.kitchenId)),
                          ),
                        ],
                      ),
                    ),
    );
  }

  Widget _infoRow(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.5),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(k, style: const TextStyle(fontSize: 13.5, color: AppColors.textSecondary)),
          ),
          Expanded(
            child: Text(v, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
          ),
        ],
      ),
    );
  }

  Widget _buildStepRow(OrderStep step, {required bool isLast}) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 10,
              height: 10,
              margin: const EdgeInsets.only(top: 5),
              decoration: BoxDecoration(
                color: step.done ? AppColors.primary : Colors.transparent,
                border: Border.all(
                  color: step.done ? AppColors.primary : AppColors.border,
                  width: 1.5,
                ),
                shape: BoxShape.circle,
              ),
            ),
            if (!isLast)
              Container(
                width: 1.4,
                height: 28,
                color: step.done ? AppColors.primary.withValues(alpha: 0.25) : AppColors.border,
              ),
          ],
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    step.label,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: step.done ? FontWeight.w600 : FontWeight.w400,
                      color: step.done ? AppColors.textPrimary : AppColors.textMuted,
                    ),
                  ),
                ),
                if (step.done && step.at != null)
                  Text(
                    formatTimeHm(step.at!),
                    style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
