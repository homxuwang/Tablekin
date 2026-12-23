import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../config/app_config.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/auth_gate.dart';
import '../utils/error_messages.dart';
import '../widgets/coach_mark_overlay.dart';
import '../widgets/common_widgets.dart';
import '../widgets/sticker_art.dart';
import '../widgets/ux_improvement_sheet.dart';
import 'auth_screen.dart';
import 'food_memories_screen.dart';
import 'friends_social_screen.dart';
import 'notification_settings_screen.dart';
import 'stats_screen.dart';
import 'theme_plus_screen.dart';
import 'weekly_table_report_screen.dart';

class SettingsScreen extends StatefulWidget {
  final bool embeddedInTab;

  const SettingsScreen({super.key, this.embeddedInTab = false});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _urlCtrl = TextEditingController();
  bool _busy = false;
  bool _showDevPanel = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = AppStateScope.read(context);
      _urlCtrl.text = state.apiBaseUrl;
    });
  }

  @override
  void dispose() {
    _urlCtrl.dispose();
    super.dispose();
  }

  Future<void> _connectCloudflare() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppStateScope.read(context).configureAndSwitchToCloudflare(_urlCtrl.text);
      if (mounted) showAppToast(context, '已连接到 Cloudflare 云端服务');
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _switchToDemo() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppStateScope.read(context).switchToDemo();
      if (mounted) showAppToast(context, '已切换到本地体验模式');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _simulateOrder() async {
    final state = AppStateScope.read(context);
    final order = await state.backend.simulateFriendOrder();
    if (!mounted) return;
    if (order == null) {
      showAppToast(context, '请先创建一个包含菜品的厨房', isError: true);
    } else {
      await state.refreshBadges();
      if (mounted) {
        showAppToast(context, '${order.dinerName} 刚给你点了：${order.dishesSummary}');
      }
    }
  }

  Future<void> _confirmDeleteAccount() async {
    final confirmed = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('注销账号？'),
        content: const Text('注销后将永久删除你的账号、创建的厨房、菜品、图片与点单记录，且无法恢复。'),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认注销'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await AppStateScope.read(context).deleteAccount();
      if (!mounted) return;
      showAppToast(context, '账号已注销');
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showComplianceDialog(String title, String content, String url) {
    showCupertinoDialog<void>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(title),
        content: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('$content\n\n$url'),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: url));
              Navigator.pop(ctx);
              showAppToast(context, '链接已复制');
            },
            child: const Text('复制链接'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final user = state.currentUser;
    final isGuest = state.isGuestMode;
    final showDevSection = kDebugMode;

    return Scaffold(
      appBar: widget.embeddedInTab
          ? null
          : AppBar(title: const Text('账号与设置')),
      body: SkinPaperBackground(
        child: SafeArea(
          top: widget.embeddedInTab,
          bottom: false,
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, widget.embeddedInTab ? 14 : 8, 16, widget.embeddedInTab ? 110 : 40),
            children: [
              if (widget.embeddedInTab) ...[
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 14),
                  child: Row(
                    children: [
                      const Text(
                        '我的',
                        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -0.6),
                      ),
                      if (context.skin.isSticker) ...[
                        const SizedBox(width: 7),
                        const HandDrawnSticker(
                          glyph: StickerGlyph.steamingPot,
                          size: 26,
                          angle: -0.06,
                          showDieCutBadge: false,
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            if (_error != null) InfoBanner(message: _error!),
          AppCard(
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: context.skin.surfaceSoftColor,
                    borderRadius: BorderRadius.circular(13),
                    border: context.skin.isSticker
                        ? Border.all(color: context.skin.pillBorderColor, width: 1.2)
                        : null,
                  ),
                  child: Icon(
                    state.isCloud ? CupertinoIcons.person_crop_circle : CupertinoIcons.sparkles,
                    color: context.skin.inkColor,
                    size: 21,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isGuest
                            ? '体验中'
                            : (user?.displayName.isNotEmpty == true
                                ? user!.displayName
                                : state.backend.backendName),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        isGuest
                            ? '登录后可保存厨房并邀请亲友点菜'
                            : (user != null
                                ? (user.email.isNotEmpty ? user.email : state.backend.backendName)
                                : '未登录'),
                        style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                      ),
                    ],
                  ),
                ),
                if (isGuest || (state.isCloud && user == null))
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    color: context.skin.primaryButtonBg,
                    onPressed: () => pushCupertino(context, const AuthScreen()),
                    child: Text(
                      isGuest ? '登录 / 注册' : '去登录',
                      style: TextStyle(
                        color: context.skin.primaryButtonFg,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ),
          ),

          const SectionHeader(title: '我的空间'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _settingsRow(
                  icon: CupertinoIcons.chart_bar,
                  title: '厨房统计',
                  onTap: () => pushCupertino(context, const StatsScreen()),
                ),
                const Divider(indent: 54),
                _settingsRow(
                  icon: CupertinoIcons.book,
                  title: '美食回忆录',
                  onTap: () => pushCupertino(context, const FoodMemoriesScreen()),
                ),
                const Divider(indent: 54),
                _settingsRow(
                  icon: CupertinoIcons.doc_richtext,
                  title: '本周餐桌周报',
                  onTap: () => pushCupertino(context, const WeeklyTableReportScreen()),
                ),
                const Divider(indent: 54),
                _settingsRow(
                  icon: CupertinoIcons.photo_on_rectangle,
                  title: '月度 / 年度回忆卡',
                  onTap: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    backgroundColor: Colors.transparent,
                    builder: (_) => const MemoryShareCardSheet(),
                  ),
                ),
                const Divider(indent: 54),
                _settingsRow(
                  icon: CupertinoIcons.person_2,
                  title: '好友与请客邀请函',
                  onTap: () async {
                    final ok = await requireCloudAccount(
                      context,
                      icon: CupertinoIcons.person_2,
                      title: '登录后开启好友与请客',
                      message: '登录后即可添加好友、互发请客函并同步想吃清单。',
                    );
                    if (!ok || !context.mounted) return;
                    pushCupertino(context, const FriendsSocialScreen());
                  },
                ),
                const Divider(indent: 54),
                _settingsRow(
                  icon: CupertinoIcons.paintbrush,
                  title: AppConfig.enablePlusSubscription ? '小馆主题与 Tablejo Plus' : '小馆菜单主题',
                  onTap: () => pushCupertino(context, const ThemePlusScreen()),
                ),
              ],
            ),
          ),

          const SectionHeader(title: '外观与偏好'),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('使用身份', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                const SizedBox(height: 3),
                Text(
                  switch (state.roleMode) {
                    AppRoleMode.diner => '专注逛菜单和点菜',
                    AppRoleMode.chef => '专注打理厨房和接单',
                    AppRoleMode.both => '点菜与下厨全部开启',
                  },
                  style: TextStyle(fontSize: 12, color: context.skin.secondaryInkColor),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoSlidingSegmentedControl<AppRoleMode>(
                    backgroundColor: context.skin.segmentedTrackColor,
                    thumbColor: context.skin.segmentedThumbColor,
                    groupValue: state.roleMode,
                    children: const {
                      AppRoleMode.diner: Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('我来点菜', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                      AppRoleMode.chef: Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('我要下厨', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                      AppRoleMode.both: Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('都要', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                    },
                    onValueChanged: (v) {
                      if (v != null) {
                        HapticFeedback.selectionClick();
                        state.setRoleMode(v);
                      }
                    },
                  ),
                ),
                const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider()),
                const Text('界面皮肤', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (var i = 0; i < AppSkinPreset.all.length; i++) ...[
                      if (i > 0) const SizedBox(width: 10),
                      Expanded(
                        child: SkinPreviewCard(
                          preset: AppSkinPreset.all[i],
                          selected: state.skinId == AppSkinPreset.all[i].id,
                          onTap: () {
                            HapticFeedback.selectionClick();
                            state.setAppSkin(AppSkinPreset.all[i].id);
                          },
                        ),
                      ),
                    ],
                  ],
                ),
                const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider()),
                const Text('语言设定', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoSlidingSegmentedControl<AppLanguageMode>(
                    key: const ValueKey('settings.language.segment'),
                    backgroundColor: context.skin.segmentedTrackColor,
                    thumbColor: context.skin.segmentedThumbColor,
                    groupValue: state.languageMode,
                    children: const {
                      AppLanguageMode.system: Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('跟随系统', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                      AppLanguageMode.zh: Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('简体中文', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                      AppLanguageMode.en: Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('English', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                    },
                    onValueChanged: (v) {
                      if (v != null) {
                        HapticFeedback.selectionClick();
                        state.setLanguageMode(v);
                      }
                    },
                  ),
                ),
                const Padding(padding: EdgeInsets.symmetric(vertical: 14), child: Divider()),
                const Text('主题模式', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: CupertinoSlidingSegmentedControl<ThemeMode>(
                    backgroundColor: context.skin.segmentedTrackColor,
                    thumbColor: context.skin.segmentedThumbColor,
                    groupValue: state.themeMode,
                    children: const {
                      ThemeMode.light: Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('浅色', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                      ThemeMode.dark: Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('深色', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                      ThemeMode.system: Padding(
                        padding: EdgeInsets.symmetric(vertical: 6),
                        child: Text('跟随系统', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                    },
                    onValueChanged: (v) {
                      if (v != null) state.setThemeMode(v);
                    },
                  ),
                ),
                const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider()),
                Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        key: const ValueKey('settings.ux_plan.info'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => showUxImprovementPlanSheet(context),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Text(
                                  '用户体验改进计划',
                                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '说明',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: context.skin.accentColor,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              state.analyticsOptIn
                                  ? '已加入 · 匿名上传功能频次与偏好，不含菜谱与照片'
                                  : '未加入 · 开启后匿名上传使用习惯，帮助优化体验',
                              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    CupertinoSwitch(
                      key: const ValueKey('settings.ux_plan.switch'),
                      value: state.analyticsOptIn,
                      activeTrackColor: context.skin.switchActiveColor,
                      inactiveTrackColor: context.skin.switchInactiveColor,
                      onChanged: (v) async {
                        await state.setAnalyticsOptIn(v);
                        if (!context.mounted) return;
                        showAppToast(
                          context,
                          v ? '已加入用户体验改进计划，感谢支持' : '已退出改进计划，并清除本机匿名标识',
                        );
                      },
                    ),
                  ],
                ),
                const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Divider()),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () {
                    state.startCoachMark(
                      state.roleMode == AppRoleMode.diner
                          ? CoachMarkTrack.diner
                          : CoachMarkTrack.chef,
                    );
                  },
                  child: const Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('新手使用指引', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
                            SizedBox(height: 2),
                            Text(
                              '在界面上一步步高亮框选指引开厨房与点菜',
                              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                      Icon(CupertinoIcons.chevron_right, size: 15, color: AppColors.textMuted),
                    ],
                  ),
                ),
                if (state.onboardingDismissed && state.roleMode.visibleTabs.contains(0)) ...[
                  const Padding(padding: EdgeInsets.symmetric(vertical: 10), child: Divider()),
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      state.setOnboardingDismissed(false);
                      showAppToast(context, '已恢复首页开店指南');
                    },
                    child: const Row(
                      children: [
                        Expanded(
                          child: Text('重新显示新手开店指南', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
                        ),
                        Icon(CupertinoIcons.chevron_right, size: 15, color: AppColors.textMuted),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),

          const SectionHeader(title: '通知与缓存'),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => pushCupertino(context, const NotificationSettingsScreen()),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: context.skin.surfaceSoftColor,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Icon(CupertinoIcons.bell, size: 17, color: context.skin.inkColor),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('通知与提醒', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                              const SizedBox(height: 2),
                              Text(
                                state.notificationPrefs.masterEnabled
                                    ? '已开启 ${state.notificationPrefs.enabledCategoryCount}/5 项'
                                    : '已静音',
                                style: TextStyle(fontSize: 12, color: context.skin.secondaryInkColor),
                              ),
                            ],
                          ),
                        ),
                        Icon(CupertinoIcons.chevron_right, size: 15, color: context.skin.mutedInkColor),
                      ],
                    ),
                  ),
                ),
                const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Divider()),
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: context.skin.surfaceSoftColor,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(CupertinoIcons.arrow_2_circlepath, size: 17, color: context.skin.inkColor),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('页面缓存', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                          const SizedBox(height: 2),
                          Text(
                            state.cacheEnabled
                                ? '切换页面更快，有更新时自动刷新'
                                : '每次切换页面实时加载',
                            style: TextStyle(fontSize: 12, color: context.skin.secondaryInkColor),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    CupertinoSwitch(
                      value: state.cacheEnabled,
                      activeTrackColor: context.skin.switchActiveColor,
                      inactiveTrackColor: context.skin.switchInactiveColor,
                      onChanged: (v) async {
                        await state.setCacheEnabled(v);
                        if (context.mounted) {
                          showAppToast(context, v ? '已开启页面缓存' : '已关闭页面缓存');
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        state.isCloud
                            ? (state.cachedEntriesCount > 0
                                ? '已缓存 ${state.cachedEntriesCount} 项（${(state.cachedApproxBytes / 1024).toStringAsFixed(1)} KB）'
                                : '暂无缓存')
                            : '已就绪',
                        style: TextStyle(fontSize: 12, color: context.skin.mutedInkColor),
                      ),
                    ),
                    const SizedBox(width: 8),
                    CupertinoButton(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      minimumSize: const Size(0, 28),
                      color: context.skin.surfaceSoftColor,
                      borderRadius: BorderRadius.circular(999),
                      onPressed: () async {
                        await state.forceRefresh();
                        if (context.mounted) showAppToast(context, '已刷新');
                      },
                      child: Text(
                        '立即刷新',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: context.skin.inkColor,
                        ),
                      ),
                    ),
                    if (state.isCloud) ...[
                      const SizedBox(width: 6),
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        minimumSize: const Size(0, 28),
                        color: context.skin.surfaceSoftColor,
                        borderRadius: BorderRadius.circular(999),
                        onPressed: () async {
                          await state.clearLocalCache();
                          if (context.mounted) showAppToast(context, '已清理缓存');
                        },
                        child: Text(
                          '清理缓存',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: context.skin.secondaryInkColor,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),

          const SectionHeader(title: '关于与隐私'),
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                ListTile(
                  title: const Text('隐私政策', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                  trailing: const Icon(CupertinoIcons.chevron_right, size: 15, color: AppColors.textMuted),
                  onTap: () => _showComplianceDialog(
                    '隐私政策',
                    '一桌人仅收集你的账号标识、厨房菜单、食材和点单信息，用于你和亲友之间的数据同步，不会用于广告追踪。',
                    AppConfig.privacyPolicyUrl,
                  ),
                ),
                const Divider(indent: 16),
                ListTile(
                  title: const Text('帮助与反馈', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                  trailing: const Icon(CupertinoIcons.chevron_right, size: 15, color: AppColors.textMuted),
                  onTap: () => _showComplianceDialog(
                    '帮助与反馈',
                    '使用中遇到问题或需要人工协助，可访问技术支持页面联系我们。',
                    AppConfig.supportUrl,
                  ),
                ),
              ],
            ),
          ),

          if (user != null && !isGuest) ...[
            const SectionHeader(title: '账号安全'),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (state.isCloud) ...[
                    GhostPillButton(
                      label: '退出登录',
                      onPressed: _busy
                          ? null
                          : () async {
                              await state.signOut();
                              if (context.mounted) {
                                showAppToast(context, '已退出登录');
                                if (Navigator.of(context).canPop()) {
                                  Navigator.of(context).pop();
                                }
                              }
                            },
                    ),
                    const SizedBox(height: 10),
                  ],
                  GhostPillButton(
                    label: '注销账号',
                    danger: true,
                    onPressed: _busy ? null : _confirmDeleteAccount,
                  ),
                ],
              ),
            ),
          ],

          if (showDevSection) ...[
            const SizedBox(height: 16),
            AppCard(
              padding: EdgeInsets.zero,
              child: ListTile(
                title: const Text('开发者与本地模拟工具', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
                trailing: Icon(
                  _showDevPanel ? CupertinoIcons.chevron_up : CupertinoIcons.chevron_down,
                  size: 15,
                  color: AppColors.textMuted,
                ),
                onTap: () => setState(() => _showDevPanel = !_showDevPanel),
              ),
            ),
            if (_showDevPanel) ...[
              if (!state.isCloud) ...[
                const SizedBox(height: 10),
                AppCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '向「我的私房小厨」生成一条测试点单。',
                        style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                      ),
                      const SizedBox(height: 10),
                      PrimaryPillButton(
                        label: '生成测试点单',
                        icon: CupertinoIcons.bell,
                        onPressed: _simulateOrder,
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 10),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '开发期可临时指向本地 wrangler dev（如 http://127.0.0.1:8787）或线上 Worker 域名。',
                      style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary, height: 1.45),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _urlCtrl,
                      keyboardType: TextInputType.url,
                    decoration: const InputDecoration(
                      labelText: 'Cloudflare Workers URL',
                      hintText: 'http://127.0.0.1:8787',
                    ),
                  ),
                  const SizedBox(height: 12),
                  PrimaryPillButton(
                    label: state.isCloud ? '更新服务地址' : '连接 Cloudflare 后端',
                    loading: _busy,
                    onPressed: _connectCloudflare,
                  ),
                    if (state.isCloud) ...[
                      const SizedBox(height: 10),
                      GhostPillButton(
                        label: '切回本地体验模式',
                        onPressed: _busy ? null : _switchToDemo,
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ],
      ),
      ),
      ),
    );
  }

  Widget _settingsRow({
    required IconData icon,
    required String title,
    required VoidCallback onTap,
  }) {
    final skin = context.skin;
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
      leading: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: skin.surfaceSoftColor,
          borderRadius: BorderRadius.circular(10),
          border: skin.isSticker
              ? Border.all(color: skin.pillBorderColor, width: 1.2)
              : null,
        ),
        child: Icon(
          icon,
          size: 16.5,
          color: skin.inkColor,
        ),
      ),
      title: Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
      trailing: Icon(CupertinoIcons.chevron_right, size: 15, color: skin.mutedInkColor),
      onTap: onTap,
    );
  }
}
