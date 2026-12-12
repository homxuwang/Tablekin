import '../utils/language.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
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
      List<KitchenInviteLink> invites = [];
      if (kitchen != null && kitchen.isOwner) {
        invites = await backend.fetchKitchenInvites(widget.kitchenId);
      }
      if (!mounted) return;
      setState(() {
        _kitchen = kitchen;
        _members = members;
        _invites = invites;
      });
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createInvite({required String role}) async {
    final isChef = role == 'chef';
    final days = await showCupertinoModalPopup<int?>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(isChef ? copyFor(context, 'Invite a co-host', '生成共同主厨邀请') : copyFor(context, 'Create a guest link', '生成亲友点菜邀请链接')),
        message: Text(
          isChef
              ? copyFor(context, 'Co-hosts manage dishes, ingredients and orders. Ask them to join in the app.', '共同主厨可编辑菜单、管理食材和接单，仅限 App 内凭码加入。')
              : copyFor(context, 'Friends can order in a browser without installing Tablekin. They cannot edit your menu or pantry.', '亲友可通过免下载网页链接直接浏览菜单点菜，也可在 App 中作为食客加入（不可修改菜单和库存）。'),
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
      final created = await AppStateScope.read(context).backend.createKitchenInvite(
            widget.kitchenId,
            role: role,
            expiresInDays: days > 0 ? days : null,
          );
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
            ? 'Help me host $name on Tablekin! Join in the app with code ${link.code}.'
            : 'You’re invited to $name! ${hasUrl ? "Pick your dishes here, no app needed:" : "Join in Tablekin."} Code: ${link.code}') +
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
                              if (_kitchen != null) SmallTag(label: _kitchen!.scopeText),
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
                          _buildMemberTile(_members[i], myUid, isOwner),
                        ],
                      ],
                    ),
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

  Widget _buildMemberTile(KitchenMember member, String? myUid, bool amOwner) {
    final isMe = member.userId == myUid;
    final canManageMember = amOwner && !member.isOwner && !isMe;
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
                Text(
                  '加入于 ${formatMonthDay(member.createdAt)}',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                ),
              ],
            ),
          ),
          if (isMe)
            CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              onPressed: () => _renameMember(member),
              child: Text(copyFor(context, 'Rename', '改称呼'), style: TextStyle(fontSize: 13.5)),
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
              child: Text(copyFor(context, 'Remove', '移出'), style: TextStyle(fontSize: 13, color: AppColors.danger)),
            ),
          ],
        ],
      ),
    );
  }
}
