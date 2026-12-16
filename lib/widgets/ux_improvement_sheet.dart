import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/language.dart';
import 'common_widgets.dart';

/// Shows a transparent disclosure & opt-in/opt-out sheet for the UX Improvement Program.
Future<void> showUxImprovementPlanSheet(BuildContext context) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (ctx) => const _UxImprovementPlanSheet(),
  );
}

class _UxImprovementPlanSheet extends StatelessWidget {
  const _UxImprovementPlanSheet();

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);
    final skin = context.skin;
    final optedIn = state.analyticsOptIn;
    String t(String en, String zh) => copyFor(context, en, zh);

    return Container(
      decoration: BoxDecoration(
        color: skin.canvasColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: skin.isSticker
            ? Border(
                top: BorderSide(color: skin.cardBorderColor, width: 1.8),
                left: BorderSide(color: skin.cardBorderColor, width: 1.8),
                right: BorderSide(color: skin.cardBorderColor, width: 1.8),
              )
            : null,
      ),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: skin.mutedInkColor.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: skin.accentSoftColor,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      CupertinoIcons.chart_bar_alt_fill,
                      size: 20,
                      color: skin.accentColor,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t('UX Improvement Program', '用户体验改进计划'),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: skin.inkColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          optedIn
                              ? t('Joined · Anonymous stats only', '已加入 · 仅上报匿名使用习惯')
                              : t('Off · No usage stats uploaded', '未加入 · 不上传任何使用习惯数据'),
                          style: TextStyle(
                            fontSize: 12.5,
                            color: optedIn ? skin.accentColor : skin.secondaryInkColor,
                            fontWeight: optedIn ? FontWeight.w600 : FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              AppCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(CupertinoIcons.checkmark_shield_fill, size: 16, color: skin.accentColor),
                        const SizedBox(width: 6),
                        Text(
                          t('What is anonymously collected', '开启后仅上报这些匿名数据'),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: skin.inkColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _bullet(
                      context,
                      t(
                        'Feature clicks, tab visits & session duration',
                        '功能使用频次、页面访问分布与单次停留时长',
                      ),
                    ),
                    _bullet(
                      context,
                      t(
                        'Role mode, UI skin, theme mode & guide completion',
                        '身份模式、界面皮肤、深浅主题与新手指引完成情况',
                      ),
                    ),
                    _bullet(
                      context,
                      t(
                        'App version & OS platform (auto-deleted after 90 days)',
                        '基础系统平台与 App 版本（数据 90 天后自动清理）',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              AppCard(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(CupertinoIcons.lock_shield_fill, size: 16, color: skin.secondaryInkColor),
                        const SizedBox(width: 6),
                        Text(
                          t('Never collected', '绝不收集以下私密内容'),
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: skin.inkColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _bullet(
                      context,
                      t(
                        'Your account, email, or device ad ID (uses a resettable random ID)',
                        '账号、邮箱与个人身份（仅使用可随时重置的随机匿名 ID）',
                      ),
                    ),
                    _bullet(
                      context,
                      t(
                        'Kitchen names, dish names, recipes, notes, or photos',
                        '厨房名称、菜品名称、菜谱步骤、备注与所有照片',
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              PrimaryPillButton(
                key: const ValueKey('ux_plan.sheet.toggle'),
                label: optedIn
                    ? t('Turn off & clear anonymous ID', '退出计划并清除本机匿名标识')
                    : t('Join UX Improvement Program', '同意并加入用户体验改进计划'),
                onPressed: () async {
                  HapticFeedback.selectionClick();
                  final next = !optedIn;
                  await state.setAnalyticsOptIn(next);
                  if (!context.mounted) return;
                  Navigator.of(context).pop();
                  showAppToast(
                    context,
                    next
                        ? t('Joined UX Improvement Program — thank you!', '已加入用户体验改进计划，感谢支持')
                        : t('Turned off and cleared anonymous ID', '已退出计划，并清除本机匿名标识'),
                  );
                },
              ),
              const SizedBox(height: 8),
              Center(
                child: CupertinoButton(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(
                    t('Close', '关闭'),
                    style: TextStyle(
                      fontSize: 13.5,
                      color: skin.secondaryInkColor,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bullet(BuildContext context, String text) {
    final skin = context.skin;
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              width: 4.5,
              height: 4.5,
              decoration: BoxDecoration(
                color: skin.mutedInkColor,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12.5,
                color: skin.secondaryInkColor,
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
