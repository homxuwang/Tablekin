import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/language.dart';
import '../widgets/common_widgets.dart';
import '../widgets/sticker_art.dart';

enum UserGuideTrack { chef, diner }

class _GuideStepData {
  final String badgeZh;
  final String badgeEn;
  final String titleZh;
  final String titleEn;
  final String descZh;
  final String descEn;
  final List<String> tipsZh;
  final List<String> tipsEn;
  final IconData icon;
  final String previewTitleZh;
  final String previewTitleEn;
  final List<String> previewChipsZh;
  final List<String> previewChipsEn;

  const _GuideStepData({
    required this.badgeZh,
    required this.badgeEn,
    required this.titleZh,
    required this.titleEn,
    required this.descZh,
    required this.descEn,
    required this.tipsZh,
    required this.tipsEn,
    required this.icon,
    required this.previewTitleZh,
    required this.previewTitleEn,
    required this.previewChipsZh,
    required this.previewChipsEn,
  });
}

const List<_GuideStepData> _chefSteps = [
  _GuideStepData(
    badgeZh: '开厨房 · 第 1 步',
    badgeEn: 'Kitchen · Step 1',
    titleZh: '开一家只招待亲友的小厨房',
    titleEn: 'Create your private kitchen',
    descZh: '去「下厨」页点右上角「＋」，给厨房起个名字、选一套喜欢的菜单风格就能开张。',
    descEn: 'Tap "+" in the Kitchen tab, name your table, and pick a cozy menu style.',
    tipsZh: [
      '厨房默认只对受邀亲友可见，不会公开暴露',
      '可以随时切换「营业中 / 仅预约 / 休息中」状态',
    ],
    tipsEn: [
      'Private by default — only invited friends and family can see it',
      'Update open hours or status anytime with one tap',
    ],
    icon: CupertinoIcons.house_fill,
    previewTitleZh: '下厨 → 右上角「＋」新建厨房',
    previewTitleEn: 'Kitchen → Tap "+" to create',
    previewChipsZh: ['起个温暖的店名', '挑一套菜单主题', '支持传厨房封面'],
    previewChipsEn: ['Name your kitchen', 'Pick a theme', 'Optional cover photo'],
  ),
  _GuideStepData(
    badgeZh: '开厨房 · 第 2 步',
    badgeEn: 'Kitchen · Step 2',
    titleZh: '从常见菜库一键批量加菜',
    titleEn: 'Add common dishes in one tap',
    descZh: '不用一道一道手打！建好厨房后点「从常见菜库加菜」，中餐、海鲜、西餐、烘焙等近 300 道菜直接勾选。',
    descEn: 'Skip manual typing! Pick from 280+ curated Chinese, seafood, Western & baking favorites.',
    tipsZh: [
      '支持按菜系全选或搜索菜名，一次最多批量导入 50 道',
      '系统会自动建好「家常热菜 / 西餐 / 烘焙」等分类，之后再慢慢补充照片',
    ],
    tipsEn: [
      'Search or select whole cuisines — add up to 50 dishes at once',
      'Categories and flavor tags are organized automatically',
    ],
    icon: CupertinoIcons.square_list_fill,
    previewTitleZh: '管理 → 菜品 → 从常见菜库加菜',
    previewTitleEn: 'Manage → Dishes → Common Dishes',
    previewChipsZh: ['中餐家常', '川湘下饭', '西餐意面', '烘焙甜点'],
    previewChipsEn: ['Chinese Home', 'Spicy', 'Western & Pasta', 'Baking'],
  ),
  _GuideStepData(
    badgeZh: '开厨房 · 第 3 步',
    badgeEn: 'Kitchen · Step 3',
    titleZh: '发个链接或邀请码给亲友',
    titleEn: 'Share a link or invite code',
    descZh: '点厨房卡片里的「成员」或「分享卡」，发给家人朋友，对方打开链接免下载也能点菜。',
    descEn: 'Send an invite code or web ordering link — friends can order even without installing.',
    tipsZh: [
      '邀请码支持设置有效期，随时可以撤销或重置',
      '家人如果不会用手机，也可以在「成员」里代为登记忌口',
    ],
    tipsEn: [
      'Set expiry or revoke links anytime for full privacy',
      'Track family allergies and preferences right in Members',
    ],
    icon: CupertinoIcons.paperplane_fill,
    previewTitleZh: '厨房卡片 → 成员 / 分享卡',
    previewTitleEn: 'Kitchen Card → People / Share',
    previewChipsZh: ['生成邀请码', '免下载网页点菜', '导出精致菜单卡'],
    previewChipsEn: ['Invite code', 'Web ordering link', 'Shareable menu card'],
  ),
  _GuideStepData(
    badgeZh: '开厨房 · 第 4 步',
    badgeEn: 'Kitchen · Step 4',
    titleZh: '轻松接单、备菜与买菜',
    titleEn: 'Accept orders & prep smoothly',
    descZh: '亲友下单后会在「接单 / 订单」页提醒你，确认接单后可一键汇总今天要买的食材。',
    descEn: 'Get notified when friends order, confirm the meal time, and view your prep list.',
    tipsZh: [
      '点「开始做菜 / 已出餐」时，亲友端会自动看到最新进度',
      '多人聚餐还能直接发起「多人饭局」，一起投票和分工带菜',
    ],
    tipsEn: [
      'Guests see live status as you start cooking and serve',
      'Use Gatherings to poll menus and split potluck dishes',
    ],
    icon: CupertinoIcons.flame_fill,
    previewTitleZh: '订单 / 接单 → 确认接单 → 备菜清单',
    previewTitleEn: 'Orders → Accept → Prep & Shopping',
    previewChipsZh: ['一键接单', '实时出餐进度', '自动汇总买菜清单'],
    previewChipsEn: ['1-tap accept', 'Live progress', 'Smart shopping list'],
  ),
];

const List<_GuideStepData> _dinerSteps = [
  _GuideStepData(
    badgeZh: '点菜 · 第 1 步',
    badgeEn: 'Order · Step 1',
    titleZh: '输入邀请码加入亲友厨房',
    titleEn: 'Join a friend’s kitchen',
    descZh: '在「逛厨房」页点「加入厨房」，粘贴亲友发来的邀请码或链接，就能看到对方的小馆。',
    descEn: 'Tap "Join kitchen" in Explore and enter your friend’s invite code or link.',
    tipsZh: [
      '还没收到邀请码？可以先逛内置示例厨房，提前体验点菜流程',
      '加入过的厨房会自动保留在首页，下次一秒就能「再点」',
    ],
    tipsEn: [
      'No code yet? Browse the sample kitchen right away to try it out',
      'Joined kitchens stay pinned in Explore for quick repeat ordering',
    ],
    icon: CupertinoIcons.ticket_fill,
    previewTitleZh: '逛厨房 → 加入厨房 → 输入邀请码',
    previewTitleEn: 'Explore → Join kitchen → Enter code',
    previewChipsZh: ['支持粘贴链接', '自动识别邀请码', '一次加入随时再点'],
    previewChipsEn: ['Paste link', 'Auto-detect code', 'Quick repeat order'],
  ),
  _GuideStepData(
    badgeZh: '点菜 · 第 2 步',
    badgeEn: 'Order · Step 2',
    titleZh: '逛菜单、选菜并写口味备注',
    titleEn: 'Browse dishes & add to basket',
    descZh: '点进厨房像逛私房菜单一样按分类挑选，点「＋」加入餐篮，还能给大厨留忌口备注。',
    descEn: 'Browse categories and signature dishes, tap "+" to add, and leave spice or allergy notes.',
    tipsZh: [
      '点菜品卡片可看详细简介、口味标签与历史餐桌回忆',
      '想吃的菜不在菜单上？可以放进「想吃池」许愿给大厨看',
    ],
    tipsEn: [
      'Tap any dish for description, flavor tags and past memories',
      'Craving something else? Drop a request in the Wish Pool',
    ],
    icon: CupertinoIcons.bag_fill,
    previewTitleZh: '点进厨房 → 点「＋」加菜 → 打开餐篮',
    previewTitleEn: 'Open kitchen → Tap "+" → Review basket',
    previewChipsZh: ['按分类筛选', '少辣 / 不加香菜备注', '想吃池许愿'],
    previewChipsEn: ['Filter by category', 'Dietary notes', 'Wish pool'],
  ),
  _GuideStepData(
    badgeZh: '点菜 · 第 3 步',
    badgeEn: 'Order · Step 3',
    titleZh: '提交点单，坐等开饭',
    titleEn: 'Send your order & track progress',
    descZh: '选好预计用餐时间和人数提交后，在「订单」里随时查看大厨接单与出餐进度。',
    descEn: 'Pick meal time and guest count, submit, and follow updates in Orders.',
    tipsZh: [
      '支持提前预约周末晚饭，方便大厨提前买菜备料',
      '吃完后还可以拍张餐桌合影，留进专属美食回忆录',
    ],
    tipsEn: [
      'Schedule dinner in advance so the chef can shop ahead',
      'Capture table moments in your shared Food Memories',
    ],
    icon: CupertinoIcons.checkmark_seal_fill,
    previewTitleZh: '确认点单 → 在「订单」看做菜进度',
    previewTitleEn: 'Send order → Track status in Orders',
    previewChipsZh: ['预约用餐时间', '待接单 → 制作中 → 已出餐', '记录餐桌回忆'],
    previewChipsEn: ['Pick meal time', 'Live cooking status', 'Save memories'],
  ),
];

/// Interactive step-by-step new user walkthrough for both opening a kitchen and ordering.
/// Shown once right after first-launch role selection (skippable), and reopenable anytime.
class UserGuideScreen extends StatefulWidget {
  final UserGuideTrack? initialTrack;
  final bool onboardingMode;

  const UserGuideScreen({
    super.key,
    this.initialTrack,
    this.onboardingMode = false,
  });

  @override
  State<UserGuideScreen> createState() => _UserGuideScreenState();
}

class _UserGuideScreenState extends State<UserGuideScreen> {
  late UserGuideTrack _track;
  final PageController _pageCtrl = PageController();
  int _pageIndex = 0;

  @override
  void initState() {
    super.initState();
    _track = widget.initialTrack ?? UserGuideTrack.chef;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.initialTrack != null) return;
      final role = AppStateScope.read(context).roleMode;
      final preferred =
          role == AppRoleMode.diner ? UserGuideTrack.diner : UserGuideTrack.chef;
      if (preferred != _track) {
        setState(() => _track = preferred);
      }
    });
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  List<_GuideStepData> get _steps =>
      _track == UserGuideTrack.chef ? _chefSteps : _dinerSteps;

  void _switchTrack(UserGuideTrack next) {
    if (_track == next) return;
    HapticFeedback.selectionClick();
    setState(() {
      _track = next;
      _pageIndex = 0;
    });
    if (_pageCtrl.hasClients) {
      _pageCtrl.jumpToPage(0);
    }
  }

  Future<void> _finish({UserGuideTrack? jumpToTrack}) async {
    HapticFeedback.selectionClick();
    final state = AppStateScope.read(context);
    if (widget.onboardingMode) {
      await state.completeGuide();
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop(jumpToTrack);
  }

  void _nextStep() {
    HapticFeedback.selectionClick();
    if (_pageIndex < _steps.length - 1) {
      _pageCtrl.nextPage(
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    } else {
      _finish(jumpToTrack: _track);
    }
  }

  void _prevStep() {
    if (_pageIndex <= 0) return;
    HapticFeedback.selectionClick();
    _pageCtrl.previousPage(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEn = !useChinese(context);
    String t(String en, String zh) => copyFor(context, en, zh);
    final skin = context.skin;
    final steps = _steps;
    final isLast = _pageIndex == steps.length - 1;

    return Scaffold(
      body: SkinPaperBackground(
        child: SafeArea(
          child: Column(
            children: [
              // Top bar: title / back / skip
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 12, 6),
                child: Row(
                  children: [
                    if (!widget.onboardingMode)
                      CupertinoButton(
                        padding: const EdgeInsets.only(right: 8),
                        minimumSize: const Size(32, 32),
                        onPressed: () => Navigator.of(context).pop(),
                        child: Icon(CupertinoIcons.back, size: 22, color: skin.inkColor),
                      ),
                    Expanded(
                      child: Text(
                        t('Quick Start Guide', '新手使用指引'),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: skin.inkColor,
                        ),
                      ),
                    ),
                    CupertinoButton(
                      key: const ValueKey('guide.skip'),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      minimumSize: const Size(0, 32),
                      onPressed: () => _finish(),
                      child: Text(
                        widget.onboardingMode ? t('Skip', '跳过') : t('Close', '关闭'),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                          color: skin.secondaryInkColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Track switcher: 开厨房指南 | 点菜指南
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: CupertinoSlidingSegmentedControl<UserGuideTrack>(
                    backgroundColor: skin.segmentedTrackColor,
                    thumbColor: skin.segmentedThumbColor,
                    groupValue: _track,
                    children: {
                      UserGuideTrack.chef: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Text(
                          t('Open a Kitchen (4)', '怎么开厨房 · 4步'),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: skin.inkColor,
                          ),
                        ),
                      ),
                      UserGuideTrack.diner: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: Text(
                          t('Order Food (3)', '怎么去点菜 · 3步'),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: skin.inkColor,
                          ),
                        ),
                      ),
                    },
                    onValueChanged: (v) {
                      if (v != null) _switchTrack(v);
                    },
                  ),
                ),
              ),

              // Segmented progress bar
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 22),
                child: Row(
                  children: [
                    for (var i = 0; i < steps.length; i++) ...[
                      Expanded(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          height: 4,
                          decoration: BoxDecoration(
                            color: i <= _pageIndex
                                ? skin.accentColor
                                : skin.cardBorderColor.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(999),
                          ),
                        ),
                      ),
                      if (i < steps.length - 1) const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),

              // Swipeable step cards
              Expanded(
                child: PageView.builder(
                  controller: _pageCtrl,
                  itemCount: steps.length,
                  onPageChanged: (idx) => setState(() => _pageIndex = idx),
                  itemBuilder: (context, index) => _buildStepPage(
                    steps[index],
                    index: index,
                    total: steps.length,
                    isEn: isEn,
                    skin: skin,
                  ),
                ),
              ),

              // Bottom navigation controls
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        if (_pageIndex > 0) ...[
                          SizedBox(
                            width: 96,
                            child: GhostPillButton(
                              label: t('Back', '上一步'),
                              onPressed: _prevStep,
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: PrimaryPillButton(
                            key: const ValueKey('guide.next'),
                            label: isLast
                                ? (_track == UserGuideTrack.chef
                                    ? t('Start my kitchen', '开始开我的厨房')
                                    : t('Start exploring menus', '去逛厨房点菜'))
                                : t('Next step', '下一步'),
                            icon: isLast
                                ? CupertinoIcons.arrow_right_circle_fill
                                : CupertinoIcons.arrow_right,
                            onPressed: _nextStep,
                          ),
                        ),
                      ],
                    ),
                    if (isLast) ...[
                      const SizedBox(height: 8),
                      CupertinoButton(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        minimumSize: const Size(0, 28),
                        onPressed: () => _switchTrack(
                          _track == UserGuideTrack.chef
                              ? UserGuideTrack.diner
                              : UserGuideTrack.chef,
                        ),
                        child: Text(
                          _track == UserGuideTrack.chef
                              ? t('Also see how to order food →', '顺便看看「怎么去点菜」 →')
                              : t('Also see how to open a kitchen →', '顺便看看「怎么开厨房」 →'),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: skin.accentColor,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepPage(
    _GuideStepData step, {
    required int index,
    required int total,
    required bool isEn,
    required AppSkinData skin,
  }) {
    final badge = isEn ? step.badgeEn : step.badgeZh;
    final title = isEn ? step.titleEn : step.titleZh;
    final desc = isEn ? step.descEn : step.descZh;
    final tips = isEn ? step.tipsEn : step.tipsZh;
    final previewTitle = isEn ? step.previewTitleEn : step.previewTitleZh;
    final previewChips = isEn ? step.previewChipsEn : step.previewChipsZh;

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
      children: [
        // Visual interactive step illustration card
        AppCard(
          padding: const EdgeInsets.all(20),
          radius: 20,
          child: Column(
            children: [
              Container(
                width: 66,
                height: 66,
                decoration: BoxDecoration(
                  color: skin.accentSoftColor,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: skin.accentColor.withValues(alpha: 0.25),
                    width: 1,
                  ),
                ),
                child: Icon(step.icon, size: 32, color: skin.accentColor),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: skin.surfaceSoftColor,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: skin.cardBorderColor, width: 0.7),
                ),
                child: Text(
                  previewTitle,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: skin.inkColor,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 7,
                runSpacing: 7,
                children: [
                  for (final chip in previewChips)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: skin.surfaceColor,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: skin.pillBorderColor, width: 0.8),
                      ),
                      child: Text(
                        chip,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: skin.secondaryInkColor,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Step badge & title
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: skin.accentSoftColor,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                badge,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: skin.accentColor,
                ),
              ),
            ),
            const Spacer(),
            Text(
              '${index + 1} / $total',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: skin.mutedInkColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          title,
          style: TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
            color: skin.inkColor,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          desc,
          style: TextStyle(
            fontSize: 14.5,
            height: 1.55,
            color: skin.secondaryInkColor,
          ),
        ),
        const SizedBox(height: 16),

        // Actionable bullet tips
        for (final tip in tips) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Icon(
                    CupertinoIcons.checkmark_circle_fill,
                    size: 16,
                    color: skin.accentColor,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    tip,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: skin.inkColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
