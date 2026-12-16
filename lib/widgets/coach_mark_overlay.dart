import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/language.dart';

enum CoachMarkTrack { chef, diner }

/// Shared GlobalKey anchors on real interactive widgets across the live app UI.
class CoachMarkAnchors {
  CoachMarkAnchors._();

  // Diner track anchors (HomeScreen & RootShell)
  static final GlobalKey homeJoinKitchen = GlobalKey(debugLabel: 'coach.home.join');
  static final GlobalKey homeKitchenList = GlobalKey(debugLabel: 'coach.home.kitchens');
  static final GlobalKey navOrdersTab = GlobalKey(debugLabel: 'coach.nav.orders');

  // Chef track anchors (ChefScreen & RootShell)
  static final GlobalKey chefNewKitchen = GlobalKey(debugLabel: 'coach.chef.newKitchen');
  static final GlobalKey chefKitchenArea = GlobalKey(debugLabel: 'coach.chef.kitchenArea');
  static final GlobalKey chefShareRow = GlobalKey(debugLabel: 'coach.chef.shareRow');
}

class _CoachStep {
  final int requiredTabIndex;
  final GlobalKey targetKey;
  final GlobalKey? fallbackKey;
  final String badgeZh;
  final String badgeEn;
  final String titleZh;
  final String titleEn;
  final String bodyZh;
  final String bodyEn;
  final EdgeInsets padding;
  final double borderRadius;

  const _CoachStep({
    required this.requiredTabIndex,
    required this.targetKey,
    this.fallbackKey,
    required this.badgeZh,
    required this.badgeEn,
    required this.titleZh,
    required this.titleEn,
    required this.bodyZh,
    required this.bodyEn,
    this.padding = const EdgeInsets.all(6),
    this.borderRadius = 16,
  });
}

final List<_CoachStep> _chefCoachSteps = [
  _CoachStep(
    requiredTabIndex: 1,
    targetKey: CoachMarkAnchors.chefNewKitchen,
    badgeZh: '开厨房 · 第 1 / 4 步',
    badgeEn: 'Kitchen · 1 / 4',
    titleZh: '点这里新建你的私人厨房',
    titleEn: 'Tap here to open your kitchen',
    bodyZh: '起个小馆名字、挑一套菜单主题就能开张，默认仅受邀亲友可见。',
    bodyEn: 'Name your table and pick a style. Only invited friends & family can see it.',
    padding: const EdgeInsets.all(6),
    borderRadius: 999,
  ),
  _CoachStep(
    requiredTabIndex: 1,
    targetKey: CoachMarkAnchors.chefKitchenArea,
    fallbackKey: CoachMarkAnchors.chefNewKitchen,
    badgeZh: '开厨房 · 第 2 / 4 步',
    badgeEn: 'Kitchen · 2 / 4',
    titleZh: '从近 300 道常见菜一键加菜',
    titleEn: 'Build your menu in seconds',
    bodyZh: '进入厨房「管理 → 菜品」可从常见菜库按菜系搜索或批量勾选，还能用「今日可做」快速勾选今天供应的菜。',
    bodyEn: 'Open Manage → Dishes to pick from 290+ curated dishes and toggle Today’s Menu.',
    padding: const EdgeInsets.all(6),
    borderRadius: 18,
  ),
  _CoachStep(
    requiredTabIndex: 1,
    targetKey: CoachMarkAnchors.chefShareRow,
    fallbackKey: CoachMarkAnchors.chefKitchenArea,
    badgeZh: '开厨房 · 第 3 / 4 步',
    badgeEn: 'Kitchen · 3 / 4',
    titleZh: '分享链接或邀请码给亲友',
    titleEn: 'Share a link with friends',
    bodyZh: '点「成员」或「分享卡」生成专属链接和邀请码，亲友打开链接免下载也能直接点菜。',
    bodyEn: 'Tap People or Share to send an invite code or web link—no install needed.',
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    borderRadius: 14,
  ),
  _CoachStep(
    requiredTabIndex: 1,
    targetKey: CoachMarkAnchors.navOrdersTab,
    badgeZh: '开厨房 · 第 4 / 4 步',
    badgeEn: 'Kitchen · 4 / 4',
    titleZh: '在这里接单与看买菜清单',
    titleEn: 'Accept orders & prep here',
    bodyZh: '亲友下单后会在这里显示红点提醒，点「开始做」并一键汇总今天要买的食材。',
    bodyEn: 'Incoming orders show up here with live status and an automatic shopping list.',
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    borderRadius: 14,
  ),
];

final List<_CoachStep> _dinerCoachSteps = [
  _CoachStep(
    requiredTabIndex: 0,
    targetKey: CoachMarkAnchors.homeJoinKitchen,
    badgeZh: '去点菜 · 第 1 / 3 步',
    badgeEn: 'Order · 1 / 3',
    titleZh: '点这里加入亲友的厨房',
    titleEn: 'Tap here to join a kitchen',
    bodyZh: '输入亲友发来的邀请码或直接粘贴链接，就能看到对方的小馆菜单。',
    bodyEn: 'Enter an invite code or paste a link from your friend to unlock their menu.',
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
    borderRadius: 999,
  ),
  _CoachStep(
    requiredTabIndex: 0,
    targetKey: CoachMarkAnchors.homeKitchenList,
    fallbackKey: CoachMarkAnchors.homeJoinKitchen,
    badgeZh: '去点菜 · 第 2 / 3 步',
    badgeEn: 'Order · 2 / 3',
    titleZh: '点进厨房逛菜单、收藏与加篮',
    titleEn: 'Browse dishes & fill your basket',
    bodyZh: '点任意厨房进入菜单，点「＋」加入餐篮、点红心收藏常吃菜，提交时可写忌口与口味备注。',
    bodyEn: 'Open any kitchen to browse, favorite dishes, add to basket, and add dietary notes.',
    padding: const EdgeInsets.all(6),
    borderRadius: 18,
  ),
  _CoachStep(
    requiredTabIndex: 0,
    targetKey: CoachMarkAnchors.navOrdersTab,
    badgeZh: '去点菜 · 第 3 / 3 步',
    badgeEn: 'Order · 3 / 3',
    titleZh: '在这里追踪做菜进度与再来一单',
    titleEn: 'Track progress & reorder fast',
    bodyZh: '提交点单后可随时查看大厨接单与出餐状态，下次还能点「照这样再来一单」。',
    bodyEn: 'Follow live cooking updates and repeat past meals in one tap.',
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    borderRadius: 14,
  ),
];

/// Real-UI spotlight walkthrough overlay that punches a rounded cutout over
/// live buttons/sections and positions a concise callout bubble beside them.
class CoachMarkOverlay extends StatefulWidget {
  const CoachMarkOverlay({super.key});

  @override
  State<CoachMarkOverlay> createState() => _CoachMarkOverlayState();
}

class _CoachMarkOverlayState extends State<CoachMarkOverlay> {
  int _stepIndex = 0;
  CoachMarkTrack? _lastTrack;
  Rect? _targetRect;
  int _resolveToken = 0;

  List<_CoachStep> _stepsFor(CoachMarkTrack track) =>
      track == CoachMarkTrack.chef ? _chefCoachSteps : _dinerCoachSteps;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppStateScope.of(context);
    if (_lastTrack != state.coachMarkTrack) {
      _lastTrack = state.coachMarkTrack;
      _stepIndex = 0;
      _scheduleResolve();
    } else if (_targetRect == null) {
      _scheduleResolve();
    }
  }

  void _scheduleResolve() {
    final token = ++_resolveToken;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || token != _resolveToken) return;
      final state = AppStateScope.read(context);
      final steps = _stepsFor(state.coachMarkTrack);
      final safeIdx = _stepIndex.clamp(0, steps.length - 1);
      final step = steps[safeIdx];

      if (state.tabIndex != step.requiredTabIndex &&
          state.roleMode.visibleTabs.contains(step.requiredTabIndex)) {
        state.setTab(step.requiredTabIndex);
        await Future<void>.delayed(const Duration(milliseconds: 60));
        if (!mounted || token != _resolveToken) return;
      }

      Rect? rect = await _measureAnchor(step.targetKey, step.padding);
      if (rect == null && step.fallbackKey != null) {
        rect = await _measureAnchor(step.fallbackKey!, step.padding);
      }
      if (!mounted || token != _resolveToken) return;
      setState(() => _targetRect = rect);
    });
  }

  Future<Rect?> _measureAnchor(GlobalKey key, EdgeInsets pad) async {
    final ctx = key.currentContext;
    if (ctx == null) return null;
    try {
      final box = ctx.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize || !box.attached) return null;
      final media = MediaQuery.of(context);
      final topLeft = box.localToGlobal(Offset.zero);
      final rawRect = topLeft & box.size;

      // Scroll into view gently if the widget is outside the safe middle area
      final minVisibleY = media.padding.top + 12;
      final maxVisibleY = media.size.height - media.padding.bottom - 72;
      if (rawRect.top < minVisibleY || rawRect.bottom > maxVisibleY) {
        await Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 220),
          alignment: 0.35,
          curve: Curves.easeOutCubic,
        );
        if (!mounted) return null;
      }

      final refreshed = key.currentContext?.findRenderObject() as RenderBox?;
      if (refreshed == null || !refreshed.hasSize || !refreshed.attached) return null;
      final pos = refreshed.localToGlobal(Offset.zero);
      final r = pos & refreshed.size;
      // Clamp oversized list regions so the highlight stays focused and leaves room for tooltip
      final clampedHeight = r.height > media.size.height * 0.38
          ? media.size.height * 0.32
          : r.height;
      final focused = Rect.fromLTWH(r.left, r.top, r.width, clampedHeight);
      return Rect.fromLTRB(
        (focused.left - pad.left).clamp(6.0, media.size.width - 6.0),
        (focused.top - pad.top).clamp(media.padding.top + 4, media.size.height - 8.0),
        (focused.right + pad.right).clamp(6.0, media.size.width - 6.0),
        (focused.bottom + pad.bottom).clamp(media.padding.top + 8, media.size.height - 4.0),
      );
    } catch (_) {
      return null;
    }
  }

  void _next(AppState state) {
    HapticFeedback.selectionClick();
    final steps = _stepsFor(state.coachMarkTrack);
    if (_stepIndex < steps.length - 1) {
      setState(() {
        _stepIndex++;
        _targetRect = null;
      });
      _scheduleResolve();
    } else {
      state.finishCoachMark(skipped: false, step: _stepIndex + 1);
    }
  }

  void _prev() {
    if (_stepIndex <= 0) return;
    HapticFeedback.selectionClick();
    setState(() {
      _stepIndex--;
      _targetRect = null;
    });
    _scheduleResolve();
  }

  void _switchTrack(AppState state, CoachMarkTrack next) {
    HapticFeedback.selectionClick();
    setState(() {
      _stepIndex = 0;
      _targetRect = null;
      _lastTrack = next;
    });
    state.startCoachMark(next);
    _scheduleResolve();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final isEn = !useChinese(context);
    String t(String en, String zh) => copyFor(context, en, zh);
    final skin = context.skin;
    final media = MediaQuery.of(context);

    final steps = _stepsFor(state.coachMarkTrack);
    final idx = _stepIndex.clamp(0, steps.length - 1);
    final step = steps[idx];
    final isLast = idx == steps.length - 1;
    final canSwitchTrack = state.roleMode == AppRoleMode.both;
    final rect = _targetRect;

    // Decide whether tooltip goes below or above the highlighted cutout
    final screenH = media.size.height;
    final placeAbove = rect != null && rect.center.dy > screenH * 0.52;
    final double tooltipTop = rect == null
        ? screenH * 0.32
        : (placeAbove
            ? (rect.top - 220).clamp(media.padding.top + 16, screenH - 250)
            : (rect.bottom + 16).clamp(media.padding.top + 16, screenH - 250));

    return Positioned.fill(
      key: const ValueKey('coach.overlay'),
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          children: [
            // Full-screen spotlight scrim with crisp cutout & accent highlight frame
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _next(state),
                child: CustomPaint(
                  painter: _SpotlightScrimPainter(
                    holeRect: rect,
                    borderRadius: step.borderRadius,
                    accentColor: skin.accentColor,
                  ),
                ),
              ),
            ),

            // Positioned callout tooltip card pointing to the highlighted target
            AnimatedPositioned(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              left: 18,
              right: 18,
              top: placeAbove ? null : tooltipTop,
              bottom: placeAbove
                  ? (screenH - (rect.top - 14)).clamp(media.padding.bottom + 16, screenH - 120)
                  : null,
              child: Container(
                padding: const EdgeInsets.fromLTRB(18, 15, 18, 15),
                decoration: BoxDecoration(
                  color: skin.surfaceColor,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(
                    color: skin.accentColor.withValues(alpha: 0.45),
                    width: 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                          decoration: BoxDecoration(
                            color: skin.accentSoftColor,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            isEn ? step.badgeEn : step.badgeZh,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: skin.accentColor,
                            ),
                          ),
                        ),
                        const Spacer(),
                        if (canSwitchTrack)
                          GestureDetector(
                            key: const ValueKey('coach.switch_track'),
                            onTap: () => _switchTrack(
                              state,
                              state.coachMarkTrack == CoachMarkTrack.chef
                                  ? CoachMarkTrack.diner
                                  : CoachMarkTrack.chef,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              child: Text(
                                state.coachMarkTrack == CoachMarkTrack.chef
                                    ? t('Order guide', '看点菜指引')
                                    : t('Kitchen guide', '看开厨房指引'),
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: skin.accentColor,
                                ),
                              ),
                            ),
                          ),
                        GestureDetector(
                          key: const ValueKey('coach.skip'),
                          onTap: () {
                            HapticFeedback.selectionClick();
                            state.finishCoachMark(skipped: true, step: idx + 1);
                          },
                          child: Padding(
                            padding: const EdgeInsets.only(left: 6, top: 4, bottom: 4),
                            child: Text(
                              t('Skip', '跳过'),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: skin.secondaryInkColor,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      isEn ? step.titleEn : step.titleZh,
                      style: TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        color: skin.inkColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isEn ? step.bodyEn : step.bodyZh,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.5,
                        color: skin.secondaryInkColor,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        // Step dots
                        Row(
                          children: [
                            for (var i = 0; i < steps.length; i++) ...[
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 180),
                                width: i == idx ? 16 : 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  color: i == idx
                                      ? skin.accentColor
                                      : skin.cardBorderColor,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                              ),
                              if (i < steps.length - 1) const SizedBox(width: 5),
                            ],
                          ],
                        ),
                        const Spacer(),
                        if (idx > 0) ...[
                          CupertinoButton(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            minimumSize: const Size(0, 34),
                            onPressed: _prev,
                            child: Text(
                              t('Back', '上一步'),
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: skin.secondaryInkColor,
                              ),
                            ),
                          ),
                          const SizedBox(width: 6),
                        ],
                        CupertinoButton(
                          key: const ValueKey('coach.next'),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                          minimumSize: const Size(0, 34),
                          color: skin.primaryButtonBg,
                          borderRadius: BorderRadius.circular(999),
                          onPressed: () => _next(state),
                          child: Text(
                            isLast ? t('Got it', '知道了，开始用') : t('Next', '下一步'),
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: skin.primaryButtonFg,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SpotlightScrimPainter extends CustomPainter {
  final Rect? holeRect;
  final double borderRadius;
  final Color accentColor;

  _SpotlightScrimPainter({
    required this.holeRect,
    required this.borderRadius,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final full = Path()..addRect(Offset.zero & size);
    final scrimPaint = Paint()
      ..color = Colors.black.withValues(alpha: 0.62)
      ..style = PaintingStyle.fill;

    if (holeRect == null) {
      canvas.drawPath(full, scrimPaint);
      return;
    }

    final rrect = RRect.fromRectAndRadius(holeRect!, Radius.circular(borderRadius));
    final holePath = Path()..addRRect(rrect);
    final combined = Path.combine(PathOperation.difference, full, holePath);
    canvas.drawPath(combined, scrimPaint);

    // Outer subtle glow ring
    final glowPaint = Paint()
      ..color = accentColor.withValues(alpha: 0.35)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6.0;
    canvas.drawRRect(rrect.inflate(2), glowPaint);

    // Crisp highlight frame around target widget
    final borderPaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4;
    canvas.drawRRect(rrect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _SpotlightScrimPainter oldDelegate) {
    return oldDelegate.holeRect != holeRect ||
        oldDelegate.borderRadius != borderRadius ||
        oldDelegate.accentColor != accentColor;
  }
}
