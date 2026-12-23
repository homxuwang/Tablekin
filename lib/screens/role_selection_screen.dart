import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/language.dart';
import '../widgets/common_widgets.dart';
import '../widgets/nosh_journal_widgets.dart';
import '../widgets/sticker_art.dart';
import '../widgets/ux_improvement_sheet.dart';

/// Minimalist first-launch role picker so users start with the exact tabs they need.
/// One tap enters immediately; can be skipped or changed anytime in Profile.
class RoleSelectionScreen extends StatelessWidget {
  const RoleSelectionScreen({super.key});

  Future<void> _select(BuildContext context, AppRoleMode mode, {bool skipGuide = false}) async {
    final state = AppStateScope.read(context);
    if (state.roleChosen) return;
    HapticFeedback.selectionClick();
    await state.setRoleMode(
      mode,
      jumpToDefaultTab: true,
      markGuideCompleted: skipGuide,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final skin = context.skin;
    return Scaffold(
      body: SkinPaperBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 32),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const LanguageDropdownPill(
                    key: ValueKey('role.language.picker'),
                  ),
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    minimumSize: const Size(0, 32),
                    onPressed: () => _select(context, AppRoleMode.both, skipGuide: true),
                    child: Text(
                      copyFor(context, 'Skip', '跳过'),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: skin.secondaryInkColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              // Compact die-cut sticker trio preview
              SizedBox(
                height: 76,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Transform.rotate(
                      angle: -0.09,
                      child: const DishStickerHero(
                        dishName: '巴斯克芝士蛋糕',
                        tags: ['烘焙'],
                        size: 56,
                        showHalo: false,
                        showSparkles: false,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Transform.translate(
                      offset: const Offset(0, -6),
                      child: const DishStickerHero(
                        dishName: '红烧肉',
                        tags: ['家常'],
                        size: 66,
                        showHalo: false,
                        showSparkles: false,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Transform.rotate(
                      angle: 0.08,
                      child: const DishStickerHero(
                        dishName: '牛油果沙拉',
                        tags: ['沙拉'],
                        size: 56,
                        showHalo: false,
                        showSparkles: false,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: skin.accentSoftColor,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      copyFor(context, 'Tablejo', '一桌人 · Tablejo'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: skin.accentColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                copyFor(context, 'How will you use Tablejo?', '先选一个使用身份吧'),
                style: TextStyle(
                  fontSize: 27,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                  color: skin.inkColor,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                copyFor(
                  context,
                  'You can switch anytime in Profile.',
                  '之后随时可在「我的」里切换。',
                ),
                style: TextStyle(
                  fontSize: 14,
                  color: skin.secondaryInkColor,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),

              _RoleChoiceCard(
                key: const ValueKey('role.choice.diner'),
                icon: CupertinoIcons.compass_fill,
                title: copyFor(context, 'I want to order food', '我来点菜'),
                subtitle: copyFor(
                  context,
                  'Browse family & friends kitchens, pick dishes, and track progress.',
                  '逛亲友厨房、挑想吃的菜、看做菜进度',
                ),
                onTap: () => _select(context, AppRoleMode.diner),
              ),
              const SizedBox(height: 12),

              _RoleChoiceCard(
                key: const ValueKey('role.choice.chef'),
                icon: CupertinoIcons.flame_fill,
                title: copyFor(context, 'I run the kitchen', '我要下厨'),
                subtitle: copyFor(
                  context,
                  'Manage dishes, pantry & shopping list, and accept orders.',
                  '打理菜谱与食材、备菜采购、接收亲友点单',
                ),
                onTap: () => _select(context, AppRoleMode.chef),
              ),
              const SizedBox(height: 12),

              _RoleChoiceCard(
                key: const ValueKey('role.choice.both'),
                icon: CupertinoIcons.house_fill,
                title: copyFor(context, 'Both — cook & order', '都要（推荐）'),
                subtitle: copyFor(
                  context,
                  'Cook for loved ones and order from friends.',
                  '既给家人掌勺做饭，也去亲友厨房点菜',
                ),
                recommended: true,
                onTap: () => _select(context, AppRoleMode.both),
              ),
              const SizedBox(height: 18),
              AppCard(
                key: const ValueKey('role.ux_plan.card'),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => showUxImprovementPlanSheet(context),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    copyFor(context, 'UX Improvement Program', '加入用户体验改进计划'),
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: skin.inkColor,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  copyFor(context, 'Details', '了解详情'),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: skin.accentColor,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              copyFor(
                                context,
                                'Share anonymous usage habits to help us improve. No recipes or photos.',
                                '匿名上传功能使用习惯与偏好，绝不含菜谱与照片，随时可关闭',
                              ),
                              style: TextStyle(
                                fontSize: 12,
                                color: skin.secondaryInkColor,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    CupertinoSwitch(
                      key: const ValueKey('role.ux_plan.switch'),
                      value: state.analyticsOptIn,
                      activeTrackColor: skin.switchActiveColor,
                      inactiveTrackColor: skin.switchInactiveColor,
                      onChanged: (v) {
                        HapticFeedback.selectionClick();
                        state.setAnalyticsOptIn(v);
                      },
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleChoiceCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool recommended;
  final VoidCallback onTap;

  const _RoleChoiceCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.recommended = false,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return AppCard(
      padding: const EdgeInsets.all(16),
      border: recommended
          ? Border.all(color: skin.accentColor, width: skin.isSticker ? 2.0 : 1.3)
          : null,
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: recommended ? skin.accentSoftColor : skin.surfaceSoftColor,
              borderRadius: BorderRadius.circular(13),
              border: skin.isSticker
                  ? Border.all(color: skin.pillBorderColor, width: 1.2)
                  : null,
            ),
            child: Icon(
              icon,
              size: 21,
              color: recommended ? skin.accentColor : skin.inkColor,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    color: skin.inkColor,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    color: skin.secondaryInkColor,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(CupertinoIcons.chevron_right, size: 15, color: skin.mutedInkColor),
        ],
      ),
    );
  }
}
