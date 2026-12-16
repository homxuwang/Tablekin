import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tablejo/data/common_dishes_catalog.dart';
import 'package:tablejo/screens/guest_preview_screen.dart';
import 'package:tablejo/screens/quick_menu_screen.dart';
import 'package:tablejo/services/dish_catalog_service.dart';
import 'package:tablejo/state/app_state.dart';
import 'package:tablejo/theme/app_theme.dart';

void main() {
  setUp(() {
    DishCatalogService.instance.resetForTest();
  });

  tearDown(() {
    DishCatalogService.instance.resetForTest();
  });

  test('Paste removes duplicate, blank and previously saved names', () {
    expect(
      newDishNames([' Soup ', 'SOUP', 'rice', '  ', '烧卖', '烧卖'], ['Rice']),
      ['Soup', '烧卖'],
    );
  });

  test('Lightweight local starter cache covers 11 cuisines with unique compact picks', () {
    final ids = allCommonDishes.map((d) => d.id).toSet();
    final zhNames = allCommonDishes.map((d) => d.nameZh.trim()).toSet();
    expect(commonDishCategories.length, 11);
    expect(allCommonDishes.length, 44);
    expect(ids.length, allCommonDishes.length);
    expect(zhNames.length, allCommonDishes.length);

    final catTitles = commonDishCategories.map((c) => c.titleZh).toList();
    expect(
      catTitles,
      containsAll(['中餐家常', '川湘下饭', '海鲜水产', '粤菜港式', '主食面饭', '西餐意面', '烘焙甜点']),
    );
  });

  test('DishCatalogService queries cloud D1 index and falls back to local partial cache', () async {
    SharedPreferences.setMockInitialValues({});
    final calls = <Uri>[];
    DishCatalogService.instance.setClientForTest(
      MockClient((req) async {
        calls.add(req.url);
        return http.Response(
          jsonEncode({
            'dishes': [
              {
                'id': 'bk_basque',
                'category_id': 'baking',
                'name_zh': '巴斯克芝士蛋糕',
                'name_en': 'Basque Burnt Cheesecake',
                'description_zh': '焦糖流心芝士蛋糕',
                'tags_zh': ['烘焙', '甜点'],
                'menu_category_zh': '烘焙与甜点',
                'is_signature': true,
                'popularity': 260,
              }
            ],
            'total': 1,
            'has_more': false,
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );

    final cloudPage = await DishCatalogService.instance.query(
      apiBaseUrl: 'https://tablejo.com',
      query: '巴斯克',
    );
    expect(cloudPage.fromCloud, isTrue);
    expect(cloudPage.dishes.first.nameZh, '巴斯克芝士蛋糕');
    expect(calls.single.path, '/catalog/dishes');
    expect(calls.single.queryParameters['q'], '巴斯克');

    // Offline / local demo fallback still works via local cache
    final localPage = await DishCatalogService.instance.query(
      apiBaseUrl: '',
      query: '番茄炒蛋',
    );
    expect(localPage.fromCloud, isFalse);
    expect(localPage.dishes.any((d) => d.nameZh == '番茄炒蛋'), isTrue);
  });

  testWidgets(
    'QuickMenuScreen supports cuisine pick, search-to-custom-add, auto-category, and inline edit',
    (tester) async {
      final dispatcher = TestWidgetsFlutterBinding.instance.platformDispatcher;
      dispatcher.localeTestValue = const Locale('zh', 'CN');
      addTearDown(dispatcher.clearLocaleTestValue);

      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      await state.init();
      addTearDown(state.dispose);

      final kitchen = await state.backend.createKitchen(name: '我的测试小馆');

      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(
            theme: AppTheme.light,
            home: QuickMenuScreen(kitchenId: kitchen.id),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Default tab: 中餐家常 -> pick 番茄炒蛋
      expect(find.text('中餐家常'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('quick_menu.dish.ch_tomato_egg')));
      await tester.pumpAndSettle();

      // 2. Search for 巴斯克 (Baking) -> wait debounce -> pick 巴斯克芝士蛋糕
      await tester.enterText(find.byKey(const ValueKey('quick_menu.search')), '巴斯克');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick_menu.dish.bk_basque')));
      await tester.pumpAndSettle();

      // 3. Search for a custom dish not in catalog -> 1-tap quick-add to batch
      await tester.enterText(find.byKey(const ValueKey('quick_menu.search')), '奶奶红烧带鱼');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('自主添加「奶奶红烧带鱼」'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('quick_menu.add_custom_quick')));
      await tester.pumpAndSettle();
      expect(find.text('奶奶红烧带鱼'), findsOneWidget);

      // 4. Submit batch of 3 dishes (2 catalog + 1 custom)
      expect(find.text('一键加入菜单 · 3 道'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('quick_menu.submit')));
      await tester.pumpAndSettle();

      expect(find.text('菜单已更新 · 新增 3 道菜'), findsOneWidget);
      expect(find.text('补图·编辑'), findsNWidgets(3));

      final savedDishes = await state.backend.fetchDishes(kitchen.id);
      final savedNames = savedDishes.map((d) => d.name).toSet();
      expect(savedNames, containsAll(['番茄炒蛋', '巴斯克芝士蛋糕', '奶奶红烧带鱼']));

      final savedCategories = await state.backend.fetchCategories(kitchen.id);
      final catNames = savedCategories.map((c) => c.name).toSet();
      expect(catNames, containsAll(['家常热菜', '烘焙与甜点']));

      // 5. Tap imported dish -> edit description in DishFormScreen -> live update
      final tomatoDish = savedDishes.firstWhere((d) => d.name == '番茄炒蛋');
      await tester.tap(find.byKey(ValueKey('quick_menu.imported.${tomatoDish.id}')));
      await tester.pumpAndSettle();
      expect(find.text('编辑菜品'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextField, '简介（选填）'), '外婆秘方甜口番茄炒蛋');
      await tester.scrollUntilVisible(
        find.text('保存菜品'),
        300,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存菜品'));
      await tester.pumpAndSettle();
      expect(find.text('外婆秘方甜口番茄炒蛋'), findsOneWidget);
    },
  );

  testWidgets(
    'Retry skips existing dishes and preview cannot send a real order',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      addTearDown(state.dispose);
      final kitchen = (await state.backend.fetchMyKitchens()).firstWhere(
        (k) => k.isOwner,
      );
      final id = kitchen.id;
      final names = ['Weekend beans', 'Weekend toast'];
      await addMenuItems(state.backend, id, names.take(1).toList(), (_) {});
      expect(await addMenuItems(state.backend, id, names, (_) {}), 1);
      expect(await addMenuItems(state.backend, id, names, (_) {}), 0);
      await state.backend.createDish(
        kitchenId: id,
        name: 'Hidden dish',
        isPublic: false,
      );
      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(home: GuestPreviewScreen(kitchenId: id)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Hidden dish'), findsNothing);
      await tester.tap(find.byTooltip('Add').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Review sample order · 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finish preview'));
      await tester.pumpAndSettle();
      expect(find.text('Invite friends'), findsOneWidget);
      expect(state.cartTotalCount(id), 0);
    },
  );
}
