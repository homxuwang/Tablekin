import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/error_messages.dart';
import '../utils/meal_time.dart';
import '../widgets/common_widgets.dart';
import 'dish_detail_screen.dart';
import 'menu_screen.dart';

class FriendsSocialScreen extends StatefulWidget {
  final int initialSegment; // 0 = friends, 1 = treat invitations, 2 = favorites

  const FriendsSocialScreen({super.key, this.initialSegment = 0});

  @override
  State<FriendsSocialScreen> createState() => _FriendsSocialScreenState();
}

class _FriendsSocialScreenState extends State<FriendsSocialScreen> {
  late int _segment;
  FriendsBundle _friends = const FriendsBundle();
  TreatInvitationsBundle _invitations = const TreatInvitationsBundle();
  List<Dish> _favorites = [];
  List<Kitchen> _myManagedKitchens = [];

  final _codeCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();

  bool _loading = true;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _segment = widget.initialSegment.clamp(0, 2);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final backend = AppStateScope.read(context).backend;
      final friends = await backend.fetchFriends();
      final invs = await backend.fetchTreatInvitations();
      final favs = await backend.fetchFavoriteDishes();
      final myKitchens = await backend.fetchMyKitchens();
      if (!mounted) return;
      setState(() {
        _friends = friends;
        _invitations = invs;
        _favorites = favs;
        _myManagedKitchens = myKitchens.where((k) => k.canManage).toList();
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _sendFriendRequest() async {
    final code = _codeCtrl.text.trim();
    if (code.isEmpty) {
      showAppToast(context, '请先输入好友的好友码', isError: true);
      return;
    }
    setState(() => _submitting = true);
    try {
      await AppStateScope.read(context).backend.sendFriendRequest(code, note: _noteCtrl.text.trim());
      _codeCtrl.clear();
      _noteCtrl.clear();
      await _load();
      if (mounted) showAppToast(context, '已发送好友申请，等对方通过就可以互相串门啦');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _respondFriend(FriendRecord req, bool accept) async {
    try {
      await AppStateScope.read(context).backend.respondFriendRequest(req.id, accept: accept);
      if (!mounted) return;
      AppStateScope.read(context).bumpDataVersion();
      await _load();
      if (mounted) showAppToast(context, accept ? '已通过 ${req.displayName} 的好友申请' : '已忽略申请');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _showFriendActions(FriendRecord friend) async {
    final action = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(friend.displayName),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 'report'),
            child: const Text('举报异常行为'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, 'block'),
            child: const Text('屏蔽对方（互不可见厨房与动态）'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, 'remove'),
            child: const Text('删除好友'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
      ),
    );
    if (action == null || !mounted) return;
    final state = AppStateScope.read(context);
    try {
      if (action == 'remove') {
        await state.backend.removeFriend(friend.id);
        state.bumpDataVersion();
        await _load();
        if (mounted) showAppToast(context, '已删除好友 ${friend.displayName}');
      } else if (action == 'block') {
        await state.backend.blockUser(friend.friendUserId);
        state.bumpDataVersion();
        await _load();
        if (mounted) showAppToast(context, '已屏蔽 ${friend.displayName}，双方已互不可见');
      } else if (action == 'report') {
        await _openReportDialog(friend);
      }
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _openReportDialog(FriendRecord friend) async {
    final detailCtrl = TextEditingController();
    final reason = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text('举报 ${friend.displayName}'),
        content: Padding(
          padding: const EdgeInsets.only(top: 10),
          child: CupertinoTextField(
            controller: detailCtrl,
            placeholder: '请简述遇到的问题（选填）',
          ),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, '骚扰或不当内容'),
            child: const Text('提交举报'),
          ),
        ],
      ),
    );
    if (reason == null || !mounted) return;
    try {
      await AppStateScope.read(context).backend.reportUser(
            targetUserId: friend.friendUserId,
            reason: reason,
            detail: detailCtrl.text.trim(),
          );
      if (mounted) showAppToast(context, '举报已提交，感谢你的反馈');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _openCreateInvitationSheet() async {
    if (_myManagedKitchens.isEmpty) {
      showAppToast(context, '先创建一个自己的小馆，就能发请客邀请函啦', isError: true);
      return;
    }
    final backend = AppStateScope.read(context).backend;
    Kitchen selectedKitchen = _myManagedKitchens.first;
    List<Dish> kitchenDishes = await backend.fetchDishes(selectedKitchen.id);
    if (!mounted) return;

    FriendRecord? selectedFriend = _friends.friends.firstOrNull;
    final titleCtrl = TextEditingController(text: '周末来我家吃饭，留好一双筷子！');
    final msgCtrl = TextEditingController(text: '带好胃口就行，提前看看想吃哪几道～');
    final dateCtrl = TextEditingController(
      text: todayDateString(DateTime.now().add(const Duration(days: 2))),
    );
    final timeCtrl = TextEditingController(text: '19:00');
    final selectedDishIds = <int>{...kitchenDishes.take(2).map((d) => d.id)};

    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark ? AppColors.darkSurface : AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (ctx) {
        bool saving = false;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                16,
                20,
                MediaQuery.of(ctx).viewInsets.bottom + 24,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('发一张请客邀请函', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 12),
                    if (_friends.friends.isNotEmpty) ...[
                      const Text('邀请好友', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: _friends.friends.map((f) {
                          final active = selectedFriend?.friendUserId == f.friendUserId;
                          return GestureDetector(
                            onTap: () => setSheetState(() => selectedFriend = f),
                            child: SmallTag(
                              label: f.displayName,
                              bg: active ? AppColors.primary : AppColors.surfaceSoft,
                              fg: active ? Colors.white : AppColors.textPrimary,
                            ),
                          );
                        }).toList(),
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: titleCtrl,
                      decoration: const InputDecoration(labelText: '邀请函标题', isDense: true),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: dateCtrl,
                            decoration: const InputDecoration(labelText: '日期 (YYYY-MM-DD)', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: timeCtrl,
                            decoration: const InputDecoration(labelText: '时间 (如 19:00)', isDense: true),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: msgCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(labelText: '给朋友的一句话', isDense: true),
                    ),
                    if (kitchenDishes.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      const Text('推荐菜单（可选）', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: kitchenDishes.take(10).map((d) {
                          final on = selectedDishIds.contains(d.id);
                          return GestureDetector(
                            onTap: () => setSheetState(() {
                              if (on) {
                                selectedDishIds.remove(d.id);
                              } else {
                                selectedDishIds.add(d.id);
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
                      label: '发出邀请函',
                      icon: CupertinoIcons.paperplane_fill,
                      loading: saving,
                      onPressed: () async {
                        setSheetState(() => saving = true);
                        try {
                          await backend.createTreatInvitation(
                            selectedKitchen.id,
                            inviteeId: selectedFriend?.friendUserId,
                            inviteeName: selectedFriend?.displayName ?? '好朋友',
                            title: titleCtrl.text.trim(),
                            message: msgCtrl.text.trim(),
                            mealDate: dateCtrl.text.trim(),
                            mealTime: timeCtrl.text.trim(),
                            recommendedDishIds: selectedDishIds.toList(),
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
              ),
            );
          },
        );
      },
    );

    if (created == true && mounted) {
      showAppToast(context, '请客邀请函已发出！');
      _load();
    }
  }

  Future<void> _rsvp(TreatInvitation inv, String status) async {
    try {
      await AppStateScope.read(context).backend.rsvpTreatInvitation(
            inv.id,
            status: status,
            note: status == 'accepted' ? '太期待了，一定准时赴约！' : '这次刚好有事，改天再约～',
          );
      if (!mounted) return;
      AppStateScope.read(context).bumpDataVersion();
      await _load();
      if (mounted) {
        showAppToast(context, status == 'accepted' ? '已回复赴约，去看看小馆菜单吧！' : '已礼貌告知对方');
      }
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final pendingInvCount = _invitations.received.where((i) => i.status == 'sent').length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('好友与请客'),
        actions: [
          if (_segment == 1)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              onPressed: _openCreateInvitationSheet,
              child: const Text(
                '发邀请函',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.accent),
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
                children: {
                  0: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Text('好友 · ${_friends.friends.length}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  ),
                  1: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Text(
                      pendingInvCount > 0 ? '请客函 ($pendingInvCount)' : '请客邀请函',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                  2: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Text('收藏 · ${_favorites.length}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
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
                    child: _segment == 0
                        ? _buildFriendsTab()
                        : (_segment == 1 ? _buildInvitationsTab() : _buildFavoritesTab()),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildFriendsTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 44),
      children: [
        if (_error != null) InfoBanner(message: _error!),
        // My friend code card
        AppCard(
          color: AppColors.amberSoft,
          border: Border.all(color: AppColors.amberBorder),
          child: Row(
            children: [
              const Icon(CupertinoIcons.qrcode, size: 24, color: AppColors.amber),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '我的专属好友码',
                      style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _friends.myFriendCode.isNotEmpty ? _friends.myFriendCode : '------',
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.4,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
              CupertinoButton(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                minimumSize: Size.zero,
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(999),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _friends.myFriendCode));
                  showAppToast(context, '好友码已复制，发给亲友就能互加串门');
                },
                child: const Text('复制', style: TextStyle(fontSize: 12.5, color: Colors.white, fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),

        // Add friend input
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('通过好友码加好友', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _codeCtrl,
                      textCapitalization: TextCapitalization.characters,
                      decoration: const InputDecoration(hintText: '输入好友码（如 TKMING88）', isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    minimumSize: Size.zero,
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(12),
                    onPressed: _submitting ? null : _sendFriendRequest,
                    child: Text(
                      _submitting ? '发送中' : '加好友',
                      style: const TextStyle(fontSize: 13.5, color: Colors.white, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),

        if (_friends.incomingRequests.isNotEmpty) ...[
          SectionHeader(title: '新的好友申请 · ${_friends.incomingRequests.length}'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: _friends.incomingRequests.map((req) {
                return ListTile(
                  leading: CircleAvatar(
                    backgroundColor: AppColors.accentSoft,
                    child: Text(req.initial, style: const TextStyle(color: AppColors.accent, fontWeight: FontWeight.w700)),
                  ),
                  title: Text(req.displayName, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(req.note.isNotEmpty ? req.note : '想和你互相串门点菜'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        minimumSize: Size.zero,
                        color: AppColors.olive,
                        borderRadius: BorderRadius.circular(999),
                        onPressed: () => _respondFriend(req, true),
                        child: const Text('同意', style: TextStyle(fontSize: 12, color: Colors.white)),
                      ),
                      const SizedBox(width: 6),
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                        onPressed: () => _respondFriend(req, false),
                        child: const Text('忽略', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ),
        ],

        SectionHeader(title: '我的饭友 · ${_friends.friends.length}'),
        if (_friends.friends.isEmpty)
          const EmptyStateView(
            icon: CupertinoIcons.person_2,
            title: '还没有饭友',
            subtitle: '把好友码发给亲友，加为好友后可以直接串门逛小馆、许愿点菜。',
          )
        else
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < _friends.friends.length; i++) ...[
                  if (i > 0) const Divider(indent: 62),
                  ListTile(
                    leading: CircleAvatar(
                      backgroundColor: AppColors.primaryLight,
                      child: Text(
                        _friends.friends[i].initial,
                        style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.w700),
                      ),
                    ),
                    title: Text(_friends.friends[i].displayName, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(
                      '好友码 ${_friends.friends[i].friendCode.isNotEmpty ? _friends.friends[i].friendCode : '已关联'}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                    ),
                    trailing: IconButton(
                      icon: const Icon(CupertinoIcons.ellipsis, size: 18, color: AppColors.textMuted),
                      onPressed: () => _showFriendActions(_friends.friends[i]),
                    ),
                  ),
                ],
              ],
            ),
          ),

        if (_friends.blockedUsers.isNotEmpty) ...[
          SectionHeader(title: '屏蔽名单 · ${_friends.blockedUsers.length}'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: _friends.blockedUsers.map((b) {
                return ListTile(
                  title: Text(b.displayName),
                  trailing: CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: Size.zero,
                    onPressed: () async {
                      await AppStateScope.read(context).backend.unblockUser(b.userId);
                      await _load();
                      if (mounted) showAppToast(context, '已解除对 ${b.displayName} 的屏蔽');
                    },
                    child: const Text('解除屏蔽', style: TextStyle(fontSize: 12.5)),
                  ),
                );
              }).toList(),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildInvitationsTab() {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 44),
      children: [
        if (_error != null) InfoBanner(message: _error!),
        PrimaryPillButton(
          label: '发一张请客邀请函',
          icon: CupertinoIcons.envelope_open,
          onPressed: _openCreateInvitationSheet,
        ),
        SectionHeader(title: '收到的请客邀请 · ${_invitations.received.length}'),
        if (_invitations.received.isEmpty)
          const AppCard(
            child: Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 14),
                child: Text('暂未收到请客邀请函，去好友小馆串串门吧～', style: TextStyle(color: AppColors.textMuted)),
              ),
            ),
          )
        else
          ..._invitations.received.map((inv) => _buildInvitationCard(inv, isReceived: true)),

        if (_invitations.sent.isNotEmpty) ...[
          SectionHeader(title: '我发出的请客邀请 · ${_invitations.sent.length}'),
          ..._invitations.sent.map((inv) => _buildInvitationCard(inv, isReceived: false)),
        ],
      ],
    );
  }

  Widget _buildInvitationCard(TreatInvitation inv, {required bool isReceived}) {
    final canRespond = isReceived && inv.status == 'sent';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        color: AppColors.surface,
        border: Border.all(color: AppColors.amberBorder, width: 1.2),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const SmallTag(label: '一桌人 · 请客邀请函', bg: AppColors.amberSoft, fg: AppColors.amber),
                const Spacer(),
                SmallTag(
                  label: inv.statusLabel,
                  bg: inv.status == 'accepted' ? AppColors.oliveSoft : AppColors.surfaceSoft,
                  fg: inv.status == 'accepted' ? AppColors.olive : AppColors.textSecondary,
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(inv.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(
              '${inv.hostName} 邀请 ${inv.inviteeName.isNotEmpty ? inv.inviteeName : '你'} · ${inv.mealDate} ${inv.mealTime} · ${inv.kitchenName}',
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
            ),
            if (inv.message.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '“${inv.message}”',
                style: const TextStyle(fontSize: 13.5, fontStyle: FontStyle.italic, height: 1.45),
              ),
            ],
            if (inv.recommendedDishNames.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: inv.recommendedDishNames
                    .map((n) => SmallTag(label: '🍽 $n', bg: AppColors.primaryLight, fg: AppColors.primary))
                    .toList(),
              ),
            ],
            if (inv.rsvpNote.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('回复留言：${inv.rsvpNote}', style: const TextStyle(fontSize: 12, color: AppColors.olive)),
            ],
            const SizedBox(height: 12),
            if (canRespond)
              Row(
                children: [
                  Expanded(
                    child: PrimaryPillButton(
                      label: '欣然赴约',
                      icon: CupertinoIcons.checkmark_alt,
                      onPressed: () => _rsvp(inv, 'accepted'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: GhostPillButton(
                      label: '改天再约',
                      onPressed: () => _rsvp(inv, 'declined'),
                    ),
                  ),
                ],
              )
            else
              Align(
                alignment: Alignment.centerRight,
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  minimumSize: Size.zero,
                  onPressed: () => pushCupertino(context, MenuScreen(kitchenId: inv.kitchenId)),
                  child: const Text('去小馆看菜单 →', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFavoritesTab() {
    if (_favorites.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: const [
          EmptyStateView(
            icon: CupertinoIcons.bookmark,
            title: '还没有收藏菜品',
            subtitle: '逛好友小馆时，点开喜欢的菜品点一下「收藏」，下次想吃一眼就能找到。',
          ),
        ],
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 44),
      itemCount: _favorites.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (_, idx) {
        final d = _favorites[idx];
        return AppCard(
          onTap: () => pushCupertino(context, DishDetailScreen(dishId: d.id)),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(d.name, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
                        if (d.isSignature) ...[
                          const SizedBox(width: 6),
                          const SignatureBadge(),
                        ],
                      ],
                    ),
                    if (d.description.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        d.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                      ),
                    ],
                  ],
                ),
              ),
              const Icon(CupertinoIcons.chevron_right, size: 15, color: AppColors.textMuted),
            ],
          ),
        );
      },
    );
  }
}
