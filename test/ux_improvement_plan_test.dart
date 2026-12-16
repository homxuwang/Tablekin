import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tablejo/screens/role_selection_screen.dart';
import 'package:tablejo/screens/settings_screen.dart';
import 'package:tablejo/services/analytics_service.dart';
import 'package:tablejo/state/app_state.dart';
import 'package:tablejo/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    AnalyticsService.instance.resetForTesting();
    final dispatcher = TestWidgetsFlutterBinding.instance.platformDispatcher;
    dispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(dispatcher.clearLocaleTestValue);
  });

  tearDown(() {
    AnalyticsService.instance.resetForTesting();
  });

  test('AnalyticsService is strictly opt-in, uploads batched anonymous events, and resets ID on opt-out', () async {
    SharedPreferences.setMockInitialValues({});
    final requests = <http.Request>[];
    final mockClient = MockClient((req) async {
      requests.add(req);
      return http.Response('{"ok":true,"accepted":2}', 201);
    });

    final analytics = AnalyticsService.instance;
    analytics.configure(baseUrl: 'https://tablejo.com', client: mockClient);
    await analytics.init(optIn: false);

    // Opt-out default: nothing queued, nothing uploaded, no anonymous ID created
    expect(analytics.enabled, isFalse);
    expect(analytics.anonymousClientId, isNull);
    analytics.track('tab_viewed', properties: {'tab': 'home'});
    await analytics.flush();
    expect(analytics.pendingCount, 0);
    expect(requests, isEmpty);

    // Opt-in: generates anon_* ID, sanitizes properties, and uploads batch without auth header
    await analytics.setOptIn(true);
    final firstAnonId = analytics.anonymousClientId;
    expect(firstAnonId, isNotNull);
    expect(firstAnonId, startsWith('anon_'));

    analytics.track('tab_viewed', properties: {
      'tab': 'chef',
      'role': 'both',
      'email': 'secret@example.com', // stripped due to '@'
      'url': 'https://evil.example.com/x', // stripped due to '://'
    });
    analytics.track('skin_changed', properties: {'skin': 'hand_drawn_sticker'});
    await analytics.flush();

    expect(requests.length, 1);
    final req = requests.single;
    expect(req.url.path, '/analytics/events');
    expect(req.headers['authorization'], isNull);
    final payload = jsonDecode(req.body) as Map<String, dynamic>;
    expect(payload['clientId'], firstAnonId);
    expect(payload['appVersion'], '1.0.0');
    final events = (payload['events'] as List).cast<Map<String, dynamic>>();
    expect(events.length, 2);
    expect(events.first['eventName'], 'tab_viewed');
    final props = events.first['properties'] as Map<String, dynamic>;
    expect(props['tab'], 'chef');
    expect(props.containsKey('email'), isFalse);
    expect(props.containsKey('url'), isFalse);
    expect(analytics.pendingCount, 0);

    // Turning OFF clears pending queue and wipes anonymous ID; re-enabling rotates ID
    analytics.track('tab_viewed', properties: {'tab': 'orders'});
    expect(analytics.pendingCount, 1);
    await analytics.setOptIn(false);
    expect(analytics.pendingCount, 0);
    expect(analytics.anonymousClientId, isNull);

    await analytics.setOptIn(true);
    expect(analytics.anonymousClientId, isNotNull);
    expect(analytics.anonymousClientId, isNot(firstAnonId));
  });

  testWidgets('RoleSelectionScreen defaults UX plan OFF and lets users opt in via switch or detail sheet', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(initialApiBaseUrl: '');
    await state.init();
    addTearDown(state.dispose);

    expect(state.analyticsOptIn, isFalse);

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const RoleSelectionScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('role.ux_plan.card')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('role.ux_plan.switch')));
    await tester.pumpAndSettle();
    expect(state.analyticsOptIn, isTrue);
  });

  testWidgets('SettingsScreen opens UX Improvement Program disclosure sheet and toggles opt-in cleanly', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(initialApiBaseUrl: '');
    await state.init();
    addTearDown(state.dispose);

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const SettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('settings.ux_plan.info')),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('用户体验改进计划'), findsOneWidget);
    expect(state.analyticsOptIn, isFalse);

    await tester.tap(find.byKey(const ValueKey('settings.ux_plan.info')));
    await tester.pumpAndSettle();

    expect(find.text('开启后仅上报这些匿名数据'), findsOneWidget);
    expect(find.text('绝不收集以下私密内容'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ux_plan.sheet.toggle')));
    await tester.pumpAndSettle();

    expect(state.analyticsOptIn, isTrue);
    expect(find.textContaining('已加入 · 匿名上传'), findsOneWidget);
  });
}
