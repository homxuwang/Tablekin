import '../utils/language.dart';
import 'dart:ui';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import '../widgets/coach_mark_overlay.dart';
import 'auth_screen.dart';
import 'chef_screen.dart';
import 'home_screen.dart';
import 'orders_screen.dart';
import 'role_selection_screen.dart';
import 'settings_screen.dart';

class RootShell extends StatefulWidget {
  const RootShell({super.key});

  @override
  State<RootShell> createState() => _RootShellState();
}

class _RootShellState extends State<RootShell> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState lifecycle) {
    if (!mounted) return;
    AppStateScope.read(context).setForeground(lifecycle == AppLifecycleState.resumed);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);

    if (!state.initialized) {
      return const Scaffold(
        body: Center(child: CupertinoActivityIndicator(radius: 13)),
      );
    }

    if (state.sessionUnavailable) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(copyFor(context, 'Unable to connect. You are still signed in.', '暂时无法连接厨房，登录信息已保留')),
              const SizedBox(height: 16),
              FilledButton(onPressed: state.retrySession, child: Text(copyFor(context, 'Retry', '重新连接'))),
              TextButton(onPressed: state.signOut, child: Text(copyFor(context, 'Sign out', '退出当前账号'))),
            ],
          ),
        ),
      );
    }

    if (state.isCloud && !state.isSignedIn) {
      return const AuthScreen();
    }

    if (!state.roleChosen) {
      return const RoleSelectionScreen();
    }

    final visibleTabs = state.roleMode.visibleTabs;
    final activeIndex = visibleTabs.contains(state.tabIndex)
        ? state.tabIndex
        : state.roleMode.defaultTabIndex;
    final badge = state.totalOrdersBadge;
    final skin = context.skin;
    final barBg = skin.navBarColor;
    final barBorder = skin.navBarBorderColor;

    final showCoach = state.coachMarkActive || !state.guideCompleted;

    return Stack(
      children: [
        Scaffold(
          extendBody: true,
          body: IndexedStack(
            index: activeIndex,
            children: const [
              HomeScreen(),
              ChefScreen(),
              OrdersScreen(),
              SettingsScreen(embeddedInTab: true),
            ],
          ),
          bottomNavigationBar: ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: Container(
                decoration: BoxDecoration(
                  color: barBg,
                  border: Border(top: BorderSide(color: barBorder, width: skin.navBarBorderWidth)),
                ),
                child: SafeArea(
                  top: false,
                  child: SizedBox(
                    height: 58,
                    child: Row(
                      children: [
                        if (visibleTabs.contains(0))
                          _tabItem(
                            context,
                            index: 0,
                            icon: CupertinoIcons.compass,
                            activeIcon: CupertinoIcons.compass_fill,
                            label: copyFor(context, 'Explore', '逛厨房'),
                            active: activeIndex == 0,
                          ),
                        if (visibleTabs.contains(1))
                          _tabItem(
                            context,
                            index: 1,
                            icon: CupertinoIcons.flame,
                            activeIcon: CupertinoIcons.flame_fill,
                            label: copyFor(context, 'Kitchen', '下厨'),
                            active: activeIndex == 1,
                          ),
                        if (visibleTabs.contains(2))
                          _tabItem(
                            context,
                            index: 2,
                            anchorKey: CoachMarkAnchors.navOrdersTab,
                            icon: CupertinoIcons.tray,
                            activeIcon: CupertinoIcons.tray_fill,
                            label: state.roleMode == AppRoleMode.chef
                                ? copyFor(context, 'Incoming', '接单')
                                : copyFor(context, 'Orders', '订单'),
                            active: activeIndex == 2,
                            badge: badge,
                          ),
                        if (visibleTabs.contains(3))
                          _tabItem(
                            context,
                            index: 3,
                            icon: CupertinoIcons.person,
                            activeIcon: CupertinoIcons.person_fill,
                            label: copyFor(context, 'Profile', '我的'),
                            active: activeIndex == 3,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (showCoach) const CoachMarkOverlay(),
      ],
    );
  }

  Widget _tabItem(
    BuildContext context, {
    required int index,
    GlobalKey? anchorKey,
    required IconData icon,
    required IconData activeIcon,
    required String label,
    required bool active,
    int badge = 0,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final skin = context.skin;
    final activeColor = isDark ? skin.accentColor : skin.inkColor;
    final color = active ? activeColor : skin.mutedInkColor;
    final iconWidget = Stack(
      clipBehavior: Clip.none,
      children: [
        Icon(active ? activeIcon : icon, color: color, size: skin.isSticker ? 20 : 22),
        if (badge > 0)
          Positioned(
            right: -11,
            top: -4,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
              constraints: const BoxConstraints(minWidth: 16),
              decoration: BoxDecoration(
                color: skin.accentColor,
                borderRadius: BorderRadius.circular(999),
                border: skin.isSticker
                    ? Border.all(color: skin.cardBorderColor, width: 1.2)
                    : null,
              ),
              child: Text(
                badge > 99 ? '99+' : '$badge',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
      ],
    );
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    return Expanded(
      child: KeyedSubtree(
        key: anchorKey,
        child: Semantics(
        button: true,
        selected: active,
        label: badge > 0 ? '$label，$badge 条待处理' : label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () {
            HapticFeedback.selectionClick();
            AppStateScope.read(context).setTab(index);
          },
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (skin.isSticker && active)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                  decoration: BoxDecoration(
                    color: skin.accentSoftColor,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: skin.pillBorderColor, width: 1.4),
                    boxShadow: [
                      BoxShadow(
                        color: skin.pillShadows.first.color,
                        offset: const Offset(1.5, 1.5),
                        blurRadius: 0,
                      ),
                    ],
                  ),
                  child: iconWidget,
                )
              else if (!skin.isSticker)
                AnimatedContainer(
                  duration: disableAnimations ? Duration.zero : const Duration(milliseconds: 160),
                  curve: Curves.easeOut,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3.5),
                  decoration: BoxDecoration(
                    color: active ? skin.surfaceSoftColor : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: iconWidget,
                )
              else
                iconWidget,
              const SizedBox(height: 2.5),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                  letterSpacing: 0.1,
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}
