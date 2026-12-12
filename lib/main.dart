import 'dart:async';
import 'package:app_links/app_links.dart';
import 'screens/join_kitchen_screen.dart';
import 'utils/invite_links.dart';
import 'package:material_ui/material_ui.dart';
import 'screens/root_shell.dart';
import 'state/app_state.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(TablekinApp(invites: AppLinks().uriLinkStream));
}

class TablekinApp extends StatefulWidget {
  final AppState? initialState;

  final Stream<Uri>? invites;

  const TablekinApp({super.key, this.initialState, this.invites});

  @override
  State<TablekinApp> createState() => _TablekinAppState();
}

class _TablekinAppState extends State<TablekinApp> {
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
          home: const RootShell(),
        ),
      ),
    );
  }
}
