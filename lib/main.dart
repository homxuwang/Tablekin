import 'dart:async';
import 'dart:ui';
import 'package:app_links/app_links.dart';
import 'screens/auth_screen.dart';
import 'screens/join_kitchen_screen.dart';
import 'services/app_logger.dart';
import 'utils/invite_links.dart';
import 'package:material_ui/material_ui.dart';
import 'screens/root_shell.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';
import 'widgets/launch_ritual_overlay.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  FlutterError.onError = (details) {
    AppLogger.instance.error(
      'ui',
      'Flutter 未捕获界面异常',
      error: details.exception,
      detail: details.context?.toDescription(),
    );
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    AppLogger.instance.error('runtime', '全局异步异常', error: error);
    return false;
  };
  runApp(TablejoApp(invites: AppLinks().uriLinkStream));
}

class TablejoApp extends StatefulWidget {
  final AppState? initialState;

  final Stream<Uri>? invites;

  final bool showLaunchAnimation;

  const TablejoApp({
    super.key,
    this.initialState,
    this.invites,
    this.showLaunchAnimation = true,
  });

  @override
  State<TablejoApp> createState() => _TablejoAppState();
}

class _TablejoAppState extends State<TablejoApp> {
  late final AppState _state;
  final _navigator = GlobalKey<NavigatorState>();
  StreamSubscription<Uri>? _subscription;
  String? _pendingCode;
  bool _showingInvite = false;

  void _presentInvite() {
    if (_pendingCode == null || _showingInvite || !_state.initialized || !_state.isSignedIn) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final code = _pendingCode;
      final nav = _navigator.currentState;
      if (!mounted || nav == null || code == null || !_state.isSignedIn || _showingInvite) return;
      _pendingCode = null;
      _showingInvite = true;
      try {
        if (_state.isGuestMode) {
          final signedIn = await nav.push<bool>(
            MaterialPageRoute(
              builder: (_) => AuthScreen(
                promptTitle: '登录后加入厨房',
                promptSubtitle: '收到厨房邀请码 $code，登录或注册账号后即可加入亲友的云端厨房。',
              ),
            ),
          );
          if (!mounted || signedIn != true || _state.isGuestMode) return;
        }
        await nav.push(MaterialPageRoute(builder: (_) => JoinKitchenScreen(initialCode: code)));
      } finally {
        _showingInvite = false;
        if (mounted) _presentInvite();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }


  @override
  void initState() {
    super.initState();
    _state = widget.initialState ?? AppState();
    _state.addListener(_presentInvite);
    _subscription = widget.invites?.listen((uri) {
      final code = inviteCodeFromLink(uri);
      if (code == null) return;
      if (!_state.roleChosen) {
        _state.setRoleMode(AppRoleMode.diner, jumpToDefaultTab: true);
      }
      _pendingCode = code;
      _presentInvite();
    }, onError: (Object _) {});
    if (!_state.initialized) {
      _state.init();
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _state.removeListener(_presentInvite);
    if (widget.initialState == null) {
      _state.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppStateScope(
      state: _state,
      child: AnimatedBuilder(
        animation: _state,
        builder: (context, _) => MaterialApp(
          navigatorKey: _navigator,
          title: '一桌人',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(skin: _state.skinId, brightness: Brightness.light),
          darkTheme: AppTheme.build(skin: _state.skinId, brightness: Brightness.dark),
          themeMode: _state.themeMode,
          home: LaunchRitualOverlay(
            ready: _state.initialized,
            enabled: widget.showLaunchAnimation,
            child: const RootShell(),
          ),
        ),
      ),
    );
  }
}
