import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import '../screens/auth_screen.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/language.dart';
import '../widgets/common_widgets.dart';

/// Prompts a guest user to sign in before entering a cloud-synced / multiplayer
/// workflow (such as inviting friends, joining a shared kitchen, creating their
/// own synced kitchen, or hosting a meal event).
///
/// Returns `true` if the user is already signed in (or running in pure offline
/// local demo mode with no cloud backend configured), or if they complete sign-in
/// right now. Returns `false` if the guest chooses to keep browsing locally.
Future<bool> requireCloudAccount(
  BuildContext context, {
  required String title,
  required String message,
  IconData icon = CupertinoIcons.cloud_upload,
}) async {
  final state = AppStateScope.read(context);
  if (!state.isGuestMode) return true;

  final wantsSignIn = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetCtx) {
      final skin = sheetCtx.skin;
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: skin.accentSoftColor,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: skin.accentColor.withValues(alpha: 0.28)),
                  ),
                  child: Icon(icon, color: skin.accentColor, size: 24),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: skin.inkColor,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  color: skin.secondaryInkColor,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 20),
              PrimaryPillButton(
                label: copyFor(sheetCtx, 'Sign in / Sign up', '登录 / 注册'),
                onPressed: () => Navigator.of(sheetCtx).pop(true),
              ),
              const SizedBox(height: 8),
              GhostPillButton(
                label: copyFor(sheetCtx, 'Keep exploring as guest', '先继续游客体验'),
                onPressed: () => Navigator.of(sheetCtx).pop(false),
              ),
            ],
          ),
        ),
      );
    },
  );

  if (wantsSignIn != true || !context.mounted) return false;
  final signedIn = await pushCupertino<bool>(
    context,
    AuthScreen(promptTitle: title, promptSubtitle: message),
  );
  if (signedIn == true) return true;
  if (!context.mounted) return false;
  return !AppStateScope.read(context).isGuestMode;
}

/// Compact non-intrusive banner shown while browsing in Guest Preview Mode.
class GuestModeBanner extends StatelessWidget {
  final VoidCallback onSignInTap;

  const GuestModeBanner({super.key, required this.onSignInTap});

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      radius: 14,
      color: skin.accentSoftColor.withValues(alpha: 0.65),
      child: Row(
        children: [
          Icon(CupertinoIcons.sparkles, size: 17, color: skin.accentColor),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  copyFor(context, 'Guest preview', '游客体验中'),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: skin.inkColor,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  copyFor(
                    context,
                    'Sign in to sync across devices & invite family',
                    '数据暂存本地，登录后可云端同步与邀请亲友',
                  ),
                  style: TextStyle(
                    fontSize: 12,
                    color: skin.secondaryInkColor,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          CupertinoButton(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            minimumSize: const Size(0, 32),
            color: skin.primaryButtonBg,
            borderRadius: BorderRadius.circular(999),
            onPressed: onSignInTap,
            child: Text(
              copyFor(context, 'Sign in', '去登录'),
              style: TextStyle(
                color: skin.primaryButtonFg,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
