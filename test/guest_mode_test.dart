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
    SharedPreferences.setMockInitialValues({'tablejo_role_chosen': true});
    final state = AppState(initialApiBaseUrl: 'https://tablejo.com');
    await state.init();

    expect(state.hasCloudEndpoint, isTrue);
    expect(state.isGuestMode, isTrue);
    expect(state.isCloudSignedIn, isFalse);

    await tester.pumpWidget(TablejoApp(initialState: state));
    await tester.pumpAndSettle();

    // Home renders guest experience & non-intrusive guest banner (not a hard AuthScreen wall).
    expect(find.text('体验中'), findsWidgets);
    expect(find.text('去登录'), findsOneWidget);
    expect(find.text('逛厨房'), findsWidgets);

    // Tapping a cloud-only action (Join kitchen) opens the friendly sign-in sheet.
    await tester.tap(find.text('加入厨房'));
    await tester.pumpAndSettle();
    expect(find.text('登录后加入亲友厨房'), findsOneWidget);
    expect(find.text('先随便逛逛'), findsOneWidget);

    // Dismissing keeps the user smoothly browsing as guest.
    await tester.tap(find.text('先随便逛逛'));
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

    expect(find.text('体验中'), findsOneWidget);
    expect(find.text('登录 / 注册'), findsOneWidget);
    expect(find.text('注销账号'), findsNothing);
    expect(find.text('退出登录'), findsNothing);
  });

  testWidgets('LaunchRitualOverlay plays opening ritual and dismisses cleanly into Home', (tester) async {
    SharedPreferences.setMockInitialValues({'tablejo_role_chosen': true});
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
    expect(find.text('体验中'), findsWidgets);
  });

  testWidgets('First launch shows RoleSelectionScreen and switching roles in Profile updates tabs cleanly', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();
    expect(state.roleChosen, isFalse);

    await tester.pumpWidget(TablejoApp(initialState: state));
    await tester.pumpAndSettle();

    // First-launch role picker appears after launch animation (without technical bottom-tab jargon)
    expect(find.text('先选一个使用身份吧'), findsOneWidget);
    expect(find.textContaining('底部菜单'), findsNothing);
    expect(find.byKey(const ValueKey('role.choice.diner')), findsOneWidget);
    expect(find.byKey(const ValueKey('role.choice.chef')), findsOneWidget);
    expect(find.byKey(const ValueKey('role.choice.both')), findsOneWidget);

    // Tap "我来点菜" -> lands on live HomeScreen with Spotlight CoachMarkOverlay (3 steps)
    await tester.tap(find.byKey(const ValueKey('role.choice.diner')));
    await tester.pumpAndSettle();
    expect(state.roleChosen, isTrue);
    expect(state.roleMode, AppRoleMode.diner);
    expect(state.guideCompleted, isFalse);
    expect(find.byKey(const ValueKey('coach.overlay')), findsOneWidget);
    expect(find.text('点这里加入亲友的厨房'), findsOneWidget);

    // Step through Diner spotlight overlay -> finishes cleanly onto 3-tab Diner view
    await tester.tap(find.byKey(const ValueKey('coach.next')));
    await tester.pumpAndSettle();
    expect(find.text('点进厨房逛菜单、收藏与加篮'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('coach.next')));
    await tester.pumpAndSettle();
    expect(find.text('在这里追踪做菜进度与再来一单'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('coach.next')));
    await tester.pumpAndSettle();

    expect(state.guideCompleted, isTrue);
    expect(find.byKey(const ValueKey('coach.overlay')), findsNothing);
    expect(find.text('逛厨房'), findsOneWidget);
    expect(find.text('订单'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
    expect(find.text('下厨'), findsNothing);

    // Go to Profile and switch to "我要下厨" -> 3-tab Chef view (下厨 · 接单 · 我的)
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, -320));
    await tester.pumpAndSettle();
    await tester.tap(find.text('我要下厨'));
    await tester.pumpAndSettle();
    expect(state.roleMode, AppRoleMode.chef);
    expect(find.text('下厨'), findsOneWidget);
    expect(find.text('接单'), findsOneWidget);
    expect(find.text('逛厨房'), findsNothing);

    // Switch to "都要" -> full 4-tab view (逛厨房 · 下厨 · 订单 · 我的)
    await tester.tap(find.text('都要'));
    await tester.pumpAndSettle();
    expect(state.roleMode, AppRoleMode.both);
    expect(find.text('逛厨房'), findsOneWidget);
    expect(find.text('下厨'), findsOneWidget);
    expect(find.text('订单'), findsOneWidget);
    expect(find.text('我的'), findsWidgets);
  });

  testWidgets('First launch role selection shows live-UI spotlight guide and does not repeat on relaunch', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();
    addTearDown(state.dispose);
    await tester.pumpWidget(TablejoApp(initialState: state, showLaunchAnimation: false));
    await tester.pumpAndSettle();

    // Selecting Chef role lands on ChefScreen with live 4-step Spotlight CoachMarkOverlay
    await tester.tap(find.byKey(const ValueKey('role.choice.chef')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('coach.overlay')), findsOneWidget);
    expect(find.text('点这里新建你的私人厨房'), findsOneWidget);

    // Next step highlights kitchen management area
    await tester.tap(find.byKey(const ValueKey('coach.next')));
    await tester.pumpAndSettle();
    expect(find.text('从近 300 道常见菜一键加菜'), findsOneWidget);

    // Tapping skip finishes spotlight guide cleanly
    await tester.tap(find.byKey(const ValueKey('coach.skip')));
    await tester.pumpAndSettle();
    expect(state.guideCompleted, isTrue);
    expect(find.byKey(const ValueKey('coach.overlay')), findsNothing);
    expect(find.text('我的厨房'), findsOneWidget);

    // Relaunch goes straight to main app without showing role picker or spotlight again
    await tester.pumpWidget(const SizedBox.shrink());
    final restored = AppState();
    await restored.init();
    addTearDown(restored.dispose);
    await tester.pumpWidget(TablejoApp(initialState: restored, showLaunchAnimation: false));
    await tester.pumpAndSettle();
    expect(restored.guideCompleted, isTrue);
    expect(find.byKey(const ValueKey('coach.overlay')), findsNothing);
    expect(find.text('我的厨房'), findsOneWidget);
    expect(restored.onboardingDismissed, isTrue);
  });

  testWidgets('skipping role selection also skips the step-by-step guide', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();
    addTearDown(state.dispose);
    await tester.pumpWidget(TablejoApp(initialState: state, showLaunchAnimation: false));
    await tester.pumpAndSettle();
    await tester.tap(find.text('跳过'));
    await tester.pumpAndSettle();
    expect(find.text('今天想吃点什么'), findsOneWidget);
    expect(state.guideCompleted, isTrue);
    expect(state.onboardingDismissed, isTrue);
  });

  test('the checklist stays hidden across launches even if the old guide was expanded', () async {
    SharedPreferences.setMockInitialValues({'tablejo_role_chosen': true, 'tablejo_onboarding_dismissed': false});
    final state = AppState();
    await state.init();
    addTearDown(state.dispose);
    expect(state.onboardingDismissed, isTrue);
    state.setOnboardingDismissed(false);
    expect(state.onboardingDismissed, isFalse);

    final restored = AppState();
    await restored.init();
    addTearDown(restored.dispose);
    expect(restored.onboardingDismissed, isTrue);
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
