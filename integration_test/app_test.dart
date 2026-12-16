import 'dart:convert';
import 'dart:typed_data';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tablejo/main.dart';
import 'package:tablejo/screens/dish_form_screen.dart';
import 'package:tablejo/screens/dishes_manage_screen.dart';
import 'package:tablejo/screens/ingredients_screen.dart';
import 'package:tablejo/screens/join_kitchen_screen.dart';
import 'package:tablejo/screens/kitchen_form_screen.dart';
import 'package:tablejo/screens/manage_screen.dart';
import 'package:tablejo/screens/members_screen.dart';
import 'package:tablejo/screens/menu_screen.dart';
import 'package:tablejo/screens/settings_screen.dart';
import 'package:tablejo/screens/stats_screen.dart';
import 'package:tablejo/state/app_state.dart';

/// Valid 8x8 PNG bytes for verifying custom kitchen cover upload & rendering.
final Uint8List _samplePngBytes = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAADklEQVR4nGNgGAWjAAcAAAIAAAEe8k9FAAAAAElFTkSuQmCC',
);

Future<void> _pumpAndWait(WidgetTester tester, {int millis = 350}) async {
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  await Future<void>.delayed(Duration(milliseconds: millis));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

Future<void> _scrollUpAndTap(WidgetTester tester, Finder target, {Finder? scrollable}) async {
  for (var i = 0; i < 10 && target.evaluate().isEmpty; i++) {
    await tester.drag(scrollable ?? find.byType(ListView).first, const Offset(0, -280));
    await _pumpAndWait(tester, millis: 150);
  }
  await tester.ensureVisible(target.first);
  await _pumpAndWait(tester);
  await tester.tap(target.first);
  await _pumpAndWait(tester);
}

Future<void> _goBack(WidgetTester tester) async {
  final customBack = find.byIcon(CupertinoIcons.back);
  if (customBack.evaluate().isNotEmpty) {
    await tester.tap(customBack.last);
    await _pumpAndWait(tester);
    return;
  }
  await tester.pageBack();
  await _pumpAndWait(tester);
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final dispatcher = TestWidgetsFlutterBinding.instance.platformDispatcher;
    dispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(dispatcher.clearLocaleTestValue);
  });

  testWidgets('Full end-to-end iOS Simulator walkthrough across all core flows', (tester) async {
    SharedPreferences.setMockInitialValues({'tablejo_role_chosen': true});
    final state = AppState();
    await state.init();

    await tester.pumpWidget(TablejoApp(initialState: state));
    await _pumpAndWait(tester, millis: 500);

    // ------------------------------------------------------------------
    // 1. HomeScreen verification (red-dot new dish badge + global stats) & SearchScreen flow
    // ------------------------------------------------------------------
    expect(find.text('今天想吃点什么'), findsOneWidget);
    expect(find.byKey(const ValueKey('home.search')).hitTestable(), findsOneWidget);
    expect(find.byKey(const ValueKey('home.live')), findsOneWidget);
    expect(find.text('阿明的小灶'), findsWidgets);
    expect(find.textContaining('上新'), findsWidgets);

    await tester.tap(find.text('我的'));
    await _pumpAndWait(tester);
    await _scrollUpAndTap(tester, find.text('厨房统计'));
    expect(find.byType(StatsScreen), findsOneWidget);
    expect(find.text('全厨房均分'), findsOneWidget);
    await tester.tap(find.text('全部菜品'));
    await _pumpAndWait(tester);
    expect(find.text('秘制红烧排骨'), findsWidgets);
    await _goBack(tester);

    await tester.tap(find.text('逛厨房'));
    await _pumpAndWait(tester);

    // Open SearchScreen via borderless search bar
    await tester.tap(find.byKey(const ValueKey('home.search')));
    await _pumpAndWait(tester);
    await tester.enterText(find.byType(CupertinoSearchTextField), '牛肉');
    await _pumpAndWait(tester, millis: 500);
    expect(find.text('水煮牛肉'), findsOneWidget);
    await _goBack(tester);

    // ------------------------------------------------------------------
    // 2. Customer Ordering Flow: Menu -> Category filter -> DishDetail -> Cart -> Submit Order
    // ------------------------------------------------------------------
    await _scrollUpAndTap(tester, find.text('小雨家周末饭局'));
    expect(find.byType(MenuScreen), findsOneWidget);
    expect(find.text('全部'), findsOneWidget);
    expect(find.text('慢炖暖汤'), findsOneWidget);
    expect(find.text('手作主食'), findsOneWidget);

    // Filter by horizontal category tab
    await tester.tap(find.text('手作主食'));
    await _pumpAndWait(tester);
    expect(find.text('葱油拌面'), findsOneWidget);
    expect(find.text('莲藕排骨老火汤'), findsNothing);

    // Switch back to All
    await tester.tap(find.text('全部'));
    await _pumpAndWait(tester);
    expect(find.text('莲藕排骨老火汤'), findsOneWidget);

    // Open DishDetailScreen
    await tester.tap(find.text('莲藕排骨老火汤'));
    await _pumpAndWait(tester);
    expect(find.text('做法与菜谱'), findsOneWidget);
    await _goBack(tester);

    // Add 2 dishes via inline monochrome '+' stepper
    final plusButtons = find.byIcon(CupertinoIcons.plus);
    expect(plusButtons, findsAtLeastNWidgets(2));
    await tester.tap(plusButtons.first);
    await _pumpAndWait(tester, millis: 200);
    await tester.tap(find.byIcon(CupertinoIcons.plus).last);
    await _pumpAndWait(tester, millis: 200);

    // Floating dark cart dock appears with '选好了'
    expect(find.text('选好了'), findsOneWidget);
    await tester.tap(find.text('选好了'));
    await _pumpAndWait(tester);

    // CartScreen: switch meal time to '定个时间点' and submit order
    expect(find.text('点菜清单'), findsOneWidget);
    await _scrollUpAndTap(tester, find.text('定个时间点'), scrollable: find.byType(ListView).last);
    await _scrollUpAndTap(tester, find.text('发送点单'));
    await _pumpAndWait(tester, millis: 500);

    // Lands on OrderDetailScreen
    expect(find.text('点单详情'), findsOneWidget);
    expect(find.text('待回复'), findsOneWidget);
    expect(find.text('做菜进度'), findsOneWidget);

    // Back to Menu, then back to Home
    await _goBack(tester);
    await _goBack(tester);

    // ------------------------------------------------------------------
    // 3. Chef Tab & Custom Kitchen Cover Upload + KitchenFormScreen
    // ------------------------------------------------------------------
    await tester.tap(find.text('下厨'));
    await _pumpAndWait(tester);
    expect(find.text('我的厨房'), findsOneWidget);
    expect(find.text('我的私房小厨'), findsWidgets);
    expect(find.text('上传封面'), findsOneWidget);

    // Upload a real custom cover image to kitchen #1 via backend and refresh UI
    final coverPath = await state.backend.uploadKitchenCover(_samplePngBytes, 'kitchen_hero.png');
    await state.backend.updateKitchen(
      1,
      name: '我的私房小厨',
      description: '拿手家常菜，朋友来家里吃饭提前点单！',
      isPublic: true,
      coverPath: coverPath,
    );
    state.bumpDataVersion();
    await _pumpAndWait(tester, millis: 400);

    // Verify cover button switches from '上传封面' to '换封面' and renders Image widget
    expect(find.text('换封面'), findsOneWidget);
    expect(find.byType(Image), findsWidgets);

    // Open KitchenFormScreen via '+' icon button and create a new kitchen
    await tester.tap(find.byIcon(CupertinoIcons.plus).first);
    await _pumpAndWait(tester);
    expect(find.byType(KitchenFormScreen), findsOneWidget);
    expect(find.text('添加封面'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '周末炭火小馆');
    await _scrollUpAndTap(tester, find.text('创建厨房'), scrollable: find.byType(ListView).last);
    expect(find.text('添加第一道菜'), findsOneWidget);
    await tester.tap(find.text('稍后再说'));
    await _pumpAndWait(tester);
    expect((await state.backend.fetchMyKitchens()).any((k) => k.name == '周末炭火小馆'), isTrue);

    // ------------------------------------------------------------------
    // 4. Two-Level ManageScreen -> Dishes & Categories -> Ingredients -> Members -> Profile
    // ------------------------------------------------------------------
    // The kitchen with a pending order is listed first.
    await _scrollUpAndTap(tester, find.text('管理').first);
    await _pumpAndWait(tester);
    expect(find.byType(ManageScreen), findsOneWidget);
    expect(find.text('更换封面'), findsOneWidget);
    expect(find.text('菜品与分类'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('家里食材'), 150);
    expect(find.text('家里食材'), findsOneWidget);
    for (final mode in ['light', 'exact']) {
      await _scrollUpAndTap(tester, find.text('库存管理模式'));
      await tester.tap(find.textContaining(mode == 'light' ? '轻量模式 ·' : '精确模式 ·').last);
      await _pumpAndWait(tester);
      expect((await state.backend.fetchKitchen(1))?.inventoryMode, mode);
    }

    // Level-2: Dishes & Categories screen (both segments + dish recipe authoring + add category)
    await _scrollUpAndTap(tester, find.text('菜品与分类'));
    await _pumpAndWait(tester);
    expect(find.byType(DishesManageScreen), findsOneWidget);
    expect(find.text('秘制红烧排骨'), findsOneWidget);

    // Open DishFormScreen to verify recipe steps section & '+ 添加一步'
    await tester.tap(find.text('秘制红烧排骨'));
    await _pumpAndWait(tester);
    expect(find.byType(DishFormScreen), findsOneWidget);
    expect(find.text('做法步骤'), findsOneWidget);
    expect(find.text('+ 添加一步'), findsOneWidget);
    expect(find.text('公开做法'), findsOneWidget);
    await _scrollUpAndTap(tester, find.text('+ 添加一步'));
    await _pumpAndWait(tester, millis: 200);
    await _goBack(tester);

    await tester.tap(find.text('分类 · 3'));
    await _pumpAndWait(tester);
    expect(find.text('招牌硬菜'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '甜品饮品');
    await tester.tap(find.text('添加'));
    await _pumpAndWait(tester, millis: 300);
    expect(find.text('甜品饮品'), findsOneWidget);
    await _goBack(tester);

    // Level-2: Members & Invite screen
    await _scrollUpAndTap(tester, find.text('成员与邀请'));
    expect(find.byType(MembersScreen), findsOneWidget);
    await _goBack(tester);

    // Level-2: Kitchen Profile & Visibility screen
    await _scrollUpAndTap(tester, find.text('资料与可见性'));
    expect(find.byType(KitchenFormScreen), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -2500));
    await _pumpAndWait(tester);
    expect(find.text('共享范围'), findsOneWidget);
    expect(find.text('库存与备菜模式'), findsOneWidget);
    await _goBack(tester);

    // Level-2: Kitchen Stats screen
    await tester.drag(find.byType(ListView).first, const Offset(0, 300));
    await _pumpAndWait(tester, millis: 200);
    await _scrollUpAndTap(tester, find.text('菜品与评分统计'));
    await _pumpAndWait(tester);
    expect(find.byType(StatsScreen), findsOneWidget);
    expect(find.text('综合均分'), findsOneWidget);
    await _goBack(tester);

    // Level-2: Ingredients screen (verify expiry alert + restock)
    await _scrollUpAndTap(tester, find.text('家里食材'));
    await _pumpAndWait(tester);
    expect(find.byType(IngredientsScreen), findsOneWidget);
    expect(find.text('食材已过期 · 1 种'), findsOneWidget);
    expect(find.text('猪肋排'), findsOneWidget);
    expect(find.text('剩 800克'), findsOneWidget);

    // Restock 猪肋排 +200克
    await tester.tap(find.text('添食材').first);
    await _pumpAndWait(tester);
    await tester.enterText(find.byType(TextField).first, '200');
    await tester.tap(find.text('确认添加'));
    await _pumpAndWait(tester, millis: 400);
    expect(find.text('剩 1000克'), findsOneWidget);

    // Back to Chef tab
    await _goBack(tester);
    await _goBack(tester);

    // ------------------------------------------------------------------
    // 5. Orders Tab: Ack -> Accept (atomic stock deduction) -> Finish
    // ------------------------------------------------------------------
    await tester.tap(find.text('订单'));
    await _pumpAndWait(tester);
    expect(find.text('阿明 点的'), findsOneWidget);

    // Ack order
    await _scrollUpAndTap(tester, find.text('已看'));
    await _pumpAndWait(tester, millis: 400);
    expect(find.text('已看'), findsOneWidget);

    // Accept order (deducts 350g 猪肋排 from 1000g -> 650g)
    await _scrollUpAndTap(tester, find.text('开始做'));
    await _pumpAndWait(tester, millis: 400);
    expect(find.text('正在做'), findsOneWidget);
    final ingsAfterAccept = await state.backend.fetchIngredients(1);
    final ribsAfter = ingsAfterAccept.firstWhere((i) => i.name == '猪肋排');
    expect(ribsAfter.stock, 650);

    // Mark done
    await _scrollUpAndTap(tester, find.text('已做好'));
    await _pumpAndWait(tester, millis: 400);
    expect(find.text('已做好'), findsOneWidget);

    // Switch to '我点的' segment & rate a dish on completed order (#503 小雨家周末饭局)
    await tester.tap(find.text('我点的'));
    await _pumpAndWait(tester);
    expect(find.text('小雨家周末饭局'), findsWidgets);
    // Open the completed order (second card with '已做好')
    await _scrollUpAndTap(tester, find.text('已做好').last, scrollable: find.byType(ListView).last);
    expect(find.text('打分'), findsWidgets);
    await tester.tap(find.text('打分').first);
    await _pumpAndWait(tester);
    await _scrollUpAndTap(tester, find.text('提交评分'));
    await _pumpAndWait(tester, millis: 400);
    await _goBack(tester);

    // ------------------------------------------------------------------
    // 6. JoinKitchenScreen & SettingsScreen (Simulate Friend Order)
    // ------------------------------------------------------------------
    await tester.tap(find.text('逛厨房'));
    await _pumpAndWait(tester);

    // Scroll back to top of HomeScreen so header buttons are cleanly reachable
    await tester.drag(find.byType(ListView).first, const Offset(0, 2000));
    await _pumpAndWait(tester, millis: 200);

    // Join kitchen by invite code
    await _scrollUpAndTap(tester, find.text('加入厨房'));
    await _pumpAndWait(tester);
    expect(find.byType(JoinKitchenScreen), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'MING2026');
    await tester.tap(find.text('加入厨房'));
    await _pumpAndWait(tester, millis: 400);
    expect(find.byType(MenuScreen), findsOneWidget);
    await _goBack(tester);

    // SettingsScreen: verify privacy/account-deletion compliance, red-dot switch & simulate friend order
    await tester.tap(find.text('我的'));
    await _pumpAndWait(tester);
    expect(find.byType(SettingsScreen), findsOneWidget);
    await _scrollUpAndTap(tester, find.text('通知与提醒事项'));
    final menuRow = find.ancestor(of: find.text('亲友厨房上新'), matching: find.byType(Row)).first;
    final menuToggle = find.descendant(of: menuRow, matching: find.byType(CupertinoSwitch));
    await _scrollUpAndTap(tester, menuToggle);
    expect(state.showMenuUpdateBadges, false);
    await _scrollUpAndTap(tester, menuToggle);
    expect(state.showMenuUpdateBadges, true);
    await _goBack(tester);
    await tester.scrollUntilVisible(find.text('隐私政策'), 160);
    expect(find.text('隐私政策'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('注销账号'), 160);
    expect(find.text('注销账号'), findsOneWidget);
    await _scrollUpAndTap(tester, find.text('开发者与本地模拟工具'));
    final previousPending = state.pendingOrdersCount;
    await _scrollUpAndTap(tester, find.text('生成测试点单'), scrollable: find.byType(ListView).last);
    expect(state.pendingOrdersCount, previousPending + 1);
    await tester.tap(find.text('订单'));
    await _pumpAndWait(tester);
    expect(find.textContaining('找我做的'), findsOneWidget);

    // Confirm zero unhandled Flutter exceptions occurred throughout entire walkthrough
    expect(tester.takeException(), isNull);
  });
}
