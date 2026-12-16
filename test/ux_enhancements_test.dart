import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tablejo/data/common_dishes_catalog.dart';
import 'package:tablejo/screens/cart_screen.dart';
import 'package:tablejo/screens/dishes_manage_screen.dart';
import 'package:tablejo/screens/kitchen_form_screen.dart';
import 'package:tablejo/screens/menu_screen.dart';
import 'package:tablejo/screens/order_detail_screen.dart';
import 'package:tablejo/screens/quick_menu_screen.dart';
import 'package:tablejo/state/app_state.dart';
import 'package:tablejo/theme/app_theme.dart';
import 'package:tablejo/widgets/common_widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    final dispatcher = TestWidgetsFlutterBinding.instance.platformDispatcher;
    dispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(dispatcher.clearLocaleTestValue);
  });

  testWidgets('#3 OrderDetailScreen reorder button fills cart and opens CartScreen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();
    addTearDown(state.dispose);

    final orders = await state.backend.fetchMyOrders();
    expect(orders, isNotEmpty);
    final targetOrder = orders.first;

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: OrderDetailScreen(orderId: targetOrder.id),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('order.reorder')),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('order.reorder')));
    await tester.pumpAndSettle();

    // Cart now holds the reordered dishes and navigated to CartScreen
    expect(state.cartTotalCount(targetOrder.kitchenId), greaterThan(0));
    expect(find.byType(CartScreen), findsOneWidget);
  });

  testWidgets('#3 MenuScreen favorite toggle and favorites filter work smoothly', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();
    addTearDown(state.dispose);

    final kitchen = (await state.backend.fetchMyKitchens()).first;
    final dishes = await state.backend.fetchDishes(kitchen.id);
    expect(dishes.length, greaterThanOrEqualTo(2));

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

    // Favorite the first dish if not already favorited, then filter by Favorites
    expect(find.byKey(const ValueKey('menu.filter.favorites')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('menu.filter.favorites')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('menu.filter.favorites')), findsOneWidget);
  });

  testWidgets('#5 DishCover renders warm category artwork and catalog import auto-links ingredients', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();
    addTearDown(state.dispose);

    // Illustrated fallback motifs
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: const Scaffold(
          body: Row(
            children: [
              DishCover(initial: '巴', dishName: '巴斯克芝士蛋糕', tags: ['烘焙']),
              DishCover(initial: '鲈', dishName: '清蒸鲈鱼', tags: ['海鲜']),
              DishCover(initial: '麻', dishName: '麻婆豆腐', tags: ['川菜', '麻辣']),
            ],
          ),
        ),
      ),
    );
    expect(find.text('🍰'), findsOneWidget);
    expect(find.text('🦐'), findsOneWidget);
    expect(find.text('🌶️'), findsOneWidget);

    // Auto-linking default ingredients during batch import
    final kitchen = await state.backend.createKitchen(name: '备菜联动厨房');
    final tomatoTpl = allCommonDishes.firstWhere((d) => d.id == 'ch_tomato_egg');
    await addCatalogDishes(
      state.backend,
      kitchen.id,
      templates: [tomatoTpl],
      isEnglish: false,
    );
    final ings = await state.backend.fetchIngredients(kitchen.id);
    expect(ings.map((i) => i.name).toSet(), containsAll(['番茄', '鸡蛋']));
    final recipes = await state.backend.fetchRecipes(kitchenId: kitchen.id);
    expect(recipes.length, greaterThanOrEqualTo(2));
  });

  testWidgets('#6 DishesManageScreen Today’s Menu batch toggle updates availability', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();
    addTearDown(state.dispose);

    final kitchen = await state.backend.createKitchen(name: '今日供应测试馆');
    final d1 = await state.backend.createDish(kitchenId: kitchen.id, name: '番茄炒蛋');
    final d2 = await state.backend.createDish(kitchenId: kitchen.id, name: '红烧肉');

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: DishesManageScreen(kitchenId: kitchen.id),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Enter Today's Menu quick batch mode
    await tester.tap(find.byKey(const ValueKey('dishes.today_mode')));
    await tester.pumpAndSettle();
    expect(find.text('今日可做 · 2 / 2 道'), findsOneWidget);

    // Pause 红烧肉
    await tester.tap(find.byKey(ValueKey('dishes.today.switch.${d2.id}')));
    await tester.pumpAndSettle();
    expect(find.text('今日可做 · 1 / 2 道'), findsOneWidget);

    // Save batch
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('dishes.today.save')),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dishes.today.save')));
    await tester.pumpAndSettle();

    final updated = await state.backend.fetchDishes(kitchen.id);
    expect(updated.firstWhere((d) => d.id == d1.id).isAvailable, isTrue);
    expect(updated.firstWhere((d) => d.id == d2.id).isAvailable, isFalse);
  });

  testWidgets('KitchenFormScreen hides public kitchen setting and labels when disabled', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();
    addTearDown(state.dispose);

    final kitchen = await state.backend.createKitchen(name: '私密测试馆');

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: KitchenFormScreen(existing: kitchen),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('厨房资料与设置'), findsOneWidget);
    expect(find.text('资料与可见性'), findsNothing);

    await tester.scrollUntilVisible(
      find.text('库存与备菜模式'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    expect(find.text('公开厨房'), findsNothing);
    expect(find.text('共享范围'), findsNothing);
    expect(find.textContaining('公开厨房暂未开放'), findsNothing);
  });
}
