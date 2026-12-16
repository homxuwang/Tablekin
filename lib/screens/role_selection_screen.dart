import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../utils/language.dart';
import '../widgets/common_widgets.dart';
import '../widgets/sticker_art.dart';

/// Minimalist first-launch role picker so users start with the exact tabs they need.
/// One tap enters immediately; can be skipped or changed anytime in Profile.
class RoleSelectionScreen extends StatelessWidget {
  const RoleSelectionScreen({super.key});

  Future<void> _select(BuildContext context, AppRoleMode mode, {bool showHint = true}) async {
    final state = AppStateScope.read(context);
    if (state.roleChosen) return;
    HapticFeedback.selectionClick();
    if (showHint) {
      final hint = switch (mode) {
        AppRoleMode.diner => copyFor(context, 'Tap Join kitchen to enter an invite code.', '点「加入厨房」输入邀请码，就能看菜单。'),
        AppRoleMode.chef => copyFor(context, 'Tap + to create a kitchen and add dishes.', '点右上角「＋」新建厨房，再添加菜品。'),
        AppRoleMode.both => copyFor(context, 'Order in Explore and edit menus in Kitchen.', '在「逛厨房」点菜，去「下厨」管理菜单。'),
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(hint, style: TextStyle(fontFamily: Theme.of(context).textTheme.bodyMedium?.fontFamily)),
          duration: const Duration(seconds: 3),
        ),
      );
    }
    await state.setRoleMode(mode, jumpToDefaultTab: true);
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    return Scaffold(
      body: SkinPaperBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 32),
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  CupertinoButton(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    minimumSize: const Size(0, 32),
                    onPressed: () => _select(context, AppRoleMode.both, showHint: false),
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
              const SizedBox(height: 12),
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
                  'We will tailor your tabs to match. You can switch anytime in Profile.',
                  '我们会为你匹配更清爽的底部菜单，之后随时可在「我的」里一键切换。',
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
                  'Browse family & friends kitchens, pick dishes, and track order progress.',
                  '逛亲友的厨房菜单、点想吃的菜、实时看大厨做菜进度',
                ),
                tabsPreview: copyFor(context, 'Explore · Orders · Profile', '底部菜单：逛厨房 · 订单 · 我的'),
                onTap: () => _select(context, AppRoleMode.diner),
              ),
              const SizedBox(height: 12),

              _RoleChoiceCard(
                key: const ValueKey('role.choice.chef'),
                icon: CupertinoIcons.flame_fill,
                title: copyFor(context, 'I run the kitchen', '我要下厨'),
                subtitle: copyFor(
                  context,
                  'Manage dishes, pantry & shopping list, and accept orders from family.',
                  '打理自家菜谱、一键备菜采购、接收并安排亲友点单',
                ),
                tabsPreview: copyFor(context, 'Kitchen · Incoming · Profile', '底部菜单：下厨 · 接单 · 我的'),
                onTap: () => _select(context, AppRoleMode.chef),
              ),
              const SizedBox(height: 12),

              _RoleChoiceCard(
                key: const ValueKey('role.choice.both'),
                icon: CupertinoIcons.house_fill,
                title: copyFor(context, 'Both — cook & order', '都要（推荐）'),
                subtitle: copyFor(
                  context,
                  'Cook for loved ones and order from friends with all features unlocked.',
                  '既给家人掌勺做饭，也能去亲友厨房串门点菜，功能完整开启',
                ),
                tabsPreview: copyFor(context, 'Explore · Kitchen · Orders · Profile', '底部菜单：逛厨房 · 下厨 · 订单 · 我的'),
                recommended: true,
                onTap: () => _select(context, AppRoleMode.both),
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
  final String tabsPreview;
  final bool recommended;
  final VoidCallback onTap;

  const _RoleChoiceCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.tabsPreview,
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
        crossAxisAlignment: CrossAxisAlignment.start,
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
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          color: skin.inkColor,
                        ),
                      ),
                    ),
                    Icon(CupertinoIcons.chevron_right, size: 15, color: skin.mutedInkColor),
                  ],
                ),
                const SizedBox(height: 5),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 13,
                    color: skin.secondaryInkColor,
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 9),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: skin.surfaceSoftColor,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    tabsPreview,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: skin.secondaryInkColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
