import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tablejo/screens/auth_screen.dart';
import 'package:tablejo/screens/dish_detail_screen.dart';
import 'package:tablejo/screens/food_memories_screen.dart';
import 'package:tablejo/screens/menu_screen.dart';
import 'package:tablejo/screens/role_selection_screen.dart';
import 'package:tablejo/screens/weekly_table_report_screen.dart';
import 'package:tablejo/state/app_state.dart';
import 'package:tablejo/theme/app_theme.dart';
import 'package:tablejo/widgets/nosh_journal_widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final dispatcher = TestWidgetsFlutterBinding.instance.platformDispatcher;
    dispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(dispatcher.clearLocaleTestValue);
  });

  testWidgets('RoleSelectionScreen language dropdown switches and persists AppLanguageMode', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();
    addTearDown(state.dispose);

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: AnimatedBuilder(
          animation: state,
          builder: (_, _) => MaterialApp(
            theme: AppTheme.light,
            home: const RoleSelectionScreen(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('role.language.picker')), findsOneWidget);
    expect(find.text('先选一个使用身份吧'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('role.language.picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();

    expect(state.languageMode, AppLanguageMode.en);
    expect(find.text('How will you use Tablejo?'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);

    // Switch back to Simplified Chinese
    await tester.tap(find.byKey(const ValueKey('role.language.picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('简体中文'));
    await tester.pumpAndSettle();
    expect(state.languageMode, AppLanguageMode.zh);
    expect(find.text('先选一个使用身份吧'), findsOneWidget);
  });

  testWidgets('MenuScreen cycles to 2-column sticker mode and toggles favorite', (tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();
    addTearDown(state.dispose);

    final kitchen = (await state.backend.fetchMyKitchens()).first;
    final dishes = await state.backend.fetchDishes(kitchen.id);
    expect(dishes, isNotEmpty);
    final firstDish = dishes.first;

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: MenuScreen(kitchenId: kitchen.id),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap style toggle -> enters sticker notebook grid mode
    await tester.tap(find.byKey(const ValueKey('menu.style.toggle')));
    await tester.pumpAndSettle();

    expect(find.byType(LinedPaperCard), findsOneWidget);
    expect(find.byKey(ValueKey('menu.fav.sticker.${firstDish.id}')), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byKey(ValueKey('menu.fav.sticker.${firstDish.id}')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('DishDetailScreen renders pastel aura backdrop, sticker hero, metrics, and sticky note', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();
    addTearDown(state.dispose);

    final kitchen = (await state.backend.fetchMyKitchens()).first;
    final dish = (await state.backend.fetchDishes(kitchen.id)).first;

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: DishDetailScreen(dishId: dish.id, canEdit: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(DishAuraBackdrop), findsOneWidget);
    expect(find.byType(DishStickerHero), findsOneWidget);
    expect(find.byType(TiltedStickyNote), findsOneWidget);
    expect(find.text('制作次数'), findsOneWidget);
    expect(find.text('美食回忆'), findsOneWidget);
    expect(find.text('收到喜欢'), findsOneWidget);
    expect(find.text('tips'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('FoodMemoriesScreen shows WeekDateStrip and opens WeeklyTableReportScreen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();
    addTearDown(state.dispose);

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const FoodMemoriesScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(WeekDateStrip), findsOneWidget);
    expect(find.byKey(const ValueKey('memories.weekly_report')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('memories.weekly_report')));
    await tester.pumpAndSettle();

    expect(find.byType(WeeklyTableReportScreen), findsOneWidget);
    expect(find.textContaining('本周已记录'), findsOneWidget);

    // Open rules dialog
    await tester.tap(find.byKey(const ValueKey('weekly.rules_btn')));
    await tester.pumpAndSettle();
    expect(find.text('周报规则'), findsOneWidget);
    await tester.tap(find.text('我知道了'));
    await tester.pumpAndSettle();

    // Open year/month archive
    await tester.tap(find.byKey(const ValueKey('weekly.archive_btn')));
    await tester.pumpAndSettle();
    expect(find.text('${DateTime.now().year}'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SegmentedOtpField renders 6 digits cleanly inside AuthScreen sign-up', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();
    addTearDown(state.dispose);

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

    await tester.tap(find.text('注册'));
    await tester.pumpAndSettle();

    expect(find.byType(SegmentedOtpField), findsOneWidget);
    expect(find.text('邮箱验证码'), findsOneWidget);

    await tester.enterText(
      find.descendant(
        of: find.byType(SegmentedOtpField),
        matching: find.byType(TextField),
      ),
      '547236',
    );
    await tester.pumpAndSettle();

    for (final digit in ['5', '4', '7', '2', '3', '6']) {
      expect(find.text(digit), findsWidgets);
    }
    expect(tester.takeException(), isNull);
  });
}
