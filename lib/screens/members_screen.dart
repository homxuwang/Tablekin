import '../utils/language.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../config/app_config.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/auth_gate.dart';
import '../utils/dietary_rules.dart';
import '../utils/error_messages.dart';
import '../utils/meal_time.dart';
import '../widgets/common_widgets.dart';

class MembersScreen extends StatefulWidget {
  final int kitchenId;

  const MembersScreen({super.key, required this.kitchenId});

  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  Kitchen? _kitchen;
  List<KitchenInviteLink> _invites = [];
  List<KitchenMember> _members = [];
  List<KitchenHouseholdProfile> _householdProfiles = [];
  bool _loading = true;
  bool _inviteBusy = false;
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
      final members = await backend.fetchMembers(widget.kitchenId);
      List<KitchenHouseholdProfile> profiles = [];
      try {
        profiles = await backend.fetchHouseholdProfiles(widget.kitchenId);
      } catch (_) {}
      List<KitchenInviteLink> invites = [];
      if (kitchen != null && kitchen.isOwner) {
        invites = await backend.fetchKitchenInvites(widget.kitchenId);
      }
      if (!mounted) return;
      setState(() {
        _kitchen = kitchen;
        _members = members;
        _householdProfiles = profiles;
        _invites = invites;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createInvite({required String role}) async {
    final ok = await requireCloudAccount(
      context,
      icon: CupertinoIcons.link,
      title: copyFor(context, 'Sign in to invite friends', '登录后邀请亲友加入'),
      message: copyFor(
        context,
        'Sign in to generate a live web ordering link and invite code so family & friends can order from your table.',
        '登录后即可生成专属点餐链接和邀请码，亲友无需下载就能在线点菜。',
      ),
    );
    if (!ok || !mounted) return;
    final isChef = role == 'chef';
    final days = await showCupertinoModalPopup<int?>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(isChef ? copyFor(context, 'Invite a co-host', '生成共同主厨邀请') : copyFor(context, 'Create a guest link', '生成亲友点菜邀请链接')),
        message: Text(
          isChef
              ? copyFor(context, 'Co-hosts manage dishes, ingredients and orders. Ask them to join in the app.', '共同主厨可编辑菜单、管理食材和接单，仅限 App 内凭码加入。')
              : copyFor(context, 'Friends can order in a browser without installing Tablejo. They cannot edit your menu or pantry.', '亲友打开链接就能在线点菜，也可以在 App 里作为食客加入。'),
        ),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 7),
            child: Text(copyFor(context, '7 days (recommended)', '7 天有效（推荐）')),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 30),
            child: Text(copyFor(context, '30 days', '30 天有效')),
          ),
          CupertinoActionSheetAction(
            onPressed: () => Navigator.pop(ctx, 0),
            child: Text(copyFor(context, 'Until revoked', '长期有效（可随时撤销）')),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx, -1),
          child: Text(copyFor(context, 'Cancel', '取消')),
        ),
      ),
    );
    if (days == null || days == -1 || !mounted) return;

    setState(() => _inviteBusy = true);
    try {
      final state = AppStateScope.read(context);
      final created = await state.backend.createKitchenInvite(
            widget.kitchenId,
            role: role,
            expiresInDays: days > 0 ? days : null,
          );
      state.trackFunnelEvent('invite_created', properties: {'role': role});
      await _load();
      if (mounted) {
        showAppToast(
          context,
          isChef ? copyFor(context, 'Co-host code: ${created.code}', '已生成共同主厨邀请码：${created.code}') : copyFor(context, 'Guest link ready: ${created.code}', '已生成亲友点菜链接：${created.code}'),
        );
      }
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _inviteBusy = false);
    }
  }

  Future<void> _revokeInvite(KitchenInviteLink link) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(copyFor(context, 'Revoke this invitation?', '撤销这条邀请？')),
        content: Text(copyFor(context, 'The code ${link.code} and link will stop working. Existing members keep access.', '撤销后邀请码 ${link.code} 及对应网页点餐链接会立即失效，已加入的成员不受影响。')),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: Text(copyFor(context, 'Cancel', '取消'))),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(copyFor(context, 'Revoke', '确认撤销')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _inviteBusy = true);
    try {
      await AppStateScope.read(context).backend.revokeKitchenInvite(link.id);
      await _load();
      if (mounted) showAppToast(context, '已撤销邀请 ${link.code}');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    } finally {
      if (mounted) setState(() => _inviteBusy = false);
    }
  }

  Future<void> _changeMemberRole(KitchenMember member) async {
    final nextRole = member.isChef ? 'guest' : 'chef';
    final nextLabel = nextRole == 'chef' ? '共同主厨' : '食客';
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text('将「${member.displayName}」改为$nextLabel？'),
        content: Text(
          nextRole == 'chef'
              ? '改为共同主厨后，对方可以管理菜品、食材和接单。'
              : '改为食客后，对方仅可浏览授权菜单、点菜和查看自己的点单，不能修改菜单或库存。',
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: Text(copyFor(context, 'Cancel', '取消'))),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('设为$nextLabel'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await AppStateScope.read(context).backend.updateMemberRole(member.id, nextRole);
      await _load();
      if (mounted) showAppToast(context, '已调整为$nextLabel');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _renameMember(KitchenMember member) async {
    final ctrl = TextEditingController(text: member.nickname);
    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('修改称呼'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            placeholder: '输入在厨房里的称呼',
            maxLength: 12,
          ),
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx), child: Text(copyFor(context, 'Cancel', '取消'))),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (result == null || result.isEmpty || !mounted) return;
    try {
      await AppStateScope.read(context).backend.updateMemberNickname(member.id, result);
      await _load();
      if (mounted) showAppToast(context, '称呼已更新');
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _removeMember(KitchenMember member, {bool isSelf = false}) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(isSelf ? '退出这个厨房？' : '移出「${member.displayName}」？'),
        content: Text(
          isSelf
              ? '退出后将不再显示这个厨房。'
              : '移出后对方将失去厨房访问权限，如需防止再次加入请撤销对应邀请链接。',
        ),
        actions: [
          CupertinoDialogAction(onPressed: () => Navigator.pop(ctx, false), child: Text(copyFor(context, 'Cancel', '取消'))),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(isSelf ? '退出' : copyFor(context, 'Remove', '移出')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await AppStateScope.read(context).backend.removeMember(member.id);
      if (!mounted) return;
      if (isSelf) {
        showAppToast(context, '已退出厨房');
        Navigator.of(context).pop('left');
      } else {
        showAppToast(context, '已移出成员');
        await _load();
      }
    } catch (e) {
      if (mounted) showAppToast(context, friendlyError(e), isError: true);
    }
  }

  Future<void> _shareInvite(KitchenInviteLink link) async {
    final name = _kitchen?.name ?? copyFor(context, 'My kitchens', '我的厨房');
    final hasUrl = link.shareUrl.startsWith('http');
    final text = !useChinese(context)
        ? (link.isChefInvite
            ? 'Help me host $name on Tablejo! Join in the app with code ${link.code}.'
            : 'You’re invited to $name! ${hasUrl ? "Pick your dishes here, no app needed:" : "Join in Tablejo."} Code: ${link.code}') +
            (hasUrl ? '\n${link.shareUrl}' : '')
        : link.isChefInvite
        ? '邀请你作为共同主厨加入「$name」，一起打理菜单和食材！邀请码：${link.code}${hasUrl ? '\n${link.shareUrl}' : ''}'
        : '来「$name」点菜吧！无需下载 App，打开链接就能直接看菜单点餐：${hasUrl ? link.shareUrl : '邀请码 ${link.code}'}\n（App 内也可输入邀请码：${link.code}）';
    final box = context.findRenderObject() as RenderBox;
    try {
      await SharePlus.instance.share(ShareParams(
        text: text,
        sharePositionOrigin: box.localToGlobal(Offset.zero) & box.size,
      ));
    } catch (_) {
      if (mounted) showAppToast(context, copyFor(context, 'Copy the link or code instead.', '请复制链接或邀请码分享。'), isError: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final myUid = state.currentUser?.id;
    final isOwner = _kitchen?.isOwner == true;
    final myRow = _members.where((m) => m.userId == myUid).firstOrNull;
    final activeInvites = _invites.where((i) => i.isActive).toList();

    return Scaffold(
      appBar: AppBar(title: Text(copyFor(context, 'People & invites', '成员与邀请'))),
      body: _loading
          ? const Center(child: CupertinoActivityIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                children: [
                  if (_error != null) InfoBanner(message: _error!),
                  if (isOwner) ...[
                    SectionHeader(title: copyFor(context, 'Invite someone', '发起邀请')),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  copyFor(context, 'Invite friends to ${_kitchen?.name ?? "your kitchen"}', '邀请亲友来「${_kitchen?.name ?? '厨房'}」'),
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                                ),
                              ),
                              if (_kitchen != null && AppConfig.enablePublicKitchens)
                                SmallTag(label: _kitchen!.scopeText),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            copyFor(context, 'Guests see your menu and can place orders. Co-hosts can also manage dishes and orders.', '食客仅可看菜单和点菜，不会看到你的库存与私人菜谱；共同主厨可协助管理菜单与接单。'),
                            style: TextStyle(fontSize: 13, color: AppColors.textSecondary, height: 1.45),
                          ),
                          const SizedBox(height: 14),
                          PrimaryPillButton(
                            label: copyFor(context, 'Create guest link', '生成食客点菜链接（免下载）'),
                            icon: CupertinoIcons.link,
                            loading: _inviteBusy,
                            onPressed: _inviteBusy ? null : () => _createInvite(role: 'guest'),
                          ),
                          const SizedBox(height: 10),
                          GhostPillButton(
                            label: copyFor(context, 'Invite a co-host', '生成共同主厨邀请码'),
                            onPressed: _inviteBusy ? null : () => _createInvite(role: 'chef'),
                          ),
                        ],
                      ),
                    ),
                    if (activeInvites.isNotEmpty) ...[
                      SectionHeader(title: copyFor(context, 'Active links (${activeInvites.length})', '有效邀请链接（${activeInvites.length}）')),
                      ...activeInvites.map(_buildInviteCard),
                    ],
                  ],

                  SectionHeader(title: copyFor(context, 'Members (${_members.length})', '厨房成员（${_members.length}）')),
                  AppCard(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        for (var i = 0; i < _members.length; i++) ...[
                          if (i > 0) const Divider(indent: 68),
                          _buildMemberTile(_members[i], myUid, isOwner, _kitchen?.canManage == true),
                        ],
                      ],
                    ),
                  ),

                  Builder(
                    builder: (context) {
                      final nonAppDiners = _householdProfiles.where((p) => p.isNonApp).toList();
                      final canManage = _kitchen?.canManage == true;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SectionHeader(
                            title: copyFor(
                              context,
                              'People without the app (${nonAppDiners.length})',
                              '同桌家人 · 免装 App（${nonAppDiners.length}）',
                            ),
                            trailing: canManage
                                ? CupertinoButton(
                                    padding: EdgeInsets.zero,
                                    minimumSize: Size.zero,
                                    onPressed: () => _openHouseholdProfileSheet(),
                                    child: Text(
                                      copyFor(context, '+ Add', '+ 添加家人'),
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: AppColors.accent,
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                          if (nonAppDiners.isEmpty)
                            AppCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    copyFor(
                                      context,
                                      'Add elders, kids, or family members who don’t install apps so their food rules and allergies stay visible when ordering.',
                                      '家里老人、小朋友或不装 App 的家人，也可以在这里记下长期忌口和过敏原，点菜和做饭时会自动轻提示。',
                                    ),
                                    style: const TextStyle(
                                      fontSize: 13,
                                      color: AppColors.textSecondary,
                                      height: 1.45,
                                    ),
                                  ),
                                  if (canManage) ...[
                                    const SizedBox(height: 12),
                                    GhostPillButton(
                                      label: copyFor(
                                        context,
                                        'Add someone who won’t use the app',
                                        '添加不装 App 的同桌家人',
                                      ),
                                      icon: CupertinoIcons.person_badge_plus,
                                      onPressed: () => _openHouseholdProfileSheet(),
                                    ),
                                  ],
                                ],
                              ),
                            )
                          else
                            AppCard(
                              padding: EdgeInsets.zero,
                              child: Column(
                                children: [
                                  for (var i = 0; i < nonAppDiners.length; i++) ...[
                                    if (i > 0) const Divider(indent: 68),
                                    _buildNonAppDinerTile(nonAppDiners[i], canManage: canManage),
                                  ],
                                  if (canManage) ...[
                                    const Divider(indent: 14, endIndent: 14),
                                    Padding(
                                      padding: const EdgeInsets.all(12),
                                      child: GhostPillButton(
                                        label: copyFor(
                                          context,
                                          'Add someone who won’t use the app',
                                          '添加不装 App 的同桌家人',
                                        ),
                                        icon: CupertinoIcons.person_badge_plus,
                                        onPressed: () => _openHouseholdProfileSheet(),
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                        ],
                      );
                    },
                  ),

                  if (!isOwner && myRow != null) ...[
                    const SizedBox(height: 20),
                    GhostPillButton(
                      label: copyFor(context, 'Leave kitchen', '退出这个厨房'),
                      danger: true,
                      onPressed: () => _removeMember(myRow, isSelf: true),
                    ),
                  ],
                ],
              ),
            ),
    );
  }

  Widget _buildInviteCard(KitchenInviteLink link) {
    final expiryText = link.expiresAt != null
        ? copyFor(context, 'Expires ${todayDateString(link.expiresAt!.toLocal())}', '有效期至 ${formatMonthDay(link.expiresAt!)}')
        : copyFor(context, 'No expiry', '长期有效');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SmallTag(
                  label: copyFor(context, link.isChefInvite ? 'Co-host' : 'Guest', link.roleLabel),
                  bg: link.isChefInvite ? AppColors.primaryLight : AppColors.ackBg,
                  fg: link.isChefInvite ? AppColors.primary : AppColors.ackText,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    copyFor(context, '$expiryText · Uses: ${link.useCount}', '$expiryText · 已用 ${link.useCount} 次'),
                    style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                  ),
                ),
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  onPressed: _inviteBusy ? null : () => _revokeInvite(link),
                  child: Text(copyFor(context, 'Revoke', '撤销'), style: TextStyle(fontSize: 13, color: AppColors.danger)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            GestureDetector(
              onTap: () {
                Clipboard.setData(ClipboardData(text: link.code));
                HapticFeedback.lightImpact();
                showAppToast(context, '邀请码 ${link.code} 已复制');
              },
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 14),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSoft,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Text(
                      link.code,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 2.5,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const Spacer(),
                    const Icon(CupertinoIcons.doc_on_doc, size: 16, color: AppColors.textSecondary),
                  ],
                ),
              ),
            ),
            if (link.shareUrl.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                link.shareUrl,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                if (link.shareUrl.isNotEmpty) ...[
                  Expanded(
                    child: GhostPillButton(
                      label: copyFor(context, 'Copy link', '复制链接'),
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: link.shareUrl));
                        HapticFeedback.lightImpact();
                        showAppToast(context, copyFor(context, 'Link copied', '邀请链接已复制'));
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: PrimaryPillButton(
                    label: copyFor(context, 'Share', '分享给好友'),
                    icon: CupertinoIcons.share,
                    onPressed: () => _shareInvite(link),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMemberTile(KitchenMember member, String? myUid, bool amOwner, bool canManage) {
    final isMe = member.userId == myUid;
    final canManageMember = amOwner && !member.isOwner && !isMe;
    final linkedProfile = _householdProfiles
        .where((p) => !p.isNonApp && p.memberId == member.id)
        .firstOrNull;
    final canEditRules = isMe || canManage;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          KitchenAvatar(initial: member.initial, size: 42, warm: member.canManage),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        member.displayName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(width: 6),
                    SmallTag(
                      label: member.roleText,
                      bg: member.isOwner
                          ? AppColors.primaryLight
                          : (member.isChef ? AppColors.ackBg : AppColors.mutedBg),
                      fg: member.isOwner
                          ? AppColors.primary
                          : (member.isChef ? AppColors.ackText : AppColors.textSecondary),
                    ),
                    if (isMe) ...[
                      const SizedBox(width: 4),
                      SmallTag(label: copyFor(context, 'Me', '我'), bg: AppColors.ackBg, fg: AppColors.ackText),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: canEditRules
                      ? () => _openHouseholdProfileSheet(
                            existing: linkedProfile,
                            linkedMember: member,
                          )
                      : null,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          linkedProfile != null && linkedProfile.foodRules.isNotEmpty
                              ? copyFor(
                                  context,
                                  'Food rules: ${linkedProfile.rulesSummary}',
                                  '忌口：${linkedProfile.rulesSummary}',
                                )
                              : copyFor(
                                  context,
                                  canEditRules ? 'No food rules · Tap to set' : 'No food rules',
                                  canEditRules ? '暂无忌口 · 点击设置' : '暂无忌口',
                                ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            color: linkedProfile != null && linkedProfile.foodRules.isNotEmpty
                                ? AppColors.amber
                                : (canEditRules ? AppColors.accent : AppColors.textMuted),
                            fontWeight: linkedProfile != null && linkedProfile.foodRules.isNotEmpty
                                ? FontWeight.w500
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (isMe)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              onPressed: () => _renameMember(member),
              child: Text(copyFor(context, 'Rename', '改称呼'), style: const TextStyle(fontSize: 13.5)),
            )
          else if (canManageMember) ...[
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              onPressed: () => _changeMemberRole(member),
              child: Text(
                member.isChef ? '降为食客' : '设为共管',
                style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
              ),
            ),
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              onPressed: () => _removeMember(member),
              child: Text(copyFor(context, 'Remove', '移出'), style: const TextStyle(fontSize: 13, color: AppColors.danger)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNonAppDinerTile(KitchenHouseholdProfile profile, {required bool canManage}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          KitchenAvatar(initial: profile.initial, size: 42),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        profile.name,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (profile.relationLabel.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      SmallTag(label: profile.relationLabel),
                    ],
                  ],
                ),
                const SizedBox(height: 5),
                if (profile.foodRules.isNotEmpty)
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: profile.foodRules
                        .map(
                          (r) => SmallTag(
                            label: r,
                            bg: AppColors.amberSoft,
                            fg: AppColors.amber,
                          ),
                        )
                        .toList(),
                  )
                else
                  Text(
                    copyFor(context, 'No food rules yet', '暂无忌口'),
                    style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                  ),
                if (profile.note.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    profile.note,
                    style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                  ),
                ],
              ],
            ),
          ),
          if (canManage)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              onPressed: () => _openHouseholdProfileSheet(existing: profile),
              child: Text(copyFor(context, 'Edit', '编辑'), style: const TextStyle(fontSize: 13)),
            ),
        ],
      ),
    );
  }

  Future<void> _openHouseholdProfileSheet({
    KitchenHouseholdProfile? existing,
    KitchenMember? linkedMember,
  }) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: context.skin.surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (_) => _HouseholdProfileSheet(
        kitchenId: widget.kitchenId,
        existing: existing,
        linkedMember: linkedMember,
      ),
    );
    if (saved == true && mounted) {
      await _load();
      if (mounted) showAppToast(context, copyFor(context, 'Saved', '已更新家人忌口档案'));
    }
  }
}

class _HouseholdProfileSheet extends StatefulWidget {
  final int kitchenId;
  final KitchenHouseholdProfile? existing;
  final KitchenMember? linkedMember;

  const _HouseholdProfileSheet({
    required this.kitchenId,
    this.existing,
    this.linkedMember,
  });

  @override
  State<_HouseholdProfileSheet> createState() => _HouseholdProfileSheetState();
}

class _HouseholdProfileSheetState extends State<_HouseholdProfileSheet> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _relCtrl;
  late final TextEditingController _noteCtrl;
  final TextEditingController _customRuleCtrl = TextEditingController();
  late final Set<String> _selectedRules;
  bool _saving = false;
  String? _err;

  bool get _isLinkedMember =>
      widget.linkedMember != null || (widget.existing != null && !widget.existing!.isNonApp);

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(
      text: widget.existing?.name ?? widget.linkedMember?.displayName ?? '',
    );
    _relCtrl = TextEditingController(text: widget.existing?.relationLabel ?? '');
    _noteCtrl = TextEditingController(text: widget.existing?.note ?? '');
    _selectedRules = <String>{...(widget.existing?.foodRules ?? const <String>[])};
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _relCtrl.dispose();
    _noteCtrl.dispose();
    _customRuleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final zh = useChinese(context);
    final presets = zh ? kPresetFoodRulesZh : kPresetFoodRulesEn;
    final relationPresets = zh
        ? const ['长辈', '小朋友', '伴侣', '家人', '常客']
        : const ['Elder', 'Kid', 'Partner', 'Family', 'Guest'];
    final existing = widget.existing;
    final linkedMember = widget.linkedMember;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          14,
          20,
          MediaQuery.of(context).viewInsets.bottom + 24,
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
            const SizedBox(height: 14),
            Text(
              _isLinkedMember
                  ? copyFor(
                      context,
                      '${linkedMember?.displayName ?? existing?.name ?? ''} · Food rules',
                      '设置「${linkedMember?.displayName ?? existing?.name ?? ''}」的忌口',
                    )
                  : (existing != null
                      ? copyFor(context, 'Edit household diner', '编辑同桌家人')
                      : copyFor(context, 'Add someone without the app', '添加不装 App 的同桌家人')),
              style: const TextStyle(fontSize: 17.5, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            if (_err != null) InfoBanner(message: _err!),
            if (!_isLinkedMember) ...[
              TextField(
                controller: _nameCtrl,
                maxLength: 20,
                decoration: InputDecoration(
                  labelText: copyFor(context, 'Name', '称呼（必填）'),
                  hintText: copyFor(context, 'e.g. Grandma, Leo, Dad', '如：奶奶、小宝、老爸'),
                  counterText: '',
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: relationPresets.map((r) {
                  final on = _relCtrl.text.trim() == r;
                  return GestureDetector(
                    onTap: () => setState(() => _relCtrl.text = on ? '' : r),
                    child: SmallTag(
                      label: r,
                      bg: on ? context.skin.inkColor : context.skin.surfaceSoftColor,
                      fg: on ? Colors.white : context.skin.secondaryInkColor,
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
            ],
            Text(
              copyFor(context, 'Dietary rules & allergens', '忌口与过敏原（点菜自动轻提醒）'),
              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 7,
              runSpacing: 7,
              children: [
                ...presets.map((rule) {
                  final on = _selectedRules.contains(rule);
                  return GestureDetector(
                    onTap: () => setState(() {
                      if (on) {
                        _selectedRules.remove(rule);
                      } else {
                        _selectedRules.add(rule);
                      }
                    }),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: on ? AppColors.amberSoft : context.skin.surfaceSoftColor,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: on ? AppColors.amber : context.skin.pillBorderColor,
                          width: on ? 1.2 : 0.7,
                        ),
                      ),
                      child: Text(
                        rule,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                          color: on ? AppColors.amber : context.skin.inkColor,
                        ),
                      ),
                    ),
                  );
                }),
                ..._selectedRules.where((r) => !presets.contains(r)).map(
                      (custom) => GestureDetector(
                        onTap: () => setState(() => _selectedRules.remove(custom)),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: AppColors.amberSoft,
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(color: AppColors.amber, width: 1.2),
                          ),
                          child: Text(
                            '$custom ×',
                            style: const TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: AppColors.amber,
                            ),
                          ),
                        ),
                      ),
                    ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _customRuleCtrl,
                    maxLength: 20,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (v) {
                      final t = v.trim();
                      if (t.isNotEmpty) {
                        setState(() {
                          _selectedRules.add(t);
                          _customRuleCtrl.clear();
                        });
                      }
                    },
                    decoration: InputDecoration(
                      hintText: copyFor(context, 'Add custom rule (e.g. No mushrooms)', '自定义忌口（如：不吃蘑菇、少糖）'),
                      isDense: true,
                      counterText: '',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  color: context.skin.surfaceSoftColor,
                  onPressed: () {
                    final t = _customRuleCtrl.text.trim();
                    if (t.isNotEmpty) {
                      setState(() {
                        _selectedRules.add(t);
                        _customRuleCtrl.clear();
                      });
                    }
                  },
                  child: Text(
                    copyFor(context, 'Add', '添加'),
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.skin.inkColor),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _noteCtrl,
              maxLength: 80,
              decoration: InputDecoration(
                labelText: copyFor(context, 'Cooking note (optional)', '口味补充（选填）'),
                hintText: copyFor(context, 'e.g. Soft texture for elders', '如：炖菜软烂一点、微微辣可以'),
                counterText: '',
              ),
            ),
            const SizedBox(height: 16),
            PrimaryPillButton(
              label: copyFor(context, 'Save', '保存'),
              loading: _saving,
              onPressed: () async {
                final trimmedName = _nameCtrl.text.trim();
                if (!_isLinkedMember && trimmedName.isEmpty) {
                  setState(() => _err = copyFor(context, 'Please enter a name', '请先填写称呼'));
                  return;
                }
                setState(() {
                  _saving = true;
                  _err = null;
                });
                try {
                  final backend = AppStateScope.read(context).backend;
                  if (existing != null && !_isLinkedMember) {
                    await backend.updateHouseholdProfile(
                      existing.id,
                      name: trimmedName,
                      relationLabel: _relCtrl.text.trim(),
                      foodRules: _selectedRules.toList(),
                      note: _noteCtrl.text.trim(),
                    );
                  } else {
                    await backend.saveHouseholdProfile(
                      widget.kitchenId,
                      memberId: linkedMember?.id ?? existing?.memberId,
                      name: _isLinkedMember ? (linkedMember?.displayName ?? existing?.name) : trimmedName,
                      relationLabel: _relCtrl.text.trim(),
                      foodRules: _selectedRules.toList(),
                      note: _noteCtrl.text.trim(),
                    );
                  }
                  if (context.mounted) Navigator.pop(context, true);
                } catch (e) {
                  if (mounted) {
                    setState(() {
                      _saving = false;
                      _err = friendlyError(e);
                    });
                  }
                }
              },
            ),
            if (existing != null && !_isLinkedMember) ...[
              const SizedBox(height: 10),
              GhostPillButton(
                label: copyFor(context, 'Remove diner', '移除这位家人'),
                danger: true,
                onPressed: _saving
                    ? null
                    : () async {
                        setState(() => _saving = true);
                        try {
                          await AppStateScope.read(context)
                              .backend
                              .deleteHouseholdProfile(existing.id);
                          if (context.mounted) Navigator.pop(context, true);
                        } catch (e) {
                          if (mounted) {
                            setState(() {
                              _saving = false;
                              _err = friendlyError(e);
                            });
                          }
                        }
                      },
              ),
            ],
          ],
        ),
      ),
    );
  }
}
