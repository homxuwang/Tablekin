import 'dart:async';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tablejo/main.dart';
import 'package:tablejo/screens/members_screen.dart';
import 'package:tablejo/screens/settings_screen.dart';
import 'package:tablejo/services/cloudflare_backend.dart';
import 'package:tablejo/state/app_state.dart';
import 'package:tablejo/theme/app_theme.dart';
import 'package:tablejo/utils/error_messages.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final dispatcher = TestWidgetsFlutterBinding.instance.platformDispatcher;
    dispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(dispatcher.clearLocaleTestValue);
  });

  testWidgets('Cloud build without saved session enters Guest Mode instead of login wall', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(initialApiBaseUrl: 'https://tablejo.com');
    await state.init();

    expect(state.hasCloudEndpoint, isTrue);
    expect(state.isGuestMode, isTrue);
    expect(state.isCloudSignedIn, isFalse);

    await tester.pumpWidget(TablejoApp(initialState: state));
    await tester.pumpAndSettle();

    // Home renders guest experience & non-intrusive guest banner (not a hard AuthScreen wall).
    expect(find.text('游客体验中'), findsWidgets);
    expect(find.text('去登录'), findsOneWidget);
    expect(find.text('点菜'), findsWidgets);

    // Tapping a cloud-only action (Join kitchen) opens the friendly sign-in sheet.
    await tester.tap(find.text('加入厨房'));
    await tester.pumpAndSettle();
    expect(find.text('登录后加入亲友厨房'), findsOneWidget);
    expect(find.text('先继续游客体验'), findsOneWidget);

    // Dismissing keeps the user smoothly browsing as guest.
    await tester.tap(find.text('先继续游客体验'));
    await tester.pumpAndSettle();
    expect(find.text('登录后加入亲友厨房'), findsNothing);
    expect(state.isGuestMode, isTrue);

    // Tapping "去登录" on the banner navigates into AuthScreen cleanly.
    await tester.tap(find.text('去登录'));
    await tester.pumpAndSettle();
    expect(find.text('通过 Google 登录'), findsOneWidget);
    expect(find.text('或使用邮箱'), findsOneWidget);
  });

  testWidgets('Guest Mode prompts sign-in on invite generation & shows guest card in Settings', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(initialApiBaseUrl: 'https://tablejo.com');
    await state.init();

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const MembersScreen(kitchenId: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Generating a live friend invite link prompts for cloud account.
    await tester.tap(find.text('生成食客点菜链接（免下载）'));
    await tester.pumpAndSettle();
    expect(find.text('登录后邀请亲友加入'), findsOneWidget);

    await tester.tap(find.text('登录 / 注册'));
    await tester.pumpAndSettle();
    expect(find.text('登录后邀请亲友加入'), findsOneWidget);
    expect(find.text('或使用邮箱'), findsOneWidget);
  });

  testWidgets('SettingsScreen in Guest Mode shows Login/Signup CTA and hides Delete Account', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(initialApiBaseUrl: 'https://tablejo.com');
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

    expect(find.text('游客体验中'), findsOneWidget);
    expect(find.text('登录 / 注册'), findsOneWidget);
    expect(find.text('注销账号'), findsNothing);
    expect(find.text('退出登录'), findsNothing);
  });

  testWidgets('LaunchRitualOverlay plays opening ritual and dismisses cleanly into Home', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState(initialApiBaseUrl: 'https://tablejo.com');
    await state.init();

    await tester.pumpWidget(TablejoApp(initialState: state));
    // Mid-animation (~650ms): launch veil, brand, and tagline are visible.
    await tester.pump(const Duration(milliseconds: 650));
    expect(find.byKey(const ValueKey('launch.ritual')), findsOneWidget);
    expect(find.text('为喜欢的人，留一双筷子'), findsOneWidget);

    // After settling (~1.5s): launch veil cleanly unmounts, revealing Home.
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('launch.ritual')), findsNothing);
    expect(find.text('游客体验中'), findsWidgets);
  });

  test('Dark mode sticker skin provides high-contrast segmented, switch, and button tokens', () {
    const darkSticker = AppSkinData.handDrawnStickerDark;
    expect(darkSticker.isDark, isTrue);
    expect(darkSticker.segmentedTrackColor.computeLuminance(), lessThan(0.15));
    expect(darkSticker.segmentedThumbColor.computeLuminance(), lessThan(0.25));
    expect(darkSticker.segmentedThumbColor, isNot(equals(darkSticker.segmentedTrackColor)));
    expect(darkSticker.switchActiveColor, equals(darkSticker.accentColor));
    expect(darkSticker.primaryButtonBg, equals(darkSticker.accentColor));
    expect(darkSticker.primaryButtonFg, equals(Colors.white));
  });

  test('friendlyError maps ParallelWaitError and network exceptions to clean Chinese', () async {
    Object? parallelErr;
    try {
      await (
        Future<void>.error(TimeoutException('Future not completed', const Duration(seconds: 15))),
        Future<void>.value(),
      ).wait;
    } catch (e) {
      parallelErr = e;
    }
    expect(parallelErr, isNotNull);
    expect(friendlyError(parallelErr!), '网络请求超时，请检查连接后重试');
    expect(friendlyError(http.ClientException('Connection closed before full header was received')), '网络连接不太稳定，请稍后重试');
  });

  test('CloudflareKitchenBackend retries transient GET timeout once cleanly', () async {
    var attempts = 0;
    final backend = CloudflareKitchenBackend(
      'https://example.test',
      client: MockClient((request) async {
        attempts++;
        if (attempts == 1) {
          throw TimeoutException('stale socket');
        }
        return http.Response('{"kitchens":[]}', 200);
      }),
    );
    final kitchens = await backend.fetchMyKitchens();
    expect(attempts, 2);
    expect(kitchens, isEmpty);
  });
}
