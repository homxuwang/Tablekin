import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../widgets/common_widgets.dart';
import '../widgets/onboarding_card.dart';
import '../widgets/sticker_art.dart';
import 'dish_detail_screen.dart';
import 'friends_social_screen.dart';
import 'join_kitchen_screen.dart';
import 'kitchen_form_screen.dart';
import 'meal_events_screen.dart';
import 'members_screen.dart';
import 'menu_screen.dart';
import 'order_detail_screen.dart';
import 'search_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  List<Kitchen> _visibleKitchens = [];
  Map<int, int> _dishCounts = {};
  Map<int, List<Dish>> _kitchenDishes = {};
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
    if (state.tabIndex == 0 && _lastDataVersion != state.dataVersion) {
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
      _loading = _visibleKitchens.isEmpty;
      _error = null;
    });
    try {
      final backend = state.backend;
      final (myKitchens, visitBundle) = await (
        backend.fetchMyKitchens(), backend.fetchVisitKitchens(),
      ).wait;
      final ownedIds = myKitchens.where((k) => k.isOwner).map((k) => k.id).toSet();
      final myIds = myKitchens.map((k) => k.id).toSet();

      late final List<Kitchen> displayList;
      if (AppConfig.enablePublicKitchens) {
        final allPublic = await backend.searchKitchens();
        final others = allPublic.where((k) => !ownedIds.contains(k.id)).toList();
        displayList = others.isNotEmpty ? others : allPublic;
      } else {
        final socialFirst = <Kitchen>[
          ...visitBundle.friendKitchens,
          ...visitBundle.joinedKitchens,
        ];
        displayList = socialFirst.isNotEmpty
            ? {for (final kitchen in socialFirst) kitchen.id: kitchen}.values.toList()
            : visitBundle.myKitchens;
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

      final dishMap = <int, List<Dish>>{};
      for (var start = 0; start < displayList.length; start += 4) {
        if (!mounted || version != _loadVersion) return;
        await Future.wait(displayList.skip(start).take(4).map((k) async {
          dishMap[k.id] = await backend.fetchDishes(k.id, publicOnly: !myIds.contains(k.id));
        }));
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

      if (!mounted || version != _loadVersion) return;
      setState(() {
        _allMyKitchens = myKitchens;
        _feedEvents = feed.where((e) => e.kind != 'rating').toList();
        _pendingInvitations = pendingInvs;
        _activeMealEvents = activeEvents;
        _totalMyOrdersCount = myOrders.length;
        _ownedKitchenIds = ownedIds;
        _visibleKitchens = displayList;
        _dishCounts = counts;
        _kitchenDishes = dishMap;
        _coverUrls = signed;
        _ongoingOrders = ongoing;
        _lastKitchen = last;
      });
    } catch (e) {
      if (mounted && version == _loadVersion) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted && version == _loadVersion) setState(() => _loading = false);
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
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final skin = context.skin;
    final hasLiveItems =
        _ongoingOrders.isNotEmpty || _activeMealEvents.isNotEmpty || _pendingInvitations.isNotEmpty;

    return Scaffold(
      body: SkinPaperBackground(
        child: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            color: skin.accentColor,
            onRefresh: () async {
              await _load();
              await state.refreshBadges();
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 112),
              children: [
                // 1. Clean, airy iOS editorial header (2 actions max so title breathes)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              '今天想吃点什么',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: skin.isSticker ? 26.5 : 27.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.8,
                                color: skin.inkColor,
                              ),
                            ),
                          ),
                          if (skin.isSticker) ...[
                            const SizedBox(width: 6),
                            const HandDrawnSticker(
                              glyph: StickerGlyph.riceBowl,
                              size: 28,
                              angle: 0.08,
                              showDieCutBadge: false,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Stack(
                      clipBehavior: Clip.none,
                      children: [
                        _headerActionButton(
                          icon: CupertinoIcons.person_2,
                          semanticLabel: '好友与请客',
                          isDark: isDark,
                          onTap: () async {
                            await pushCupertino(context, const FriendsSocialScreen());
                            _load();
                          },
                        ),
                        if (_pendingInvitations.isNotEmpty)
                          Positioned(
                            right: 2,
                            top: 2,
                            child: Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: skin.accentColor,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: skin.canvasColor,
                                  width: 1.8,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),

                const SizedBox(height: 16),

                // 2. Luminous floating search pill with tactile feedback
                TactilePress(
                  semanticLabel: '搜索菜品、标签或厨房',
                  onTap: () => pushCupertino(context, const SearchScreen()),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 46),
                    padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 12),
                    decoration: BoxDecoration(
                      color: skin.surfaceColor,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: skin.pillBorderColor,
                        width: skin.pillBorderWidth,
                      ),
                      boxShadow: skin.pillShadows,
                    ),
                    child: Row(
                      children: [
                        Icon(CupertinoIcons.search, size: 17, color: skin.mutedInkColor),
                        const SizedBox(width: 10),
                        Text(
                          '搜索菜品、标签或厨房',
                          key: const ValueKey('home.search'),
                          style: TextStyle(fontSize: 14.5, color: skin.mutedInkColor),
                        ),
                      ],
                    ),
                  ),
                ),

              const SizedBox(height: 12),

              // Keep repeat ordering ahead of discovery actions.
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  clipBehavior: Clip.none,
                  children: [
                    if (_lastKitchen != null) ...[
                      _quickPill(
                        icon: CupertinoIcons.clock,
                        label: '再点 · ${_lastKitchen!.name}',
                        isDark: isDark,
                        onTap: () => pushCupertino(context, MenuScreen(kitchenId: _lastKitchen!.id)),
                      ),
                      const SizedBox(width: 8),
                    ],
                    _quickPill(
                      icon: CupertinoIcons.person_3_fill,
                      label: '多人饭局',
                      showDot: _activeMealEvents.isNotEmpty,
                      isDark: isDark,
                      onTap: () async {
                        await pushCupertino(context, const MealEventsScreen());
                        _load();
                      },
                    ),
                    const SizedBox(width: 8),
                    _quickPill(
                      icon: CupertinoIcons.ticket,
                      label: '加入厨房',
                      isDark: isDark,
                      onTap: () async {
                        await pushCupertino(context, const JoinKitchenScreen());
                        if (mounted) _load();
                      },
                    ),
                    if (_pendingInvitations.isNotEmpty) const SizedBox(width: 8),
                    if (_pendingInvitations.isNotEmpty) _quickPill(
                      icon: CupertinoIcons.envelope_open,
                      label: '请客函',
                      showDot: _pendingInvitations.isNotEmpty,
                      isDark: isDark,
                      onTap: () async {
                        await pushCupertino(
                          context,
                          FriendsSocialScreen(
                            initialSegment: _pendingInvitations.isNotEmpty ? 1 : 0,
                          ),
                        );
                        _load();
                      },
                    ),

                  ],
                ),
              ),

              if (_error != null) ...[
                const SizedBox(height: 14),
                InfoBanner(message: _error!),
              ],

              // 4. Compact horizontal live status strip (unified monochrome + single accent dot)
              if (hasLiveItems) ...[
                const SectionHeader(
                  key: ValueKey('home.live'),
                  title: '餐桌动态',
                  padding: EdgeInsets.fromLTRB(2, 16, 2, 8),
                ),
                SizedBox(
                  height: 78,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    clipBehavior: Clip.none,
                    children: [
                      for (final o in _ongoingOrders)
                        _liveStripCard(
                          isDark: isDark,
                          urgent: true,
                          badgeText: o.statusInfo.text,
                          title: o.kitchenName.isEmpty ? '进行中的点单' : o.kitchenName,
                          subtitle: '${o.dishesSummary} · ${o.totalPortions}份',
                          onTap: () => pushCupertino(context, OrderDetailScreen(orderId: o.id)),
                        ),
                      for (final inv in _pendingInvitations)
                        _liveStripCard(
                          isDark: isDark,
                          urgent: true,
                          badgeText: '请客函',
                          title: '${inv.hostName} 邀请你吃饭',
                          subtitle: inv.title,
                          onTap: () async {
                            await pushCupertino(
                              context,
                              const FriendsSocialScreen(initialSegment: 1),
                            );
                            _load();
                          },
                        ),
                      for (final ev in _activeMealEvents)
                        _liveStripCard(
                          isDark: isDark,
                          urgent: false,
                          badgeText: ev.statusLabel,
                          title: ev.title,
                          subtitle:
                              '${ev.eventDate}${ev.eventTime.isNotEmpty ? ' ${ev.eventTime}' : ''} · ${ev.participantCount}人参与',
                          onTap: () async {
                            await pushCupertino(context, MealEventDetailScreen(eventId: ev.id));
                            _load();
                          },
                        ),
                    ],
                  ),
                ),
              ],

              // 5. Hero Section: Friend Kitchens (prominently visible on first viewport!)
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 22, 2, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        AppConfig.enablePublicKitchens ? '今天开饭的厨房'
                            : (_visibleKitchens.isNotEmpty && _visibleKitchens.every((k) => k.isOwner)
                                ? '我的厨房' : '亲友的厨房'),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                          color: skin.inkColor,
                        ),
                      ),
                    ),
                    if (_visibleKitchens.isNotEmpty)
                      Text(
                        '${_visibleKitchens.length} 家',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: skin.mutedInkColor,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                  ],
                ),
              ),

              if (_loading)
                const KitchenCardSkeleton(count: 2)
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
                        onPressed: () async {
                          await pushCupertino(context, const KitchenFormScreen());
                          if (mounted) _load();
                        },
                      ),
                    ],
                  ),
                )
              else
                ..._visibleKitchens.map((k) => _buildKitchenCard(context, state, k, isDark)),

              // 6. Skippable 4-step onboarding checklist (placed cleanly below kitchens so browsing leads)
              if (!_loading && !state.onboardingDismissed) ...[
                const SizedBox(height: 6),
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

              // 7. Quiet bounded acquaintance table feed (max 5 items, no infinite scroll)
              if (_feedEvents.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 24, 2, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          '熟人餐桌小动态',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                            color: skin.inkColor,
                          ),
                        ),
                      ),
                      TactilePress(
                        semanticLabel: '好友与请客',
                        onTap: () => pushCupertino(context, const FriendsSocialScreen()),
                        child: Text(
                          '好友与请客 ›',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: skin.accentColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                AppCard(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  radius: 18,
                  child: Column(
                    children: [
                      for (var i = 0; i < _feedEvents.take(5).length; i++) ...[
                        if (i > 0) const Divider(indent: 58),
                        Builder(
                          builder: (_) {
                            final ev = _feedEvents[i];
                            final icon = ev.kind == 'treat_invite'
                                ? CupertinoIcons.envelope_open
                                : (ev.kind == 'wish' ? CupertinoIcons.sparkles : CupertinoIcons.flame);
                            return ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                              leading: Container(
                                width: 34,
                                height: 34,
                                decoration: BoxDecoration(
                                  color: isDark ? AppColors.darkSurfaceSoft : AppColors.surfaceSoft,
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Icon(
                                  icon,
                                  size: 16,
                                  color: isDark ? const Color(0xFFD0D5DD) : AppColors.textPrimary,
                                ),
                              ),
                              title: Text(
                                ev.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                ev.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                              ),
                              trailing: const Icon(
                                CupertinoIcons.chevron_right,
                                size: 14,
                                color: AppColors.textMuted,
                              ),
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
      ),
    );
  }

  Widget _headerActionButton({
    required IconData icon,
    required bool isDark,
    required VoidCallback onTap,
    String? semanticLabel,
  }) {
    final skin = context.skin;
    return TactilePress(
      onTap: onTap,
      semanticLabel: semanticLabel,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: skin.surfaceColor,
              shape: BoxShape.circle,
              border: Border.all(
                color: skin.pillBorderColor,
                width: skin.pillBorderWidth,
              ),
              boxShadow: skin.pillShadows,
            ),
            child: Icon(
              icon,
              size: 18,
              color: skin.inkColor,
            ),
          ),
        ),
      ),
    );
  }

  Widget _quickPill({
    required IconData icon,
    required String label,
    required bool isDark,
    required VoidCallback onTap,
    bool showDot = false,
  }) {
    final skin = context.skin;
    final bg = skin.surfaceColor;
    final fg = skin.inkColor;
    final borderColor = skin.pillBorderColor;

    return TactilePress(
      onTap: onTap,
      semanticLabel: label,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: borderColor, width: skin.pillBorderWidth),
          boxShadow: skin.pillShadows,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: skin.secondaryInkColor),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: fg),
            ),
            if (showDot) ...[
              const SizedBox(width: 6),
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: skin.accentColor, shape: BoxShape.circle),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _liveStripCard({
    required bool isDark,
    required bool urgent,
    required String badgeText,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    final skin = context.skin;
    return Container(
      width: 248,
      margin: const EdgeInsets.only(right: 10),
      child: AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        radius: 16,
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                  decoration: BoxDecoration(
                    color: skin.surfaceSoftColor,
                    borderRadius: BorderRadius.circular(999),
                    border: skin.isSticker
                        ? Border.all(color: skin.pillBorderColor, width: 1.1)
                        : null,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 5.5,
                        height: 5.5,
                        decoration: BoxDecoration(
                          color: urgent ? skin.accentColor : skin.mutedInkColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4.5),
                      Text(
                        badgeText,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: skin.inkColor,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: skin.inkColor,
                    ),
                  ),
                ),
                Icon(CupertinoIcons.chevron_right, size: 13, color: skin.mutedInkColor),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12.5, color: skin.secondaryInkColor),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKitchenCard(BuildContext context, AppState state, Kitchen k, bool isDark) {
    final skin = context.skin;
    final count = _dishCounts[k.id] ?? 0;
    final coverUrl = k.coverPath != null ? _coverUrls[k.coverPath!] : null;
    final unseen = _unseenCount(state, k);
    final sigDishes = (_kitchenDishes[k.id] ?? const <Dish>[]).where((d) => d.isSignature).take(3).toList();

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: AppCard(
        padding: EdgeInsets.zero,
        radius: 20,
        onTap: () => pushCupertino(context, MenuScreen(kitchenId: k.id)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Stack(
              children: [
                KitchenCoverBanner(
                  imageUrl: coverUrl,
                  name: k.name,
                  height: 160,
                  accentBg: KitchenThemePreset.byId(k.themeId).accent,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(19.2)),
                ),
                Positioned(
                  left: 12,
                  top: 12,
                  child: OpenStatusBadge(status: k.openStatus, onDark: true),
                ),
                if (unseen > 0)
                  Positioned(
                    right: 12,
                    top: 12,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                      decoration: BoxDecoration(
                        color: skin.surfaceColor.withValues(alpha: 0.96),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: skin.isSticker ? skin.pillBorderColor : skin.cardBorderColor,
                          width: skin.isSticker ? 1.4 : 0.7,
                        ),
                        boxShadow: skin.isSticker
                            ? [
                                BoxShadow(
                                  color: skin.pillShadows.first.color,
                                  offset: const Offset(1.5, 1.5),
                                  blurRadius: 0,
                                ),
                              ]
                            : skin.pillShadows,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: skin.accentColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            '上新 $unseen',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: skin.inkColor,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          k.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 18.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                            color: skin.inkColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
                        decoration: BoxDecoration(
                          color: skin.surfaceSoftColor,
                          borderRadius: BorderRadius.circular(999),
                          border: skin.isSticker
                              ? Border.all(color: skin.pillBorderColor, width: 1.1)
                              : null,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              count > 0 ? '$count 道菜' : '逛菜单',
                              style: TextStyle(
                                fontSize: 12,
                                color: skin.isSticker
                                    ? skin.inkColor
                                    : skin.secondaryInkColor,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              CupertinoIcons.chevron_right,
                              size: 12,
                              color: skin.mutedInkColor,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (k.chefBio.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      '主厨 · ${k.chefBio}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: skin.inkColor,
                      ),
                    ),
                  ],
                  if (k.story.isNotEmpty || k.description.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      k.story.isNotEmpty ? k.story : k.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: skin.secondaryInkColor,
                        height: 1.5,
                      ),
                    ),
                  ],
                  if (sigDishes.isNotEmpty) ...[
                    if (!skin.isSticker) ...[
                      const SizedBox(height: 12),
                      Divider(height: 1, color: skin.cardBorderColor),
                      const SizedBox(height: 10),
                    ] else
                      const SizedBox(height: 11),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: sigDishes.map((d) => SignatureBadge(label: d.name)).toList(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
