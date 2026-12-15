import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../utils/meal_time.dart';
import '../widgets/common_widgets.dart';

class WishPoolScreen extends StatefulWidget {
  final int kitchenId;
  final String kitchenName;
  final bool canManage;
  final List<Dish> existingDishes;

  const WishPoolScreen({
    super.key,
    required this.kitchenId,
    required this.kitchenName,
    this.canManage = false,
    this.existingDishes = const [],
  });

  @override
  State<WishPoolScreen> createState() => _WishPoolScreenState();
}

class _WishPoolScreenState extends State<WishPoolScreen> {
  List<DishWish> _wishes = [];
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
      final rows = await AppStateScope.read(context).backend.fetchKitchenWishes(widget.kitchenId);
      if (mounted) setState(() => _wishes = rows);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openCreateWishSheet() async {
    final state = AppStateScope.read(context);
    final dishCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    int? pickedDishId;
    bool saving = false;

    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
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
                  Text('向「${widget.kitchenName}」许个美食愿', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  const Text(
                    '可以点名菜单里已有菜品，也可以自定义一道你想吃的新菜，主厨看到后会暖心回复你。',
                    style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                  ),
                  if (widget.existingDishes.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: widget.existingDishes.take(8).map((d) {
                        final on = pickedDishId == d.id;
                        return GestureDetector(
                          onTap: () => setSheetState(() {
                            pickedDishId = on ? null : d.id;
                            dishCtrl.text = on ? '' : d.name;
                          }),
                          child: SmallTag(
                            label: d.name,
                            bg: on ? AppColors.accentSoft : AppColors.surfaceSoft,
                            fg: on ? AppColors.accent : AppColors.textPrimary,
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: dishCtrl,
                    onChanged: (_) => pickedDishId = null,
                    decoration: const InputDecoration(
                      labelText: '想吃的菜名',
                      hintText: '例如：手打虾滑汤、糖醋排骨',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: '顺便捎句话（选填）',
                      hintText: '例如：天冷了想喝热乎的，周末我可以带水果来～',
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 16),
                  PrimaryPillButton(
                    label: '投进许愿池',
                    icon: CupertinoIcons.sparkles,
                    loading: saving,
                    onPressed: () async {
                      if (dishCtrl.text.trim().isEmpty) {
                        showAppToast(ctx, '请先填一道想吃的菜名', isError: true);
                        return;
                      }
                      setSheetState(() => saving = true);
                      try {
                        await state.backend.createDishWish(
                          widget.kitchenId,
                          dishId: pickedDishId,
                          dishName: dishCtrl.text.trim(),
                          note: noteCtrl.text.trim(),
                          requesterName: state.dinerName.isNotEmpty
                              ? state.dinerName
                              : (state.currentUser?.displayName ?? '朋友'),
                        );
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        setSheetState(() => saving = false);
                        if (ctx.mounted) showAppToast(ctx, friendlyError(e), isError: true);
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
    if (created == true && mounted) {
      showAppToast(context, '许愿成功，已悄悄告诉主厨啦！');
      _load();
    }
  }

  Future<void> _openChefRespondSheet(DishWish wish) async {
    final replyCtrl = TextEditingController();
    String action = 'accept';
    bool convertToDish = wish.dishId == null;
    bool convertToReservation = false;
    bool saving = false;

    final done = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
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
                  Text('回复 ${wish.requesterName} 的许愿「${wish.dishName}」',
                      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: CupertinoSlidingSegmentedControl<String>(
                      backgroundColor: context.skin.segmentedTrackColor,
                      thumbColor: context.skin.segmentedThumbColor,
                      groupValue: action,
                      children: const {
                        'accept': Padding(
                          padding: EdgeInsets.symmetric(vertical: 6),
                          child: Text('答应安排', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        ),
                        'defer': Padding(
                          padding: EdgeInsets.symmetric(vertical: 6),
                          child: Text('改天再做', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        ),
                        'decline': Padding(
                          padding: EdgeInsets.symmetric(vertical: 6),
                          child: Text('这次婉拒', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                        ),
                      },
                      onValueChanged: (v) {
                        if (v != null) setSheetState(() => action = v);
                      },
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: replyCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: '给朋友留句话（选填）',
                      hintText: '例如：周末安排上，提前买好新鲜食材！',
                      isDense: true,
                    ),
                  ),
                  if (action == 'accept') ...[
                    if (wish.dishId == null)
                      SwitchListTile.adaptive(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('顺手建为菜单草稿（暂不公开）', style: TextStyle(fontSize: 14)),
                        value: convertToDish,
                        onChanged: (v) => setSheetState(() => convertToDish = v),
                      ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('直接转成一条未来预约单', style: TextStyle(fontSize: 14)),
                      value: convertToReservation,
                      onChanged: (v) => setSheetState(() => convertToReservation = v),
                    ),
                  ],
                  const SizedBox(height: 14),
                  PrimaryPillButton(
                    label: '发送回复',
                    loading: saving,
                    onPressed: () async {
                      setSheetState(() => saving = true);
                      try {
                        await AppStateScope.read(context).backend.respondDishWish(
                              wish.id,
                              action: action,
                              reply: replyCtrl.text.trim(),
                              convertToDish: action == 'accept' && convertToDish,
                              convertToReservation: action == 'accept' && convertToReservation,
                              orderDate: wish.preferredDate ??
                                  todayDateString(DateTime.now().add(const Duration(days: 1))),
                              mealTimeStart: '18:30',
                            );
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
                        setSheetState(() => saving = false);
                        if (ctx.mounted) showAppToast(ctx, friendlyError(e), isError: true);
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
    if (done == true && mounted) {
      AppStateScope.read(context).bumpDataVersion();
      showAppToast(context, '已暖心回复这条许愿');
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.kitchenName} · 许愿池'),
        actions: [
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            onPressed: _openCreateWishSheet,
            child: const Text(
              '去许愿',
              style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: AppColors.accent),
            ),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CupertinoActivityIndicator())
          : RefreshIndicator(
              color: AppColors.primary,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 44),
                children: [
                  if (_error != null) InfoBanner(message: _error!),
                  if (_wishes.isEmpty)
                    EmptyStateView(
                      icon: CupertinoIcons.sparkles,
                      title: '许愿池还是空的',
                      subtitle: '嘴馋哪道菜？丢个心愿进来，主厨看到就会为你安排～',
                      action: PrimaryPillButton(
                        label: '许下第一个心愿',
                        icon: CupertinoIcons.sparkles,
                        onPressed: _openCreateWishSheet,
                      ),
                    )
                  else
                    ..._wishes.map(_buildWishCard),
                ],
              ),
            ),
    );
  }

  Widget _buildWishCard(DishWish w) {
    final isAccepted = w.status == 'accepted' || w.status == 'fulfilled';
    final isPending = w.status == 'pending';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '想吃「${w.dishName}」',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                ),
                SmallTag(
                  label: w.statusLabel,
                  bg: isAccepted
                      ? AppColors.oliveSoft
                      : (isPending ? AppColors.amberSoft : AppColors.surfaceSoft),
                  fg: isAccepted
                      ? AppColors.olive
                      : (isPending ? AppColors.amber : AppColors.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              '${w.requesterName} 许愿${w.preferredDate != null ? ' · 期望 ${w.preferredDate}' : ''}',
              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
            if (w.note.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('“${w.note}”', style: const TextStyle(fontSize: 13.5, height: 1.4)),
            ],
            if (w.chefReply.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.oliveSoft,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '主厨回复：${w.chefReply}',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.olive, fontWeight: FontWeight.w500),
                ),
              ),
            ],
            if (widget.canManage && isPending) ...[
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  minimumSize: Size.zero,
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(999),
                  onPressed: () => _openChefRespondSheet(w),
                  child: const Text(
                    '回复许愿',
                    style: TextStyle(fontSize: 12.5, color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
