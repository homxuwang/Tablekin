import 'package:share_plus/share_plus.dart';
import '../widgets/rsvp_dialog.dart';
import '../utils/language.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../utils/meal_time.dart';
import '../widgets/common_widgets.dart';
import 'food_memories_screen.dart';
import 'prep_shopping_screen.dart';

String _eventStatus(BuildContext context, MealEvent event) {
  if (useChinese(context)) return event.statusLabel;
  return switch (event.status) {
    'confirmed' => 'Menu set',
    'voting' => 'Voting',
    'completed' => 'Finished',
    'cancelled' => 'Canceled',
    _ => 'Planning',
  };
}

class MealEventsScreen extends StatefulWidget {
  const MealEventsScreen({super.key});

  @override
  State<MealEventsScreen> createState() => _MealEventsScreenState();
}

class _MealEventsScreenState extends State<MealEventsScreen> {
  List<MealEvent> _events = [];
  List<Kitchen> _managedKitchens = [];
  FriendsBundle _friends = const FriendsBundle();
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
      final events = await backend.fetchMealEvents();
      final kitchens = await backend.fetchMyKitchens();
      FriendsBundle friends = const FriendsBundle();
      try {
        friends = await backend.fetchFriends();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _events = events;
        _managedKitchens = kitchens.where((k) => k.canManage).toList();
        _friends = friends;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _openJoinDialog() async {
    final codeCtrl = TextEditingController();
    final code = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(copyFor(context, 'Enter a gathering code', '输入饭局码加入')),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: CupertinoTextField(
            controller: codeCtrl,
            placeholder: copyFor(context, 'e.g. EVT2026A', '例如：EVT2026A'),
            textCapitalization: TextCapitalization.characters,
          ),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: Text(copyFor(context, 'Cancel', '取消'))),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, codeCtrl.text.trim()),
            child: Text(copyFor(context, 'Join gathering', '加入饭局')),
          ),
        ],
      ),
    );
    if (code == null || code.isEmpty || !mounted) return;
    try {
      final detail = await AppStateScope.read(context).backend.joinMealEventByCode(code);
      if (!mounted) return;
      showAppToast(context, copyFor(context, 'Joined ${detail.event.title}', '已加入「${detail.event.title}」'));
      await pushCupertino(context, MealEventDetailScreen(eventId: detail.event.id));
      _load();
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _openCreateEventSheet() async {
    if (_managedKitchens.isEmpty) {
      showAppToast(context, copyFor(context, 'Create a kitchen to host a gathering.', '先创建一个自己的小馆，就能发起多人饭局啦'), isError: true);
      return;
    }
    final backend = AppStateScope.read(context).backend;
    final kitchen = _managedKitchens.first;
    final dishes = await backend.fetchDishes(kitchen.id);
    if (!mounted) return;

    final titleCtrl = TextEditingController(text: copyFor(context, 'Weekend dinner', '周末好友围炉小聚'));
    final descCtrl = TextEditingController(text: copyFor(context, 'Vote for your favorites and pick something to bring.', '一起投票选想吃的菜，顺便认领酒水和甜品～'));
    final dateCtrl = TextEditingController(text: todayDateString(DateTime.now().add(const Duration(days: 3))));
    final timeCtrl = TextEditingController(text: '18:30');
    final locCtrl = TextEditingController(text: copyFor(context, 'My place', '我家餐桌'));
    final invitedFriends = <String>{};
    final seedDishIds = <int>{...dishes.take(3).map((d) => d.id)};

    final created = await showModalBottomSheet<MealEventDetail>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) {
        bool saving = false;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(copyFor(context, 'Host a gathering', '发起一场多人饭局'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 12),
                    TextField(
                      controller: titleCtrl,
                      decoration: InputDecoration(labelText: copyFor(context, 'Title', '饭局主题'), isDense: true),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: dateCtrl,
                            decoration: InputDecoration(labelText: copyFor(context, 'Date (YYYY-MM-DD)', '日期 (YYYY-MM-DD)'), isDense: true),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: timeCtrl,
                            decoration: InputDecoration(labelText: copyFor(context, 'Time', '时间'), isDense: true),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: locCtrl,
                      decoration: InputDecoration(labelText: copyFor(context, 'Location', '地点备注'), isDense: true),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: descCtrl,
                      maxLines: 2,
                      decoration: InputDecoration(labelText: copyFor(context, 'Details (optional)', '饭局说明（选填）'), isDense: true),
                    ),
                    if (_friends.friends.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(copyFor(context, 'Invite friends', '邀请好友加入'), style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _friends.friends.map((f) {
                          final on = invitedFriends.contains(f.friendUserId);
                          return GestureDetector(
                            onTap: () => setSheetState(() {
                              if (on) {
                                invitedFriends.remove(f.friendUserId);
                              } else {
                                invitedFriends.add(f.friendUserId);
                              }
                            }),
                            child: SmallTag(
                              label: on ? '✓ ${f.displayName}' : f.displayName,
                              bg: on ? AppColors.primary : AppColors.surfaceSoft,
                              fg: on ? Colors.white : AppColors.textPrimary,
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                    if (dishes.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(copyFor(context, 'Select dishes to vote on', '放几道候选菜让大家投票'), style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: dishes.take(10).map((d) {
                          final on = seedDishIds.contains(d.id);
                          return GestureDetector(
                            onTap: () => setSheetState(() {
                              if (on) {
                                seedDishIds.remove(d.id);
                              } else {
                                seedDishIds.add(d.id);
                              }
                            }),
                            child: SmallTag(
                              label: on ? '✓ ${d.name}' : d.name,
                              bg: on ? AppColors.accentSoft : AppColors.surfaceSoft,
                              fg: on ? AppColors.accent : AppColors.textSecondary,
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                    const SizedBox(height: 18),
                    PrimaryPillButton(
                      label: copyFor(context, 'Create and start voting', '创建饭局并开启投票'),
                      icon: CupertinoIcons.person_3_fill,
                      loading: saving,
                      onPressed: () async {
                        if (titleCtrl.text.trim().isEmpty) {
                          showAppToast(ctx, copyFor(context, 'Enter a title first', '请先填一个饭局主题'), isError: true);
                          return;
                        }
                        setSheetState(() => saving = true);
                        try {
                          final detail = await backend.createMealEvent(
                            kitchen.id,
                            title: titleCtrl.text.trim(),
                            description: descCtrl.text.trim(),
                            eventDate: dateCtrl.text.trim(),
                            eventTime: timeCtrl.text.trim(),
                            locationNote: locCtrl.text.trim(),
                            inviteFriendIds: invitedFriends.toList(),
                            initialDishIds: seedDishIds.toList(),
                          );
                          if (ctx.mounted) Navigator.pop(ctx, detail);
                        } catch (e) {
                          setSheetState(() => saving = false);
                          if (ctx.mounted) showAppToast(ctx, friendlyError(e), isError: true);
                        }
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (created != null && mounted) {
      showAppToast(context, copyFor(context, 'Share your code to invite friends.', '饭局已发起，快把饭局码发给好友一起选菜！'));
      await pushCupertino(context, MealEventDetailScreen(eventId: created.event.id));
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(copyFor(context, 'Gatherings', '多人饭局')),
        actions: [
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            onPressed: _openJoinDialog,
            child: Text(copyFor(context, 'Join', '加入'), style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
          ),
          CupertinoButton(
            padding: const EdgeInsets.only(right: 12),
            onPressed: _openCreateEventSheet,
            child: Text(
              copyFor(context, 'Host', '发起饭局'),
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
                  if (_events.isEmpty)
                    EmptyStateView(
                      icon: CupertinoIcons.person_3,
                      title: copyFor(context, 'No gatherings yet', '还没有多人饭局'),
                      subtitle: copyFor(context, 'Vote on dishes, decide who brings what and turn the final menu into a shopping list.', '组一桌好友饭局：大家一起投票选菜、分工带酒水小菜，主厨一键敲定菜单并自动汇总采购清单。'),
                      action: PrimaryPillButton(
                        label: copyFor(context, 'Host your first gathering', '发起第一场饭局'),
                        icon: CupertinoIcons.plus,
                        onPressed: _openCreateEventSheet,
                      ),
                    )
                  else
                    ..._events.map((ev) {
                      final active = ev.isOpenForVoting || ev.isConfirmed;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: AppCard(
                          onTap: () async {
                            await pushCupertino(context, MealEventDetailScreen(eventId: ev.id));
                            _load();
                          },
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      ev.title,
                                      style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
                                    ),
                                  ),
                                  SmallTag(
                                    label: _eventStatus(context, ev),
                                    bg: ev.isConfirmed
                                        ? AppColors.oliveSoft
                                        : (active ? AppColors.amberSoft : AppColors.surfaceSoft),
                                    fg: ev.isConfirmed
                                        ? AppColors.olive
                                        : (active ? AppColors.amber : AppColors.textMuted),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${ev.eventDate} ${ev.eventTime} · ${ev.kitchenName} · ${ev.participantCount} ${copyFor(context, "guests", "人参与")}',
                                style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                              ),
                              if (ev.description.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  ev.description,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13, color: AppColors.textPrimary),
                                ),
                              ],
                              const SizedBox(height: 8),
                              Row(
                                children: [
                                  SmallTag(label: copyFor(context, 'Code ${ev.code}', '饭局码 ${ev.code}')),
                                  const Spacer(),
                                  Text(copyFor(context, 'Details →', '进入饭局 →'), style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.accent)),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ),
    );
  }
}

class MealEventDetailScreen extends StatefulWidget {
  final int eventId;

  const MealEventDetailScreen({super.key, required this.eventId});

  @override
  State<MealEventDetailScreen> createState() => _MealEventDetailScreenState();
}

class _MealEventDetailScreenState extends State<MealEventDetailScreen> {
  MealEventDetail? _detail;
  List<Dish> _kitchenDishes = [];
  bool _loading = true;
  bool _busy = false;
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
      final detail = await backend.fetchMealEventDetail(widget.eventId);
      List<Dish> dishes = const [];
      try {
        dishes = await backend.fetchDishes(detail.event.kitchenId);
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _kitchenDishes = dishes;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleVote(MealCandidateDish cand) async {
    try {
      await AppStateScope.read(context).backend.toggleMealCandidateVote(widget.eventId, cand.id);
      await _load();
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _openAddCandidateSheet() async {
    final nameCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    int? pickedDishId;

    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(copyFor(context, 'Suggest a dish', '提名一道候选菜'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  if (_kitchenDishes.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _kitchenDishes.take(10).map((d) {
                        final on = pickedDishId == d.id;
                        return GestureDetector(
                          onTap: () => setSheetState(() {
                            pickedDishId = on ? null : d.id;
                            nameCtrl.text = on ? '' : d.name;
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
                    controller: nameCtrl,
                    onChanged: (_) => pickedDishId = null,
                    decoration: InputDecoration(labelText: copyFor(context, 'Dish name', '菜名'), hintText: copyFor(context, 'Pick a dish or type a name', '从上方选或输入想吃的菜'), isDense: true),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    decoration: InputDecoration(labelText: copyFor(context, 'Note (optional)', '推荐理由（选填）'), isDense: true),
                  ),
                  const SizedBox(height: 14),
                  PrimaryPillButton(
                    label: copyFor(context, 'Add to ballot', '加入投票池'),
                    onPressed: () async {
                      if (nameCtrl.text.trim().isEmpty) return;
                      try {
                        await AppStateScope.read(context).backend.addMealCandidate(
                              widget.eventId,
                              dishId: pickedDishId,
                              dishName: nameCtrl.text.trim(),
                              note: noteCtrl.text.trim(),
                            );
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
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
    if (added == true) _load();
  }

  Future<void> _openConfirmMenuSheet() async {
    final detail = _detail;
    if (detail == null) return;
    if (detail.candidates.isEmpty) {
      showAppToast(context, copyFor(context, 'Suggest at least one dish first.', '先至少提名一道候选菜再确认最终菜单'), isError: true);
      return;
    }

    final selected = {for (final c in detail.candidates) c.id: true};
    final portions = {for (final c in detail.candidates) c.id: 1};

    final confirmed = await showModalBottomSheet<MealEventDetail>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) {
        bool saving = false;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(copyFor(context, 'Choose dishes and portions', '主厨敲定最终菜单与份数'), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Text(
                      copyFor(context, 'Confirm to reserve ingredients and add missing items to the shopping list.', '确认后会为这顿饭预留食材，并把缺少的食材加入采购清单。'),
                      style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    ...detail.candidates.map((c) {
                      final isOn = selected[c.id] == true;
                      final qty = portions[c.id] ?? 1;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            GestureDetector(
                              onTap: () => setSheetState(() => selected[c.id] = !isOn),
                              child: Icon(
                                isOn ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
                                color: isOn ? AppColors.accent : AppColors.textMuted,
                                size: 22,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(c.dishName, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                                  Text(copyFor(context, 'Votes: ${c.voteCount}', '${c.voteCount} 票支持'), style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted)),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: const Icon(CupertinoIcons.minus_circle, size: 20),
                              onPressed: isOn && qty > 1
                                  ? () => setSheetState(() => portions[c.id] = qty - 1)
                                  : null,
                            ),
                            Text(copyFor(context, '×$qty', '$qty 份'), style: const TextStyle(fontWeight: FontWeight.w700)),
                            IconButton(
                              icon: const Icon(CupertinoIcons.plus_circle, size: 20),
                              onPressed: isOn && qty < 10
                                  ? () => setSheetState(() => portions[c.id] = qty + 1)
                                  : null,
                            ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 14),
                    PrimaryPillButton(
                      label: copyFor(context, 'Confirm menu', '确认最终菜单'),
                      icon: CupertinoIcons.checkmark_alt,
                      loading: saving,
                      onPressed: () async {
                        final chosen = detail.candidates
                            .where((c) => selected[c.id] == true)
                            .map(
                              (c) => MealMenuItem(
                                id: 0,
                                eventId: widget.eventId,
                                dishId: c.dishId,
                                dishName: c.dishName,
                                portions: portions[c.id] ?? 1,
                              ),
                            )
                            .toList();
                        if (chosen.isEmpty) {
                          showAppToast(ctx, copyFor(context, 'Keep at least one dish', '请至少保留一道菜'), isError: true);
                          return;
                        }
                        setSheetState(() => saving = true);
                        try {
                          final res = await AppStateScope.read(context)
                              .backend
                              .confirmMealEventMenu(widget.eventId, chosen);
                          if (ctx.mounted) Navigator.pop(ctx, res);
                        } catch (e) {
                          setSheetState(() => saving = false);
                          if (ctx.mounted) showAppToast(ctx, friendlyError(e), isError: true);
                        }
                      },
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (confirmed != null && mounted) {
      final tip = confirmed.shoppingAdded > 0
          ? '菜单已敲定！已预留 ${confirmed.reservedCount} 项库存，并将 ${confirmed.shoppingAdded} 项缺料加入采购清单'
          : '饭局最终菜单已敲定并通知所有参与者！';
      showAppToast(context, tip);
      await _load();
    }
  }

  Future<void> _openAddTaskSheet() async {
    final titleCtrl = TextEditingController();
    String kind = 'bring_dish';
    bool claimNow = true;

    final added = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : AppColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(copyFor(context, 'New task', '新增聚餐分工'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ('bring_dish', copyFor(context, 'Dish', '带一道菜')),
                      ('buy_ingredient', copyFor(context, 'Groceries', '帮忙买菜')),
                      ('bring_drink', copyFor(context, 'Drinks or fruit', '带酒水/水果')),
                      ('prep', copyFor(context, 'Prep', '帮厨打下手')),
                    ].map((pair) {
                      final on = kind == pair.$1;
                      return GestureDetector(
                        onTap: () => setSheetState(() => kind = pair.$1),
                        child: SmallTag(
                          label: pair.$2,
                          bg: on ? AppColors.primary : AppColors.surfaceSoft,
                          fg: on ? Colors.white : AppColors.textPrimary,
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleCtrl,
                    decoration: InputDecoration(
                      labelText: copyFor(context, 'Task', '分工内容'),
                      hintText: copyFor(context, 'e.g. Bring sparkling water', '例如：带一箱无糖气泡水、顺路买一把香菜'),
                      isDense: true,
                    ),
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(copyFor(context, 'I’ll do this', '由我来认领这项分工'), style: TextStyle(fontSize: 14)),
                    value: claimNow,
                    onChanged: (v) => setSheetState(() => claimNow = v),
                  ),
                  const SizedBox(height: 10),
                  PrimaryPillButton(
                    label: copyFor(context, 'Add task', '添加分工'),
                    onPressed: () async {
                      if (titleCtrl.text.trim().isEmpty) return;
                      try {
                        await AppStateScope.read(context).backend.addMealTask(
                              widget.eventId,
                              kind: kind,
                              title: titleCtrl.text.trim(),
                              claimImmediately: claimNow,
                            );
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      } catch (e) {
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
    if (added == true) _load();
  }

  Future<void> _respond(MealParticipant? me) async {
    final answer = await showDialog<(String, String)>(
      context: context, builder: (_) => RsvpDialog(participant: me),
    );
    if (!mounted || answer == null) return;
    setState(() => _busy = true);
    try {
      await AppStateScope.read(context).backend.updateMealEventRsvp(
        widget.eventId, rsvpStatus: answer.$1, dietaryNote: answer.$2,
      );
      if (mounted) await _load();
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _completeEvent() async {
    setState(() => _busy = true);
    try {
      await AppStateScope.read(context).backend.completeMealEvent(widget.eventId);
      await _load();
      if (mounted) showAppToast(context, '饭局圆满结束，预留库存已核销！');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancelEvent() async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(copyFor(context, 'Cancel gathering?', '取消这场饭局？')),
        content: Text(copyFor(context, 'Reserved ingredients will be released and guests notified.', '取消后会自动释放已预留的食材并通知参与好友。')),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: Text(copyFor(context, 'Keep gathering', '先不取消'))),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(copyFor(context, 'Cancel gathering', '确认取消')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await AppStateScope.read(context).backend.cancelMealEvent(widget.eventId);
      await _load();
      if (mounted) showAppToast(context, '饭局已取消，预留库存已释放');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = _detail;
    final myUid = AppStateScope.of(context).currentUser?.id;
    final going = detail?.participants.where((p) => p.rsvpStatus == 'going').length ?? 0;
    final maybe = detail?.participants.where((p) => p.rsvpStatus == 'maybe').length ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: Text(detail?.event.title ?? copyFor(context, 'Gatherings', '多人饭局')),
        actions: [
          if (detail != null && detail.canManage && !detail.event.isCompleted && !detail.event.isCancelled)
            Builder(builder: (anchor) => IconButton(
              tooltip: copyFor(context, 'Share invite', '分享饭局邀请'),
              icon: const Icon(CupertinoIcons.share),
              onPressed: () async {
                final e = detail.event;
                final box = anchor.findRenderObject() as RenderBox;
                final invite = copyFor(context,
                  'Join me for ${e.title}!\n${e.eventDate} · ${e.eventTime}\nOpen Tablekin → Gatherings → Join. Code: ${e.code}',
                  '邀请你来「${e.title}」！\n${e.eventDate} · ${e.eventTime}\n打开一桌人 → 多人饭局 → 加入，输入饭局码 ${e.code}');
                try {
                  await SharePlus.instance.share(ShareParams(
                    text: invite, sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
                  ));
                } catch (_) {
                  if (context.mounted) showAppToast(context, copyFor(context, 'Copy the invite code instead.', '请复制饭局码分享。'), isError: true);
                }
              },
            )),
          if (detail != null && detail.canManage)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              onPressed: () => pushCupertino(
                context,
                PrepShoppingScreen(kitchenId: detail.event.kitchenId, initialSegment: 1),
              ),
              child: Text(copyFor(context, 'Groceries', '采购单'), style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.accent)),
            ),
        ],
      ),
      body: _loading
          ? const Center(child: CupertinoActivityIndicator())
          : detail == null
              ? Center(child: InfoBanner(message: _error ?? copyFor(context, 'Gathering unavailable', '无法查看该饭局')))
              : RefreshIndicator(
                  color: AppColors.primary,
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 48),
                    children: [
                      // Hero card
                      AppCard(
                        color: AppColors.amberSoft,
                        border: Border.all(color: AppColors.amberBorder),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                SmallTag(
                                  label: _eventStatus(context, detail.event),
                                  bg: AppColors.primary,
                                  fg: Colors.white,
                                ),
                                const Spacer(),
                                GestureDetector(
                                  onTap: () {
                                    Clipboard.setData(ClipboardData(text: detail.event.code));
                                    showAppToast(context, copyFor(context, 'Code copied. Send it to your guests.', '饭局码 ${detail.event.code} 已复制，发给好友即可加入'));
                                  },
                                  child: SmallTag(
                                    label: copyFor(context, 'Copy ${detail.event.code}', '饭局码 ${detail.event.code} · 复制'),
                                    bg: AppColors.surface,
                                    fg: AppColors.primary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              detail.event.title,
                              style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: AppColors.primary),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${detail.event.eventDate} ${detail.event.eventTime} · ${detail.event.kitchenName}${detail.event.locationNote.isNotEmpty ? ' · ${detail.event.locationNote}' : ''}',
                              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                            ),
                            if (detail.event.description.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text(detail.event.description, style: const TextStyle(fontSize: 13.5, height: 1.4)),
                            ],
                          ],
                        ),
                      ),

                      // Participants & RSVP
                      SectionHeader(title: copyFor(context, 'Going · $going   Maybe · $maybe', '参加 $going 人 · 待定 $maybe 人')),
                      if (!detail.event.isCancelled && !detail.event.isCompleted)
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () => _respond(detail.participants.where((p) => p.userId == myUid).firstOrNull),
                          icon: const Icon(Icons.event_available),
                          label: Text(copyFor(context, 'RSVP & dietary notes', '回复邀请和填写忌口')),
                        ),
                      AppCard(
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: detail.participants.map((p) {
                            return SmallTag(
                              label: '${p.displayName} · ${responseLabel(context, p.rsvpStatus)}',
                              bg: p.rsvpStatus == 'going' ? AppColors.oliveSoft : AppColors.surfaceSoft,
                              fg: p.rsvpStatus == 'going' ? AppColors.olive : AppColors.textSecondary,
                            );
                          }).toList(),
                        ),
                      ),

                      for (final p in detail.participants)
                        if (p.dietaryNote.isNotEmpty && (p.userId == myUid || detail.event.hostId == myUid))
                          ListTile(
                            leading: const Icon(Icons.restaurant_menu),
                            title: Text(p.displayName),
                            subtitle: Text(p.dietaryNote),
                          ),

                      // Voting or Final Confirmed Menu
                      if (detail.event.isOpenForVoting) ...[
                        SectionHeader(
                          title: copyFor(context, 'Voting · ${detail.candidates.length}', '共同选菜与投票 · ${detail.candidates.length} 道'),
                          trailing: GestureDetector(
                            onTap: _openAddCandidateSheet,
                            child: Text(
                              copyFor(context, '+ Suggest', '+ 提名想吃的菜'),
                              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.accent),
                            ),
                          ),
                        ),
                        if (detail.candidates.isEmpty)
                          AppCard(
                            child: Text(copyFor(context, 'Suggest the first dish to get started.', '还没有候选菜，点右上角提名第一道吧！'), style: TextStyle(color: AppColors.textMuted)),
                          )
                        else
                          ...detail.candidates.map(
                            (c) => Padding(
                              padding: const EdgeInsets.only(bottom: 8),
                              child: AppCard(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(c.dishName, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${c.suggestedByName} 提名${c.note.isNotEmpty ? ' · ${c.note}' : ''}',
                                            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                          ),
                                        ],
                                      ),
                                    ),
                                    GestureDetector(
                                      onTap: () => _toggleVote(c),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                                        decoration: BoxDecoration(
                                          color: c.myVoted ? AppColors.accent : AppColors.surfaceSoft,
                                          borderRadius: BorderRadius.circular(999),
                                        ),
                                        child: Text(
                                          '🥢 ${c.voteCount}',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                            color: c.myVoted ? Colors.white : AppColors.textPrimary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        if (detail.canManage) ...[
                          const SizedBox(height: 10),
                          PrimaryPillButton(
                            label: copyFor(context, 'Choose dishes and portions', '主厨敲定最终菜单与份数'),
                            icon: CupertinoIcons.checkmark_seal_fill,
                            onPressed: _openConfirmMenuSheet,
                          ),
                        ],
                      ] else ...[
                        SectionHeader(title: copyFor(context, 'Final menu · ${detail.menuItems.length}', '最终敲定菜单 · ${detail.menuItems.length} 道')),
                        AppCard(
                          padding: EdgeInsets.zero,
                          child: Column(
                            children: [
                              for (var i = 0; i < detail.menuItems.length; i++) ...[
                                if (i > 0) const Divider(indent: 16),
                                ListTile(
                                  title: Text(
                                    detail.menuItems[i].dishName,
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  subtitle: detail.menuItems[i].assignedToName.isNotEmpty
                                      ? Text('负责：${detail.menuItems[i].assignedToName}')
                                      : null,
                                  trailing: SmallTag(
                                    label: '×${detail.menuItems[i].portions} 份',
                                    bg: AppColors.primaryLight,
                                    fg: AppColors.primary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],

                      // Collaborative Potluck Tasks
                      SectionHeader(
                        title: copyFor(context, 'Tasks · ${detail.tasks.length}', '聚餐分工带菜 · ${detail.tasks.length} 项'),
                        trailing: !detail.event.isCancelled && !detail.event.isCompleted
                            ? GestureDetector(
                                onTap: _openAddTaskSheet,
                                child: Text(
                                  copyFor(context, '+ Add', '+ 新增分工'),
                                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.accent),
                                ),
                              )
                            : null,
                      ),
                      if (detail.tasks.isEmpty)
                        AppCard(
                          child: Text(copyFor(context, 'Who can bring drinks, dessert or groceries?', '暂无分工，可以添加谁带饮料、谁带甜品或帮忙买菜。'), style: TextStyle(color: AppColors.textMuted)),
                        )
                      else
                        AppCard(
                          padding: EdgeInsets.zero,
                          child: Column(
                            children: [
                              for (var i = 0; i < detail.tasks.length; i++) ...[
                                if (i > 0) const Divider(indent: 16),
                                Builder(
                                  builder: (_) {
                                    final t = detail.tasks[i];
                                    final isMine = t.assigneeId == myUid;
                                    return ListTile(
                                      leading: GestureDetector(
                                        onTap: () async {
                                          await AppStateScope.read(context)
                                              .backend
                                              .toggleMealTaskDone(widget.eventId, t.id);
                                          _load();
                                        },
                                        child: Icon(
                                          t.status == 'done'
                                              ? CupertinoIcons.checkmark_circle_fill
                                              : CupertinoIcons.circle,
                                          color: t.status == 'done' ? AppColors.olive : AppColors.textMuted,
                                        ),
                                      ),
                                      title: Text(
                                        t.title,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          decoration: t.status == 'done' ? TextDecoration.lineThrough : null,
                                        ),
                                      ),
                                      subtitle: Text(
                                        '${t.kindLabel} · ${t.assigneeName.isNotEmpty ? '${t.assigneeName} 已认领' : '待认领'}',
                                        style: const TextStyle(fontSize: 12),
                                      ),
                                      trailing: t.status == 'open'
                                          ? CupertinoButton(
                                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                              minimumSize: Size.zero,
                                              color: AppColors.accent,
                                              borderRadius: BorderRadius.circular(999),
                                              onPressed: () async {
                                                await AppStateScope.read(context)
                                                    .backend
                                                    .claimMealTask(widget.eventId, t.id);
                                                _load();
                                              },
                                              child: Text(copyFor(context, 'Claim', '我来带'), style: TextStyle(fontSize: 12, color: Colors.white)),
                                            )
                                          : (isMine && t.status == 'claimed'
                                              ? CupertinoButton(
                                                  padding: EdgeInsets.zero,
                                                  minimumSize: Size.zero,
                                                  onPressed: () async {
                                                    await AppStateScope.read(context)
                                                        .backend
                                                        .claimMealTask(widget.eventId, t.id, unclaim: true);
                                                    _load();
                                                  },
                                                  child: Text(copyFor(context, 'Release', '退回'), style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                                                )
                                              : null),
                                    );
                                  },
                                ),
                              ],
                            ],
                          ),
                        ),

                      if (detail.canManage && detail.event.isConfirmed) ...[
                        const SizedBox(height: 20),
                        PrimaryPillButton(
                          label: copyFor(context, 'Finish and use reserved ingredients', '饭局圆满结束（核销预留库存）'),
                          icon: CupertinoIcons.checkmark_circle_fill,
                          loading: _busy,
                          onPressed: _completeEvent,
                        ),
                        const SizedBox(height: 10),
                        GhostPillButton(
                          label: copyFor(context, 'Cancel and release reservations', '取消饭局并释放预留'),
                          danger: true,
                          onPressed: _busy ? null : _cancelEvent,
                        ),
                      ],
                      if (detail.event.isConfirmed || detail.event.isCompleted) ...[
                        const SizedBox(height: 10),
                        GhostPillButton(
                          label: copyFor(context, 'Create a shared memory', '沉淀为美食回忆（支持同桌传图留言）'),
                          icon: CupertinoIcons.book_fill,
                          onPressed: () => showCaptureMemorySheet(
                            context,
                            mealEventId: detail.event.id,
                            defaultTitle: detail.event.title,
                            defaultMood: '欢聚',
                            defaultStory: detail.event.description,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
    );
  }
}
