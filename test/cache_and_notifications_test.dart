import 'dart:convert';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tablejo/models/models.dart';
import 'package:tablejo/models/notification_prefs.dart';
import 'package:tablejo/screens/auth_screen.dart';
import 'package:tablejo/screens/settings_screen.dart';
import 'package:tablejo/services/app_logger.dart';
import 'package:tablejo/services/cloudflare_backend.dart';
import 'package:tablejo/state/app_state.dart';
import 'package:tablejo/theme/app_theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final dispatcher = TestWidgetsFlutterBinding.instance.platformDispatcher;
    dispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(dispatcher.clearLocaleTestValue);
  });

  test('CloudflareKitchenBackend serves cached GETs across screen switches and invalidates on write', () async {
    SharedPreferences.setMockInitialValues({});
    var getKitchenCalls = 0;
    final backend = CloudflareKitchenBackend(
      'https://example.test',
      client: MockClient((request) async {
        const jsonHeaders = {'content-type': 'application/json; charset=utf-8'};
        if (request.method == 'GET' && request.url.path == '/api/kitchens/mine') {
          getKitchenCalls++;
          return http.Response(
            '{"kitchens":[{"id":1,"name":"Kitchen #$getKitchenCalls","owner_id":"u1","my_role":"owner"}]}',
            200,
            headers: jsonHeaders,
          );
        }
        if (request.method == 'POST' && request.url.path == '/api/kitchens') {
          return http.Response(
            '{"kitchen":{"id":2,"name":"New Kitchen","owner_id":"u1","my_role":"owner"}}',
            201,
            headers: jsonHeaders,
          );
        }
        return http.Response('{}', 200, headers: jsonHeaders);
      }),
    );

    // 1st read hits network and populates cache
    final first = await backend.fetchMyKitchens();
    expect(getKitchenCalls, 1);
    expect(first.first.name, 'Kitchen #1');
    expect(backend.cachedEntriesCount, greaterThan(0));

    // 2nd read (e.g. tab switch) hits cache with zero extra network call
    final second = await backend.fetchMyKitchens();
    expect(getKitchenCalls, 1);
    expect(second.first.name, 'Kitchen #1');

    // Mutation automatically invalidates related cache
    await backend.createKitchen(name: 'New Kitchen');
    final third = await backend.fetchMyKitchens();
    expect(getKitchenCalls, 2);
    expect(third.first.name, 'Kitchen #2');

    // Marking for background refresh (next app launch / foreground) bypasses stale seed
    backend.markCacheForBackgroundRefresh();
    final fourth = await backend.fetchMyKitchens();
    backend.finishBackgroundRefreshWindow();
    expect(getKitchenCalls, 3);
    expect(fourth.first.name, 'Kitchen #3');
  });

  test('NotificationPreferences accurately classifies notifications and respects toggles', () {
    final now = DateTime.now();
    final orderNotice = AppNotification(id: 1, title: '已出餐，快来开饭！', body: '大厨已经做好了', createdAt: now);
    final invNotice = AppNotification(id: 2, title: '番茄炒蛋缺食材', body: '鸡蛋不足 2 个', createdAt: now);
    final socialNotice = AppNotification(id: 3, title: '收到新的好友申请', body: '阿明想加你为好友', createdAt: now);
    final eventNotice = AppNotification(id: 4, title: '周末火锅饭局已敲定菜单', body: '请查看分工', createdAt: now);

    expect(NotificationPreferences.classify(orderNotice), NotificationCategory.orderUpdates);
    expect(NotificationPreferences.classify(invNotice), NotificationCategory.inventoryAlerts);
    expect(NotificationPreferences.classify(socialNotice), NotificationCategory.socialInvites);
    expect(NotificationPreferences.classify(eventNotice), NotificationCategory.mealEventsAndMemories);

    const selective = NotificationPreferences(
      masterEnabled: true,
      orderUpdates: true,
      inventoryAlerts: false,
      socialInvites: false,
      mealEventsAndMemories: true,
    );
    expect(selective.allowsNotification(orderNotice), isTrue);
    expect(selective.allowsNotification(invNotice), isFalse);
    expect(selective.allowsNotification(socialNotice), isFalse);
    expect(selective.allowsNotification(eventNotice), isTrue);

    final muted = selective.copyWith(masterEnabled: false);
    expect(muted.allowsNotification(orderNotice), isFalse);
    expect(muted.enabledCategoryCount, 0);
  });

  testWidgets('SettingsScreen exposes Cache & Notification controls and toggles persist cleanly', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const SettingsScreen(embeddedInTab: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Scroll down to Notification & Cache section
    await tester.scrollUntilVisible(find.text('界面智能缓存'), 200);
    expect(find.text('通知与提醒事项'), findsOneWidget);
    expect(find.text('界面智能缓存'), findsOneWidget);
    expect(find.text('立即同步'), findsOneWidget);

    // Open NotificationSettingsScreen
    await tester.ensureVisible(find.text('通知与提醒事项'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('通知与提醒事项'));
    await tester.pumpAndSettle();

    expect(find.text('接收站内消息与角标提醒'), findsOneWidget);
    expect(find.text('点单与出餐进度'), findsOneWidget);
    expect(find.text('食材缺货与备菜提醒'), findsOneWidget);
    expect(find.text('亲友厨房上新'), findsOneWidget);
    expect(find.text('好友与请客邀请'), findsOneWidget);
    expect(find.text('多人饭局与餐桌回忆'), findsOneWidget);

    // Toggle master switch OFF and verify summary updates to muted
    final switches = find.byType(CupertinoSwitch);
    await tester.tap(switches.first);
    await tester.pumpAndSettle();
    expect(state.notificationPrefs.masterEnabled, isFalse);
    expect(find.text('已静音全部站内通知条与小红点角标'), findsOneWidget);
  });

  test('AppLogger automatically redacts emails, Bearer tokens, JWTs, and secrets', () async {
    SharedPreferences.setMockInitialValues({});
    final logger = AppLogger.instance;
    logger.resetForTest();
    await logger.init();

    logger.error(
      'network',
      'Auth failed for alice@example.com with Bearer secret_abc123',
      detail: '{"password":"my-password","token":"eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.sig123"} https://tablejo.com/img?token=xyz999',
    );
    expect(logger.count, 1);
    final entry = logger.entries.first;
    expect(entry.message, isNot(contains('alice@example.com')));
    expect(entry.message, isNot(contains('secret_abc123')));
    expect(entry.message, contains('a***@***'));
    expect(entry.message, contains('Bearer [REDACTED]'));
    expect(entry.detail, isNot(contains('my-password')));
    expect(entry.detail, isNot(contains('eyJhbGciOiJIUzI1NiJ9')));
    expect(entry.detail, isNot(contains('xyz999')));

    await logger.setEnabled(false);
    logger.info('app', 'should not be recorded when disabled');
    expect(logger.count, 1);

    await logger.clear();
    expect(logger.count, 0);
  });

  testWidgets('SettingsScreen opens DiagnosticLogsScreen with privacy notice and controls', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppLogger.instance.resetForTest();
    final state = AppState();
    await state.init();

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const SettingsScreen(embeddedInTab: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('本地诊断日志'), 200);
    await tester.tap(find.text('本地诊断日志'));
    await tester.pumpAndSettle();

    expect(find.text('记录本地诊断日志'), findsOneWidget);
    expect(find.text('自动上报匿名错误日志'), findsOneWidget);
    expect(find.text('复制脱敏日志'), findsOneWidget);
    expect(find.textContaining('30 天后自动删除'), findsOneWidget);
  });

  test('AppLogger uploads only redacted error/warn anonymously when enabled', () async {
    SharedPreferences.setMockInitialValues({});
    final logger = AppLogger.instance;
    logger.resetForTest();
    await logger.init();

    final uploaded = <http.Request>[];
    logger.configureRemoteUpload(
      baseUrl: 'https://example.test',
      modeResolver: () => 'cloud',
      client: MockClient((request) async {
        uploaded.add(request);
        return http.Response('{"ok":true,"accepted":1}', 201);
      }),
    );

    // Info logs are NEVER uploaded remotely
    logger.info('app', 'normal startup');
    await Future<void>.delayed(Duration.zero);
    expect(uploaded, isEmpty);

    // Error logs are uploaded anonymously (no Authorization header, redacted PII)
    logger.error('network', 'Timeout for jane@example.com with Bearer tok123');
    await Future<void>.delayed(Duration.zero);
    expect(uploaded.length, 1);
    expect(uploaded.first.url.path, '/diagnostics/errors');
    expect(uploaded.first.headers.containsKey('Authorization'), isFalse);
    final body = jsonDecode(uploaded.first.body) as Map<String, dynamic>;
    final entries = body['entries'] as List<dynamic>;
    expect(entries.length, 1);
    expect((entries.first as Map)['message'], isNot(contains('jane@example.com')));
    expect((entries.first as Map)['message'], isNot(contains('tok123')));

    // Turning off auto-report stops remote uploads immediately
    await logger.setAutoReportErrors(false);
    logger.error('ui', 'another error while disabled');
    await Future<void>.delayed(Duration.zero);
    expect(uploaded.length, 1);
  });

  testWidgets('AuthScreen sign-up tab requires 6-digit email verification code and runs 60s cooldown', (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppLogger.instance.resetForTest();
    final state = AppState();
    await state.init();

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const AuthScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Switch to Sign Up tab
    await tester.tap(find.text('注册'));
    await tester.pumpAndSettle();

    expect(find.text('邮箱验证码'), findsOneWidget);
    expect(find.text('获取验证码'), findsOneWidget);

    // Fill email & password without code -> shows validation error
    await tester.enterText(find.widgetWithText(TextField, '邮箱'), 'newuser@tablejo.com');
    await tester.enterText(find.widgetWithText(TextField, '密码'), 'secret123');
    await tester.ensureVisible(find.text('注册并登录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('注册并登录'));
    await tester.pumpAndSettle();
    expect(find.text('请先获取并输入 6 位邮箱验证码'), findsOneWidget);

    // Tap "获取验证码" -> enters 60s countdown
    await tester.ensureVisible(find.text('获取验证码'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('获取验证码'));
    await tester.pump();
    expect(find.text('60s 后重发'), findsOneWidget);

    // Cleanly dispose timer on unmount
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}
