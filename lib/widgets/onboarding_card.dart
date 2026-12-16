import '../utils/language.dart';
import 'package:cupertino_ui/cupertino_ui.dart';
import '../theme/app_theme.dart';
import 'common_widgets.dart';

class OnboardingProgress {
  final bool hasOwnKitchen;
  final bool hasDish;
  final bool hasFriend;
  final bool hasOrder;

  const OnboardingProgress({
    required this.hasOwnKitchen,
    required this.hasDish,
    required this.hasFriend,
    required this.hasOrder,
  });

  int get doneCount =>
      (hasOwnKitchen ? 1 : 0) + (hasDish ? 1 : 0) + (hasFriend ? 1 : 0) + (hasOrder ? 1 : 0);
  bool get allDone => doneCount == 4;
}

/// Concise, skippable 4-step first-time checklist for opening a private bistro.
class OnboardingGuideCard extends StatelessWidget {
  final OnboardingProgress progress;
  final VoidCallback onCreateKitchen;
  final VoidCallback onAddDish;
  final VoidCallback onInviteFriend;
  final VoidCallback onPlaceOrder;
  final VoidCallback onDismiss;

  const OnboardingGuideCard({
    super.key,
    required this.progress,
    required this.onCreateKitchen,
    required this.onAddDish,
    required this.onInviteFriend,
    required this.onPlaceOrder,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    if (progress.allDone) return const SizedBox.shrink();

    return AppCard(
      color: AppColors.surface,
      border: Border.all(color: AppColors.primaryBorder, width: 0.9),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: AppColors.oliveSoft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  copyFor(context, 'Get started · ${progress.doneCount}/4', '开店指南 ${progress.doneCount}/4'),
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.olive,
                  ),
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: onDismiss,
                child: Text(
                  copyFor(context, 'Skip', '跳过引导'),
                  style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            copyFor(context, 'Open a kitchen just for friends', '开一家只招待亲友的小餐馆'),
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
          ),
          const SizedBox(height: 10),
          _stepRow(copyFor(context, '1. Create your kitchen', '1. 创建我的私人小馆'), progress.hasOwnKitchen, onCreateKitchen),
          _stepRow(copyFor(context, '2. Pick dishes from common library', '2. 从常见菜库批量加菜'), progress.hasDish, onAddDish),
          _stepRow(copyFor(context, '3. Invite a friend', '3. 邀请第一位好友来串门'), progress.hasFriend, onInviteFriend),
          _stepRow(copyFor(context, '4. Place your first order', '4. 完成第一次点餐体验'), progress.hasOrder, onPlaceOrder),
        ],
      ),
    );
  }

  Widget _stepRow(String label, bool done, VoidCallback onTap) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: done ? null : onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(
              done ? CupertinoIcons.checkmark_circle_fill : CupertinoIcons.circle,
              size: 18,
              color: done ? AppColors.olive : AppColors.textMuted,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: done ? FontWeight.w500 : FontWeight.w600,
                  color: done ? AppColors.textMuted : AppColors.textPrimary,
                  decoration: done ? TextDecoration.lineThrough : null,
                ),
              ),
            ),
            if (!done)
              const Icon(CupertinoIcons.chevron_right, size: 14, color: AppColors.textMuted),
          ],
        ),
      ),
    );
  }
}
