import '../utils/language.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/auth_gate.dart';
import '../utils/error_messages.dart';
import '../widgets/coach_mark_overlay.dart';
import '../widgets/common_widgets.dart';
import '../widgets/share_card_sheet.dart';
import '../widgets/sticker_art.dart';
import 'join_kitchen_screen.dart';
import 'kitchen_form_screen.dart';
import 'manage_screen.dart';
import 'members_screen.dart';
import 'menu_screen.dart';
import 'quick_menu_screen.dart';

class ChefScreen extends StatefulWidget {
  const ChefScreen({super.key});

  @override
  State<ChefScreen> createState() => _ChefScreenState();
}

class _ChefScreenState extends State<ChefScreen> {
  List<Kitchen> _kitchens = [];
  Map<int, int> _dishCounts = {};
  Map<int, KitchenBadge> _badges = {};
  Map<String, String> _coverUrls = {};
  bool _loading = true;
  int? _uploadingKitchenId;
  String? _error;
  int _lastDataVersion = -1;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppStateScope.of(context);
    if (state.tabIndex == 1 && _lastDataVersion != state.dataVersion) {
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
      _loading = _kitchens.isEmpty;
      _error = null;
    });
    try {
      final backend = state.backend;
      final kitchens = (await backend.fetchMyKitchens()).where((k) => k.canManage).toList();
      final ids = kitchens.map((k) => k.id).toList();
      final managedIds = kitchens.where((k) => k.canManage).map((k) => k.id).toList();
      final counts = await backend.countPublicDishes(ids);
      final badges = await backend.fetchKitchenBadges(managedIds);

      final coverPaths = kitchens
          .map((k) => k.coverPath)
          .whereType<String>()
          .where((p) => p.isNotEmpty)
          .toList();
      final signed = coverPaths.isNotEmpty
          ? await backend.signImageUrls(coverPaths)
          : <String, String>{};

      if (!mounted || version != _loadVersion) return;
      int roleRank(Kitchen k) => k.isOwner ? 0 : (k.isChef ? 1 : 2);
      kitchens.sort((a, b) {
        final ra = roleRank(a);
        final rb = roleRank(b);
        if (ra != rb) return ra.compareTo(rb);
        return a.id.compareTo(b.id);
      });
      setState(() {
        _kitchens = kitchens;
        _dishCounts = counts;
        _badges = badges;
        _coverUrls = signed;
      });
    } catch (e) {
      if (mounted && version == _loadVersion) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted && version == _loadVersion) setState(() => _loading = false);
    }
  }

  Future<void> _quickChangeCover(Kitchen kitchen) async {
    if (_uploadingKitchenId != null) return;
    final picked = await pickKitchenCoverSheet(
      context,
      hasExisting: kitchen.coverPath != null && kitchen.coverPath!.isNotEmpty,
    );
    if (picked == null || !mounted) return;

    setState(() => _uploadingKitchenId = kitchen.id);
    try {
      final backend = AppStateScope.read(context).backend;
      if (picked.removed) {
        await backend.updateKitchen(
          kitchen.id,
          name: kitchen.name,
          description: kitchen.description,
          isPublic: kitchen.isPublic,
          clearCover: true,
        );
        if (mounted) showAppToast(context, '已移除厨房封面');
      } else if (picked.bytes != null) {
        final path = await backend.uploadKitchenCover(
          picked.bytes!,
          picked.filename ?? 'kitchen-cover.jpg',
        );
        await backend.updateKitchen(
          kitchen.id,
          name: kitchen.name,
          description: kitchen.description,
          isPublic: kitchen.isPublic,
          coverPath: path,
        );
        if (mounted) showAppToast(context, '厨房封面已更新');
      }
      await _load();
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _uploadingKitchenId = null);
    }
  }

  Future<void> _quickChangeStatus(Kitchen kitchen) async {
    final picked = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text('切换「${kitchen.name}」营业状态'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'open'),
            child: const Text('今日营业（随时欢迎来点菜）'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'reservation'),
            child: const Text('仅接受预约（提前约好时间做）'),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'closed'),
            child: const Text('暂时打烊（休息一下，仅浏览菜单）'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: Text(copyFor(context, 'Cancel', '取消')),
        ),
      ),
    );
    if (picked == null || picked == kitchen.openStatus || !mounted) return;
    try {
      await AppStateScope.read(context).backend.updateKitchenStatus(
            kitchen.id,
            openStatus: picked,
          );
      await _load();
      if (mounted) {
        final label = picked == 'closed' ? '暂时打烊' : (picked == 'reservation' ? '仅接受预约' : '今日营业');
        showAppToast(context, '已切换为「$label」');
      }
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _openShareCard(Kitchen kitchen) async {
    try {
      final backend = AppStateScope.read(context).backend;
      final cats = await backend.fetchCategories(kitchen.id, publicOnly: !kitchen.canManage);
      final dishes = await backend.fetchDishes(kitchen.id, publicOnly: !kitchen.canManage);
      KitchenInviteLink? guestInvite;
      if (kitchen.isOwner) {
        final links = await backend.fetchKitchenInvites(kitchen.id);
        guestInvite = links.where((l) => l.isActive && l.isGuestInvite).firstOrNull;
      }
      final imgPaths = <String>[
        if (kitchen.coverPath != null && kitchen.coverPath!.isNotEmpty) kitchen.coverPath!,
        ...dishes.map((d) => d.coverImage).whereType<String>(),
      ];
      final signed = imgPaths.isNotEmpty ? await backend.signImageUrls(imgPaths) : <String, String>{};
      if (!mounted) return;
      await showMenuShareCardSheet(
        context,
        kitchen: kitchen,
        categories: cats,
        dishes: dishes,
        signedUrls: signed,
        activeGuestInvite: guestInvite,
      );
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final managed = _kitchens.where((k) => k.canManage).toList();
    final todoKitchens = managed.where((k) {
      if (!k.canManage) return false;
      final b = _badges[k.id];
      return b != null && (b.pending > 0 || b.alerts > 0);
    }).toList();

    return Scaffold(
      body: SkinPaperBackground(
        child: SafeArea(
          bottom: false,
          child: RefreshIndicator(
            color: context.skin.inkColor,
            onRefresh: () async {
              await state.forceRefresh();
              await _load();
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 110),
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Text(
                            copyFor(context, 'Kitchen', '下厨'),
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.6,
                            ),
                          ),
                          if (context.skin.isSticker) ...[
                            const SizedBox(width: 7),
                            const HandDrawnSticker(
                              glyph: StickerGlyph.chefHat,
                              size: 26,
                              angle: -0.07,
                              showDieCutBadge: false,
                            ),
                          ],
                        ],
                      ),
                    ),
                  CircleIconButton(
                    icon: CupertinoIcons.question_circle,
                    semanticLabel: copyFor(context, 'Quick start guide', '新手开厨房指引'),
                    onTap: () => state.startCoachMark(CoachMarkTrack.chef),
                  ),
                  const SizedBox(width: 4),
                  CircleIconButton(
                    icon: CupertinoIcons.ticket,
                    semanticLabel: copyFor(context, 'Join with a code', '输入邀请码加入厨房'),
                    onTap: () async {
                      final ok = await requireCloudAccount(
                        context,
                        icon: CupertinoIcons.ticket,
                        title: copyFor(context, 'Sign in to join a kitchen', '登录后加入亲友厨房'),
                        message: copyFor(
                          context,
                          'Sign in to enter an invite code or link and sync with your family kitchen.',
                          '登录后即可凭邀请码加入亲友的厨房。',
                        ),
                      );
                      if (!ok || !context.mounted) return;
                      await pushCupertino(context, const JoinKitchenScreen());
                      _load();
                    },
                  ),
                  const SizedBox(width: 4),
                  KeyedSubtree(
                    key: CoachMarkAnchors.chefNewKitchen,
                    child: CircleIconButton(
                      icon: CupertinoIcons.plus,
                      active: true,
                      semanticLabel: copyFor(context, 'New kitchen', '新建厨房'),
                      onTap: () async {
                        final ok = await requireCloudAccount(
                          context,
                          icon: CupertinoIcons.flame,
                          title: copyFor(context, 'Sign in to create your kitchen', '登录后创建你的厨房'),
                          message: copyFor(
                            context,
                            'Try editing the sample kitchen as a guest, or sign in to create and sync your own kitchen in the cloud.',
                            '登录后即可创建自己的厨房，菜谱和照片都会安全保存，方便随时分享给亲友。',
                          ),
                        );
                        if (!ok || !context.mounted) return;
                        final created = await pushCupertino(context, const KitchenFormScreen());
                        if (created != null) _load();
                      },
                    ),
                  ),
                ],
              ),

              if (_error != null) ...[
                const SizedBox(height: 14),
                InfoBanner(
                  message: _error!,
                  actionLabel: copyFor(context, 'Retry', '重试'),
                  onTap: _load,
                ),
              ],

              if (todoKitchens.isNotEmpty) ...[
                Builder(
                  builder: (_) {
                    final skin = context.skin;
                    final totalPending = state.notificationPrefs.effectiveOrderUpdates
                        ? todoKitchens.fold<int>(0, (s, k) => s + (_badges[k.id]?.pending ?? 0))
                        : 0;
                    final totalAlerts = state.notificationPrefs.effectiveInventoryAlerts
                        ? todoKitchens.fold<int>(0, (s, k) => s + (_badges[k.id]?.alerts ?? 0))
                        : 0;
                    final parts = <String>[
                      if (totalPending > 0) '$totalPending 单待回复',
                      if (totalAlerts > 0) '$totalAlerts 条缺食材',
                    ];
                    if (parts.isEmpty) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: AppCard(
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        radius: 14,
                        onTap: state.openReceivedOrders,
                        child: Row(
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(color: skin.accentColor, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                '待处理 · ${parts.join(' · ')}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: skin.inkColor,
                                ),
                              ),
                            ),
                            Text(copyFor(context, 'View', '去查看'), style: TextStyle(fontSize: 12.5, color: skin.secondaryInkColor)),
                            const SizedBox(width: 2),
                            Icon(CupertinoIcons.chevron_right, size: 14, color: skin.mutedInkColor),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ],

              SectionHeader(
                title: copyFor(context, 'My kitchens', '我的厨房'),
                trailing: Text('${managed.length} 家', style: TextStyle(color: context.skin.mutedInkColor)),
              ),
              if (_loading)
                const KitchenCardSkeleton(count: 2)
              else if (managed.isEmpty)
                KeyedSubtree(
                  key: CoachMarkAnchors.chefKitchenArea,
                  child: EmptyStateView(
                    icon: CupertinoIcons.house,
                    title: copyFor(context, 'No kitchens yet', '还没有厨房'),
                    subtitle: copyFor(context, 'Start a menu and share it with friends.', '新建厨房后，就可以添加菜品并分享给亲友。'),
                    action: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        PrimaryPillButton(
                          label: copyFor(context, 'New kitchen', '新建厨房'),
                          onPressed: () async {
                            final created = await pushCupertino(context, const KitchenFormScreen());
                            if (created != null) _load();
                          },
                        ),
                        const SizedBox(height: 10),
                        GhostPillButton(
                          label: copyFor(context, 'How to open a kitchen', '先看看怎么开厨房'),
                          onPressed: () => state.startCoachMark(CoachMarkTrack.chef),
                        ),
                      ],
                    ),
                  ),
                )
              else
                ...() {
                  final ordered = [...todoKitchens, ...managed.where((k) => !todoKitchens.contains(k))];
                  return ordered.asMap().entries.map((entry) {
                  final isFirstCard = entry.key == 0;
                  final k = entry.value;
                  final count = _dishCounts[k.id] ?? 0;
                  final coverUrl = k.coverPath != null ? _coverUrls[k.coverPath!] : null;
                  final uploading = _uploadingKitchenId == k.id;
                  return Padding(
                    key: isFirstCard ? CoachMarkAnchors.chefKitchenArea : null,
                    padding: const EdgeInsets.only(bottom: 16),
                    child: AppCard(
                      padding: EdgeInsets.zero,
                      radius: 18,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Cover banner with 1-tap photo upload for owner
                          Stack(
                            children: [
                              GestureDetector(
                                onTap: () => pushCupertino(context, MenuScreen(kitchenId: k.id)),
                                child: KitchenCoverBanner(
                                  imageUrl: coverUrl,
                                  name: k.name,
                                  height: 146,
                                  accentBg: KitchenThemePreset.byId(k.themeId).headerBg,
                                  borderRadius: const BorderRadius.vertical(top: Radius.circular(17.5)),
                                ),
                              ),
                              Positioned(
                                left: 12,
                                top: 12,
                                child: GestureDetector(
                                  onTap: k.canManage ? () => _quickChangeStatus(k) : null,
                                  child: OpenStatusBadge(status: k.openStatus, onDark: true),
                                ),
                              ),
                              if (k.isOwner)
                                Positioned(
                                  right: 12,
                                  top: 12,
                                  child: GestureDetector(
                                    onTap: uploading ? null : () => _quickChangeCover(k),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                      decoration: BoxDecoration(
                                        color: Colors.white.withValues(alpha: 0.94),
                                        borderRadius: BorderRadius.circular(999),
                                        border: Border.all(color: AppColors.border, width: 0.6),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (uploading)
                                            const CupertinoActivityIndicator(radius: 7)
                                          else
                                            const Icon(CupertinoIcons.camera, color: AppColors.textPrimary, size: 13),
                                          const SizedBox(width: 5),
                                          Text(
                                            coverUrl != null ? copyFor(context, 'Change cover', '换封面') : copyFor(context, 'Upload cover', '上传封面'),
                                            style: const TextStyle(
                                              color: AppColors.textPrimary,
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  k.name,
                                  style: const TextStyle(
                                    fontSize: 17.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  '${k.roleText} · ${AppConfig.enablePublicKitchens ? k.scopeText : '亲友共享'} · $count 道可点',
                                  style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                                ),
                                if (count == 0 && k.canManage) ...[
                                  const SizedBox(height: 10),
                                  GestureDetector(
                                    onTap: () async {
                                      await pushCupertino(context, QuickMenuScreen(kitchenId: k.id));
                                      if (mounted) _load();
                                    },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                                      decoration: BoxDecoration(
                                        color: context.skin.accentSoftColor,
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            CupertinoIcons.square_list,
                                            size: 14,
                                            color: context.skin.accentColor,
                                          ),
                                          const SizedBox(width: 6),
                                          Text(
                                            copyFor(
                                              context,
                                              'Pick from common dishes →',
                                              '菜单还空着，从常见菜库批量加菜 →',
                                            ),
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w600,
                                              color: context.skin.accentColor,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const Divider(),
                          Padding(
                            key: isFirstCard ? CoachMarkAnchors.chefShareRow : null,
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: _actionTab(
                                    CupertinoIcons.book,
                                    copyFor(context, 'Menu', '菜单'),
                                    onTap: () => pushCupertino(context, MenuScreen(kitchenId: k.id)),
                                  ),
                                ),
                                if (k.canManage)
                                  Expanded(
                                    child: _actionTab(
                                      CupertinoIcons.slider_horizontal_3,
                                      '管理',
                                      onTap: () async {
                                        await pushCupertino(context, ManageScreen(kitchenId: k.id));
                                        _load();
                                      },
                                    ),
                                  ),
                                Expanded(
                                  child: _actionTab(
                                    CupertinoIcons.person_2,
                                    copyFor(context, 'People', '成员'),
                                    onTap: () async {
                                      await pushCupertino(context, MembersScreen(kitchenId: k.id));
                                      _load();
                                    },
                                  ),
                                ),
                                  Expanded(
                                    child: _actionTab(
                                      CupertinoIcons.share,
                                      copyFor(context, 'Share', '分享卡'),
                                      onTap: () => _openShareCard(k),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                });
                }(),
            ],
          ),
        ),
        ),
      ),
    );
  }

  Widget _actionTab(IconData icon, String label, {required VoidCallback onTap}) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 15, color: AppColors.textPrimary),
            const SizedBox(width: 5),
            Text(
              label,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w500,
                color: AppColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
