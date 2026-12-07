import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../utils/meal_time.dart';
import '../widgets/common_widgets.dart';
import '../widgets/onboarding_card.dart';
import 'dish_detail_screen.dart';
import 'friends_social_screen.dart';
import 'join_kitchen_screen.dart';
import 'kitchen_form_screen.dart';
import 'meal_events_screen.dart';
import 'members_screen.dart';
import 'menu_screen.dart';
import 'order_detail_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';
import 'stats_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Kitchen> _visibleKitchens = [];
  Map<int, int> _dishCounts = {};
  Map<int, List<Dish>> _kitchenDishes = {};
  Map<int, KitchenRatingSummary> _kitchenRatings = {};
  Set<int> _ownedKitchenIds = {};
  Map<String, String> _coverUrls = {};
  List<KitchenOrder> _ongoingOrders = [];
  List<Kitchen> _allMyKitchens = [];
  List<SocialFeedEvent> _feedEvents = [];
  List<TreatInvitation> _pendingInvitations = [];
  List<MealEvent> _activeMealEvents = [];
  int _totalMyOrdersCount = 0;
  Kitchen? _lastKitchen;

  bool _loading = true;
  String? _error;
  int _lastDataVersion = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppStateScope.of(context);
    if (_lastDataVersion != state.dataVersion) {
      _lastDataVersion = state.dataVersion;
      _load();
    }
  }

  Future<void> _load() async {
    final state = AppStateScope.read(context);
    if (!state.isSignedIn) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final backend = state.backend;
      final myKitchens = await backend.fetchMyKitchens();
      final visitBundle = await backend.fetchVisitKitchens();
      final ownedIds = myKitchens.where((k) => k.isOwner).map((k) => k.id).toSet();
      final myIds = myKitchens.map((k) => k.id).toSet();

      late final List<Kitchen> displayList;
      if (AppConfig.enablePublicKitchens) {
        final allPublic = await backend.searchKitchens();
        final others = allPublic.where((k) => !ownedIds.contains(k.id)).toList();
        displayList = others.isNotEmpty ? others : allPublic;
      } else {
        // Phase 5 串门首页：优先展示好友私房小馆，其次已加入厨房，兜底展示自己厨房
        final socialFirst = <Kitchen>[
          ...visitBundle.friendKitchens,
          ...visitBundle.joinedKitchens,
        ];
        displayList = socialFirst.isNotEmpty ? socialFirst : visitBundle.myKitchens;
      }

      List<SocialFeedEvent> feed = const [];
      List<TreatInvitation> pendingInvs = const [];
      List<MealEvent> activeEvents = const [];
      try {
        feed = await backend.fetchSocialFeed();
        final invs = await backend.fetchTreatInvitations();
        pendingInvs = invs.received.where((i) => i.status == 'sent').toList();
      } catch (_) {}
      try {
        final evs = await backend.fetchMealEvents();
        activeEvents = evs.where((e) => e.isOpenForVoting || e.isConfirmed).toList();
      } catch (_) {}

      final counts = await backend.countPublicDishes(displayList.map((k) => k.id).toList());
      final myOrders = await backend.fetchMyOrders();
      final ongoing = myOrders.where((o) => o.isOngoing).toList();
      final allStats = await backend.fetchAllKitchenStats();

      final dishMap = <int, List<Dish>>{};
      for (final k in displayList) {
        dishMap[k.id] = await backend.fetchDishes(k.id, publicOnly: !myIds.contains(k.id));
      }

      Kitchen? last;
      if (state.lastKitchenId != null) {
        last = await backend.fetchKitchen(state.lastKitchenId!);
      }

      final coverPaths = <String>[
        for (final k in displayList)
          if (k.coverPath != null && k.coverPath!.isNotEmpty) k.coverPath!,
        if (last?.coverPath != null && last!.coverPath!.isNotEmpty) last.coverPath!,
      ];
      final signed = coverPaths.isNotEmpty
          ? await backend.signImageUrls(coverPaths)
          : <String, String>{};

      if (!mounted) return;
      setState(() {
        _allMyKitchens = myKitchens;
        _feedEvents = feed;
        _pendingInvitations = pendingInvs;
        _activeMealEvents = activeEvents;
        _totalMyOrdersCount = myOrders.length;
        _ownedKitchenIds = ownedIds;
        _visibleKitchens = displayList;
        _dishCounts = counts;
        _kitchenDishes = dishMap;
        _kitchenRatings = {for (final s in allStats) s.kitchenId: s};
        _coverUrls = signed;
        _ongoingOrders = ongoing;
        _lastKitchen = last;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int _unseenCount(AppState state, Kitchen kitchen) {
    final dishes = _kitchenDishes[kitchen.id] ?? const <Dish>[];
    final isOwn = _ownedKitchenIds.contains(kitchen.id);
    return dishes.where((d) => state.isDishUnseen(d, isOwnKitchen: isOwn)).length;
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.primary,
          onRefresh: () async {
            await _load();
            await state.refreshBadges();
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 110),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const Expanded(
                    child: Text(
                      '今天想吃点什么',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.6,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CircleIconButton(
                    icon: CupertinoIcons.person_2,
                    onTap: () async {
                      await pushCupertino(context, const FriendsSocialScreen());
                      _load();
                    },
                  ),
                  const SizedBox(width: 8),
                  CircleIconButton(
                    icon: CupertinoIcons.chart_bar,
                    onTap: () => pushCupertino(context, const StatsScreen()),
                  ),
                  const SizedBox(width: 8),
                  CircleIconButton(
                    icon: CupertinoIcons.ticket,
                    onTap: () => pushCupertino(context, const JoinKitchenScreen()),
                  ),
                  const SizedBox(width: 8),
                  CircleIconButton(
                    icon: state.isCloud ? CupertinoIcons.cloud : CupertinoIcons.person,
                    onTap: () => pushCupertino(context, const SettingsScreen()),
                  ),
                ],
              ),

              const SizedBox(height: 16),

              // Borderless quiet search field
              GestureDetector(
                onTap: () => pushCupertino(context, const SearchScreen()),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Row(
                    children: [
                      Icon(CupertinoIcons.search, size: 16, color: AppColors.textMuted),
                      SizedBox(width: 8),
                      Text(
                        '搜索菜品、标签或厨房',
                        style: TextStyle(fontSize: 14, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
              ),

              if (_error != null) ...[
                const SizedBox(height: 14),
                InfoBanner(message: _error!),
              ],

              // Pending treat invitation warm banner
              if (_pendingInvitations.isNotEmpty) ...[
                const SizedBox(height: 14),
                AppCard(
                  color: AppColors.amberSoft,
                  border: Border.all(color: AppColors.amberBorder),
                  onTap: () async {
                    await pushCupertino(context, const FriendsSocialScreen(initialSegment: 1));
                    _load();
                  },
                  child: Row(
                    children: [
                      const Icon(CupertinoIcons.envelope_open_fill, size: 20, color: AppColors.amber),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '收到 ${_pendingInvitations.length} 张请客邀请函',
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${_pendingInvitations.first.hostName}：${_pendingInvitations.first.title}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      const Icon(CupertinoIcons.chevron_right, size: 15, color: AppColors.amber),
                    ],
                  ),
                ),
              ],

              // Group meal events banner / shortcut (Phase 6)
              const SizedBox(height: 14),
              if (_activeMealEvents.isNotEmpty)
                AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  onTap: () async {
                    await pushCupertino(context, MealEventDetailScreen(eventId: _activeMealEvents.first.id));
                    _load();
                  },
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: AppColors.accentSoft,
                          borderRadius: BorderRadius.circular(11),
                        ),
                        child: const Icon(CupertinoIcons.person_3_fill, size: 19, color: AppColors.accent),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  '多人饭局 · ${_activeMealEvents.first.statusLabel}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.accent,
                                  ),
                                ),
                                if (_activeMealEvents.length > 1) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    '共 ${_activeMealEvents.length} 场',
                                    style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                                  ),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _activeMealEvents.first.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${_activeMealEvents.first.eventDate}${_activeMealEvents.first.eventTime.isNotEmpty ? ' ${_activeMealEvents.first.eventTime}' : ''} · ${_activeMealEvents.first.participantCount} 人参与 · 邀请码 ${_activeMealEvents.first.code}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      GestureDetector(
                        onTap: () async {
                          await pushCupertino(context, const MealEventsScreen());
                          _load();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSoft,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            '全部',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              else
                AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  onTap: () async {
                    await pushCupertino(context, const MealEventsScreen());
                    _load();
                  },
                  child: const Row(
                    children: [
                      Icon(CupertinoIcons.person_3_fill, size: 18, color: AppColors.accent),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '多人饭局 · 一起选菜、投票与分工带菜',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                        ),
                      ),
                      Icon(CupertinoIcons.chevron_right, size: 15, color: AppColors.textMuted),
                    ],
                  ),
                ),

              // Subtle resume bar
              if (_lastKitchen != null) ...[
                const SizedBox(height: 16),
                AppCard(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  onTap: () => pushCupertino(context, MenuScreen(kitchenId: _lastKitchen!.id)),
                  child: Row(
                    children: [
                      KitchenAvatar(
                        initial: _lastKitchen!.initial,
                        imageUrl: _lastKitchen!.coverPath != null ? _coverUrls[_lastKitchen!.coverPath!] : null,
                        size: 38,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '上次点过',
                              style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                            ),
                            Text(
                              _lastKitchen!.name,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                      const Icon(CupertinoIcons.chevron_right, size: 16, color: AppColors.textMuted),
                    ],
                  ),
                ),
              ],

              // Skippable 4-step onboarding checklist for new bistro owners
              if (!_loading && !state.onboardingDismissed) ...[
                const SizedBox(height: 14),
                Builder(
                  builder: (context) {
                    final myOwned = _allMyKitchens.where((k) => k.isOwner).toList();
                    final hasOwnKitchen = myOwned.isNotEmpty;
                    final hasDish = _kitchenDishes.values.any((list) => list.isNotEmpty);
                    final hasFriend = _allMyKitchens.any((k) => !k.isOwner);
                    final hasOrder = _totalMyOrdersCount > 0;
                    return OnboardingGuideCard(
                      progress: OnboardingProgress(
                        hasOwnKitchen: hasOwnKitchen,
                        hasDish: hasDish,
                        hasFriend: hasFriend,
                        hasOrder: hasOrder,
                      ),
                      onCreateKitchen: () async {
                        final created = await pushCupertino(context, const KitchenFormScreen());
                        if (created != null) _load();
                      },
                      onAddDish: () => state.setTab(1),
                      onInviteFriend: () {
                        if (myOwned.isNotEmpty) {
                          pushCupertino(context, MembersScreen(kitchenId: myOwned.first.id));
                        } else {
                          pushCupertino(context, const JoinKitchenScreen());
                        }
                      },
                      onPlaceOrder: () {
                        if (_visibleKitchens.isNotEmpty) {
                          pushCupertino(context, MenuScreen(kitchenId: _visibleKitchens.first.id));
                        }
                      },
                      onDismiss: () => state.setOnboardingDismissed(true),
                    );
                  },
                ),
              ],

              // Ongoing orders
              if (_ongoingOrders.isNotEmpty) ...[
                const SectionHeader(title: '进行中的点单'),
                ..._ongoingOrders.map(
                  (o) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: AppCard(
                      padding: const EdgeInsets.all(15),
                      onTap: () => pushCupertino(context, OrderDetailScreen(orderId: o.id)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  o.kitchenName.isEmpty ? '厨房' : o.kitchenName,
                                  style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
                                ),
                              ),
                              StatusPill(status: o.statusInfo),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${o.dishesSummary} · 共 ${o.totalPortions} 份',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13.5, color: AppColors.textPrimary),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${mealScheduleText(orderDate: o.orderDate, mealTimeType: o.mealTimeType, start: o.mealTimeStart, end: o.mealTimeEnd)} · ${formatTimeHm(o.createdAt)} 点单',
                            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],

              SectionHeader(
                title: AppConfig.enablePublicKitchens ? '今天开饭的厨房' : '亲友的厨房',
              ),
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CupertinoActivityIndicator()),
                )
              else if (_visibleKitchens.isEmpty)
                EmptyStateView(
                  icon: CupertinoIcons.flame,
                  title: AppConfig.enablePublicKitchens ? '还没有公开的厨房' : '还没有加入亲友的厨房',
                  subtitle: '输入朋友发来的邀请码加入，或去「下厨」建一个自己的厨房。',
                  action: Column(
                    children: [
                      PrimaryPillButton(
                        label: '输入邀请码加入',
                        icon: CupertinoIcons.ticket,
                        onPressed: () async {
                          await pushCupertino(context, const JoinKitchenScreen());
                          _load();
                        },
                      ),
                      const SizedBox(height: 10),
                      GhostPillButton(
                        label: '新建我的厨房',
                        onPressed: () => state.setTab(1),
                      ),
                    ],
                  ),
                )
              else
                ..._visibleKitchens.map((k) {
                  final count = _dishCounts[k.id] ?? 0;
                  final coverUrl = k.coverPath != null ? _coverUrls[k.coverPath!] : null;
                  final unseen = _unseenCount(state, k);
                  final rating = _kitchenRatings[k.id];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: AppCard(
                      padding: EdgeInsets.zero,
                      radius: 18,
                      onTap: () => pushCupertino(context, MenuScreen(kitchenId: k.id)),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Stack(
                            children: [
                              KitchenCoverBanner(
                                imageUrl: coverUrl,
                                name: k.name,
                                height: 148,
                                accentBg: KitchenThemePreset.byId(k.themeId).headerBg,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(17.5)),
                              ),
                              Positioned(
                                left: 12,
                                top: 12,
                                child: OpenStatusBadge(status: k.openStatus, onDark: true),
                              ),
                            ],
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 15),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.center,
                                  children: [
                                    Flexible(
                                      child: Text(
                                        k.name,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 17.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: -0.3,
                                        ),
                                      ),
                                    ),
                                    if (unseen > 0) ...[
                                      const SizedBox(width: 7),
                                      const RedDotBadge(size: 7),
                                      const SizedBox(width: 4),
                                      Text(
                                        '上新 $unseen',
                                        style: const TextStyle(
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.danger,
                                        ),
                                      ),
                                    ],
                                    const Spacer(),
                                    if (rating != null && rating.ratingCount > 0) ...[
                                      const Icon(CupertinoIcons.star_fill, size: 11.5, color: AppColors.accent),
                                      const SizedBox(width: 3),
                                      Text(
                                        rating.avgText,
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                    ],
                                    Text(
                                      count > 0 ? '$count 道菜' : '还没添菜',
                                      style: const TextStyle(
                                        fontSize: 12.5,
                                        color: AppColors.textMuted,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    const Icon(CupertinoIcons.chevron_right, size: 14, color: AppColors.textMuted),
                                  ],
                                ),
                                if (k.chefBio.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    '主厨 · ${k.chefBio}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.accent,
                                    ),
                                  ),
                                ],
                                if (k.story.isNotEmpty || k.description.isNotEmpty) ...[
                                  const SizedBox(height: 5),
                                  Text(
                                    k.story.isNotEmpty ? k.story : k.description,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      color: AppColors.textSecondary,
                                      height: 1.45,
                                    ),
                                  ),
                                ],
                                if ((_kitchenDishes[k.id] ?? const <Dish>[]).any((d) => d.isSignature)) ...[
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: (_kitchenDishes[k.id] ?? const <Dish>[])
                                        .where((d) => d.isSignature)
                                        .take(3)
                                        .map((d) => SignatureBadge(label: d.name))
                                        .toList(),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                }),

              // Strictly bounded acquaintance table feed (max 5 items, no infinite scroll)
              if (_feedEvents.isNotEmpty) ...[
                SectionHeader(
                  title: '熟人餐桌小动态',
                  trailing: GestureDetector(
                    onTap: () => pushCupertino(context, const FriendsSocialScreen()),
                    child: const Text(
                      '好友与请客',
                      style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.accent),
                    ),
                  ),
                ),
                AppCard(
                  padding: EdgeInsets.zero,
                  child: Column(
                    children: [
                      for (var i = 0; i < _feedEvents.take(5).length; i++) ...[
                        if (i > 0) const Divider(indent: 50),
                        Builder(
                          builder: (_) {
                            final ev = _feedEvents[i];
                            final icon = ev.kind == 'treat_invite'
                                ? CupertinoIcons.envelope_open
                                : (ev.kind == 'wish' ? CupertinoIcons.sparkles : CupertinoIcons.flame);
                            return ListTile(
                              dense: true,
                              leading: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: AppColors.surfaceSoft,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(icon, size: 16, color: AppColors.accent),
                              ),
                              title: Text(
                                ev.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                ev.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                              ),
                              trailing: const Icon(CupertinoIcons.chevron_right, size: 14, color: AppColors.textMuted),
                              onTap: () {
                                if (ev.kind == 'treat_invite') {
                                  pushCupertino(context, const FriendsSocialScreen(initialSegment: 1));
                                } else if (ev.dishId != null) {
                                  pushCupertino(context, DishDetailScreen(dishId: ev.dishId!));
                                } else if (ev.kitchenId > 0) {
                                  pushCupertino(context, MenuScreen(kitchenId: ev.kitchenId));
                                }
                              },
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
