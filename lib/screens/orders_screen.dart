import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/auth_gate.dart';
import '../utils/error_messages.dart';
import '../utils/language.dart';
import '../utils/meal_time.dart';
import '../widgets/common_widgets.dart';
import '../widgets/sticker_art.dart';
import 'meal_events_screen.dart';
import 'order_detail_screen.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key});

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  int _inboxVersion = 0;
  String _segment = 'received'; // mine | received
  int _filterKitchenId = 0;

  List<Kitchen> _myKitchens = [];
  List<KitchenOrder> _myOrders = [];
  List<KitchenOrder> _receivedOrders = [];
  List<AppNotification> _notices = [];
  List<ShortageAlert> _alerts = [];

  bool _loading = true;
  int? _busyOrderId;
  String? _error;
  int _lastDataVersion = -1;
  AppRoleMode? _lastRoleMode;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppStateScope.of(context);
    if (_lastRoleMode != state.roleMode) {
      _lastRoleMode = state.roleMode;
      if (state.roleMode == AppRoleMode.chef) {
        _segment = 'received';
      } else if (state.roleMode == AppRoleMode.diner) {
        _segment = 'mine';
      }
    }
    if (_inboxVersion != state.inboxVersion) {
      _inboxVersion = state.inboxVersion;
      _segment = 'received';
      _filterKitchenId = 0;
    }
    if (state.tabIndex == 2 && _lastDataVersion != state.dataVersion) {
      _lastDataVersion = state.dataVersion;
      _load();
    }
  }

  int _loadVersion = 0;

  Future<void> _load() async {
    if (!mounted) return;
    final version = ++_loadVersion;
    final state = AppStateScope.read(context);
    if (!state.isSignedIn) {
      if (mounted && version == _loadVersion) setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = _myOrders.isEmpty && _receivedOrders.isEmpty;
      _error = null;
    });
    try {
      final backend = state.backend;
      final kitchens = await backend.fetchMyKitchens();
      final managedKitchens = kitchens.where((k) => k.canManage).toList();
      final myOrders = await backend.fetchMyOrders();
      final received = await backend.fetchReceivedOrders(managedKitchens.map((k) => k.id).toList());
      final notices = await backend.fetchUnreadNotifications();
      final alerts = managedKitchens.isNotEmpty
          ? (await Future.wait(managedKitchens.map((k) => backend.fetchShortageAlerts(kitchenId: k.id))))
              .expand((e) => e)
              .toList()
          : <ShortageAlert>[];

      if (!mounted || version != _loadVersion) return;
      setState(() {
        _myKitchens = managedKitchens;
        _myOrders = myOrders;
        _receivedOrders = received;
        _notices = notices;
        _alerts = alerts;
        if (managedKitchens.isEmpty && _segment == 'received') {
          _segment = 'mine';
        }
      });
    } catch (e) {
      if (mounted && version == _loadVersion) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted && version == _loadVersion) setState(() => _loading = false);
    }
  }

  Future<void> _runOrderAction(int orderId, Future<void> Function() action, String msg) async {
    final state = AppStateScope.read(context);
    setState(() => _busyOrderId = orderId);
    try {
      await action();
      await state.refreshBadges();
      await _load();
      if (mounted) showAppToast(context, msg);
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busyOrderId = null);
    }
  }

  Future<void> _acceptOrder(KitchenOrder order) async {
    setState(() => _busyOrderId = order.id);
    try {
      final res = await AppStateScope.read(context).backend.acceptOrder(order.id);
      if (!mounted) return;
      if (!res.ok) {
        final detail = res.problems
            .map((p) => '${p.ingredientName}：需 ${p.needed}，剩 ${p.stock}')
            .join('\n');
        showCupertinoDialog<void>(
          context: context,
          builder: (ctx) => CupertinoAlertDialog(
            title: const Text('家里食材不够，暂时做不了'),
            content: Text(detail),
            actions: [
              CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('知道了')),
            ],
          ),
        );
      } else {
        await AppStateScope.read(context).refreshBadges();
        await _load();
        if (mounted) showAppToast(context, '已开始制作，食材已扣除');
      }
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busyOrderId = null);
    }
  }

  Future<void> _rejectOrder(KitchenOrder order) async {
    final release = order.status == 'accepted';
    final ctrl = TextEditingController();
    final reason = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(release ? '取消预约并释放预留食材？' : '这单做不了'),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: CupertinoTextField(controller: ctrl, placeholder: '回复原因（选填）'),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('确认'),
          ),
        ],
      ),
    );
    if (reason == null || !mounted) return;
    await _runOrderAction(
      order.id,
      () => release
          ? AppStateScope.read(context).backend.releaseOrder(order.id, reason: reason)
          : AppStateScope.read(context).backend.rejectOrder(order.id, reason: reason),
      release ? '预约已取消' : '已回复对方',
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final pendingReceived = _receivedOrders.where((o) => o.status == 'pending').length;

    final shownOrders = _segment == 'mine'
        ? _myOrders
        : _receivedOrders
            .where((o) => _filterKitchenId == 0 || o.kitchenId == _filterKitchenId)
            .toList();

    final active = shownOrders.where((o) => o.isOngoing).toList();
    final history = shownOrders.where((o) => !o.isOngoing).toList();
    final skin = context.skin;
    return Scaffold(
      body: SkinPaperBackground(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Row(
                            children: [
                              Text(
                                state.roleMode == AppRoleMode.chef
                                    ? copyFor(context, 'Incoming', '接单')
                                    : copyFor(context, 'Orders', '订单'),
                                style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -0.6),
                              ),
                              if (skin.isSticker) ...[
                                const SizedBox(width: 7),
                                const HandDrawnSticker(
                                  glyph: StickerGlyph.menuNote,
                                  size: 25,
                                  angle: 0.06,
                                  showDieCutBadge: false,
                                ),
                              ],
                            ],
                          ),
                        ),
                        TactilePress(
                          semanticLabel: '多人饭局',
                          onTap: () async {
                            final ok = await requireCloudAccount(
                              context,
                              icon: CupertinoIcons.person_3_fill,
                              title: copyFor(context, 'Sign in for group gatherings', '登录后发起多人饭局'),
                              message: copyFor(
                                context,
                                'Sign in to host multi-person meal polls, assign potluck dishes, and sync with guests.',
                                '登录后即可发起多人饭局、分工带菜，与亲友实时同步。',
                              ),
                            );
                            if (!ok || !context.mounted) return;
                            await pushCupertino(context, const MealEventsScreen());
                            _load();
                          },
                          child: Container(
                            constraints: const BoxConstraints(minHeight: 38),
                            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
                            decoration: BoxDecoration(
                              color: skin.surfaceColor,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: skin.pillBorderColor,
                                width: skin.pillBorderWidth,
                              ),
                              boxShadow: skin.pillShadows,
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(CupertinoIcons.person_3_fill, size: 14, color: skin.secondaryInkColor),
                                const SizedBox(width: 5),
                                Text(
                                  '多人饭局',
                                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: skin.inkColor),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: CupertinoSlidingSegmentedControl<String>(
                      backgroundColor: skin.segmentedTrackColor,
                      thumbColor: skin.segmentedThumbColor,
                      groupValue: _segment,
                      children: {
                        'mine': Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            '我点的',
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: skin.inkColor),
                          ),
                        ),
                        'received': Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            pendingReceived > 0 ? '找我做的 · $pendingReceived' : '找我做的',
                            style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: skin.inkColor),
                          ),
                        ),
                      },
                      onValueChanged: (v) {
                        if (v != null) setState(() => _segment = v);
                      },
                    ),
                  ),
                ],
              ),
            ),

            if (_segment == 'received' && _myKitchens.length > 1)
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  children: [
                    _filterChip('全部厨房', 0),
                    ..._myKitchens.map((k) => _filterChip(k.name, k.id)),
                  ],
                ),
              ),

            Expanded(
              child: RefreshIndicator(
                color: skin.accentColor,
                onRefresh: () async {
                  await state.forceRefresh();
                  await _load();
                },
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 6, 20, 110),
                  children: [
                    if (_error != null)
                      InfoBanner(
                        message: _error!,
                        actionLabel: copyFor(context, 'Retry', '重试'),
                        onTap: _load,
                      ),

                    // Single-line compact unread notification strip (filtered by reminder preferences)
                    Builder(
                      builder: (_) {
                        final visibleNotices = _notices
                            .where(state.notificationPrefs.allowsNotification)
                            .toList();
                        if (visibleNotices.isEmpty) return const SizedBox.shrink();
                        return Column(
                          children: [
                            AppCard(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                              radius: 14,
                              onTap: () async {
                                final first = visibleNotices.first;
                                await state.backend.markNotificationsRead(ids: [first.id]);
                                await state.refreshBadges();
                                if (first.orderId != null && context.mounted) {
                                  await pushCupertino(context, OrderDetailScreen(orderId: first.orderId!));
                                }
                                _load();
                              },
                              child: Row(
                                children: [
                                  Container(
                                    width: 6,
                                    height: 6,
                                    decoration: BoxDecoration(color: skin.accentColor, shape: BoxShape.circle),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      visibleNotices.length > 1
                                          ? '${visibleNotices.first.title} 等 ${visibleNotices.length} 条新消息'
                                          : visibleNotices.first.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: skin.inkColor),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  TactilePress(
                                    semanticLabel: '全部已读',
                                    onTap: () async {
                                      await state.backend.markNotificationsRead(
                                        ids: visibleNotices.map((n) => n.id).toList(),
                                      );
                                      await state.refreshBadges();
                                      await _load();
                                    },
                                    child: Text(
                                      '全部已读',
                                      style: TextStyle(fontSize: 12.5, color: skin.secondaryInkColor),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 12),
                          ],
                        );
                      },
                    ),

                    // Restrained shortage alerts card
                    if (_segment == 'received' &&
                        _alerts.isNotEmpty &&
                        state.notificationPrefs.effectiveInventoryAlerts) ...[
                      AppCard(
                        color: AppColors.accentSoft,
                        border: Border.all(color: AppColors.accentBorder, width: 0.8),
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  '缺食材提醒 · ${_alerts.length}',
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.accent,
                                  ),
                                ),
                                const Spacer(),
                                GestureDetector(
                                  onTap: () async {
                                    await state.backend.markShortageAlertsRead(_alerts.map((a) => a.id).toList());
                                    await _load();
                                  },
                                  child: const Text(
                                    '知道了',
                                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: AppColors.accent),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            ..._alerts.map(
                              (a) => Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  '${a.dinerName} 想点「${a.dishName}」，缺 ${a.ingredientName}（需 ${a.needed}，剩 ${a.stock}）',
                                  style: const TextStyle(fontSize: 13, color: AppColors.textPrimary),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],

                    if (_loading)
                      const OrderCardSkeleton(count: 3)
                    else if (shownOrders.isEmpty)
                      EmptyStateView(
                        icon: CupertinoIcons.tray,
                        title: _segment == 'received' ? '还没有收到的订单' : '还没有点过菜',
                        subtitle: _segment == 'received' ? '分享厨房后，亲友就可以来点菜' : '去「逛厨房」看看有什么想吃的',
                        action: _segment == 'mine' && state.roleMode != AppRoleMode.chef
                            ? GhostPillButton(label: '去逛厨房', onPressed: () => state.setTab(0))
                            : null,
                      )
                    else ...[
                      if (active.isNotEmpty) ...[
                        SectionHeader(title: '进行中 · ${active.length}', padding: const EdgeInsets.only(bottom: 10)),
                        ...active.map(_buildOrderCard),
                      ],
                      if (history.isNotEmpty) ...[
                        SectionHeader(title: '历史点单 · ${history.length}', padding: const EdgeInsets.symmetric(vertical: 10)),
                        ...history.map(_buildOrderCard),
                      ],
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }

  Widget _filterChip(String label, int id) {
    final on = _filterKitchenId == id;
    return GestureDetector(
      onTap: () => setState(() => _filterKitchenId = id),
      child: Container(
        margin: const EdgeInsets.only(right: 8, bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: on ? AppColors.primary : AppColors.surfaceSoft,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w500,
            color: on ? Colors.white : AppColors.textSecondary,
          ),
        ),
      ),
    );
  }

  Widget _buildOrderCard(KitchenOrder order) {
    final state = AppStateScope.read(context);
    final busy = _busyOrderId == order.id;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        padding: const EdgeInsets.all(16),
        onTap: () async {
          await pushCupertino(context, OrderDetailScreen(orderId: order.id));
          _load();
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    _segment == 'received'
                        ? '${order.dinerName} 点的'
                        : (order.kitchenName.isEmpty ? '厨房' : order.kitchenName),
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700, letterSpacing: -0.2),
                  ),
                ),
                StatusPill(status: order.statusInfo),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              '${mealScheduleText(orderDate: order.orderDate, mealTimeType: order.mealTimeType, start: order.mealTimeStart, end: order.mealTimeEnd)} · ${order.items.length} 道菜 共 ${order.totalPortions} 份',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(),
            ),
            ...order.items.map(
              (item) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(item.dishName, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
                    ),
                    Text(
                      '×${item.quantity}',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
            if (order.note.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('备注：${order.note}', style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
            ],
            if (order.rejectReason.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text('回复：${order.rejectReason}', style: const TextStyle(fontSize: 12.5, color: AppColors.danger)),
            ],
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text(
                  '${formatMonthDay(order.createdAt)} ${formatTimeHm(order.createdAt)}',
                  style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                ),
                if (_segment == 'received' && order.status == 'pending') ...[
                  if (order.ackedAt == null) ...[
                    _orderBtn(
                      '已看',
                      busy: busy,
                      onTap: () => _runOrderAction(order.id, () => state.backend.ackOrder(order.id), '已标记已看'),
                    ),
                  ],
                  _orderBtn('做不了', danger: true, busy: busy, onTap: () => _rejectOrder(order)),
                  _orderBtn(
                    '开始做',
                    primary: true,
                    busy: busy,
                    onTap: () => _acceptOrder(order),
                  ),
                ],
                if (_segment == 'received' && order.status == 'accepted' &&
                    order.orderDate.compareTo(todayDateString()) > 0)
                  _orderBtn('取消预约', danger: true, busy: busy, onTap: () => _rejectOrder(order)),
                if (_segment == 'received' && order.status == 'accepted')
                  _orderBtn(
                    '已做好',
                    primary: true,
                    busy: busy,
                    onTap: () => _runOrderAction(
                      order.id,
                      () async {
                        await state.backend.finishOrder(order.id);
                        state.trackFunnelEvent('order_completed', properties: {'source': 'orders_list'});
                      },
                      '已标记做好',
                    ),
                  ),
                if (_segment == 'mine' && order.status == 'pending')
                  _orderBtn(
                    '撤销',
                    danger: true,
                    busy: busy,
                    onTap: () => _runOrderAction(order.id, () => state.backend.cancelOrder(order.id), '已撤销点单'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _orderBtn(
    String label, {
    bool primary = false,
    bool danger = false,
    bool busy = false,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: busy ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: primary ? AppColors.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: primary
              ? null
              : Border.all(color: danger ? AppColors.dangerBorder : AppColors.border, width: 0.9),
        ),
        child: Text(
          busy ? '…' : label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: primary
                ? Colors.white
                : danger
                    ? AppColors.danger
                    : AppColors.textPrimary,
          ),
        ),
      ),
    );
  }
}
