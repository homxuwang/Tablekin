import 'dart:ui';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../state/app_state.dart';
import '../theme/app_theme.dart';
import 'auth_screen.dart';
import 'chef_screen.dart';
import 'home_screen.dart';
import 'orders_screen.dart';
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
    if (lifecycle == AppLifecycleState.resumed && mounted) {
      final state = AppStateScope.read(context);
      if (state.isCloud && state.isSignedIn) {
        state.bumpDataVersion();
        state.refreshBadges();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppStateScope.of(context);

    if (!state.initialized) {
      return const Scaffold(
        body: Center(child: CupertinoActivityIndicator(radius: 13)),
      );
    }

    if (state.isCloud && !state.isSignedIn) {
      return const AuthScreen();
    }

    final badge = state.totalOrdersBadge;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final barBg = (isDark ? AppColors.darkSurface : AppColors.surface).withValues(alpha: 0.92);
    final barBorder = isDark ? AppColors.darkBorder : AppColors.border;

    return Scaffold(
      extendBody: true,
      body: IndexedStack(
        index: state.tabIndex.clamp(0, 3),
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
              border: Border(top: BorderSide(color: barBorder, width: 0.7)),
            ),
            child: SafeArea(
              top: false,
              child: SizedBox(
                height: 58,
                child: Row(
                  children: [
                    _tabItem(
                      context,
                      index: 0,
                      icon: CupertinoIcons.compass,
                      activeIcon: CupertinoIcons.compass_fill,
                      label: '点菜',
                      active: state.tabIndex == 0,
                    ),
                    _tabItem(
                      context,
                      index: 1,
                      icon: CupertinoIcons.flame,
                      activeIcon: CupertinoIcons.flame_fill,
                      label: '下厨',
                      active: state.tabIndex == 1,
                    ),
                    _tabItem(
                      context,
                      index: 2,
                      icon: CupertinoIcons.tray,
                      activeIcon: CupertinoIcons.tray_fill,
                      label: '点单',
                      active: state.tabIndex == 2,
                      badge: badge,
                    ),
                    _tabItem(
                      context,
                      index: 3,
                      icon: CupertinoIcons.person,
                      activeIcon: CupertinoIcons.person_fill,
                      label: '我的',
                      active: state.tabIndex == 3,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tabItem(
    BuildContext context, {
    required int index,
    required IconData icon,
    required IconData activeIcon,
    required String label,
    required bool active,
    int badge = 0,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeColor = isDark ? const Color(0xFFD68255) : AppColors.primary;
    final color = active ? activeColor : AppColors.textMuted;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          AppStateScope.read(context).setTab(index);
        },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(active ? activeIcon : icon, color: color, size: 22),
                if (badge > 0)
                  Positioned(
                    right: -11,
                    top: -4,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                      constraints: const BoxConstraints(minWidth: 16),
                      decoration: BoxDecoration(
                        color: AppColors.accent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        badge > 99 ? '99+' : '$badge',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                color: color,
                letterSpacing: 0.1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
