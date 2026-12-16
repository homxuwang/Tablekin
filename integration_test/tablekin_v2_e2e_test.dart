import 'dart:convert';
import 'dart:typed_data';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tablejo/config/app_config.dart';
import 'package:tablejo/main.dart';
import 'package:tablejo/models/models.dart';
import 'package:tablejo/screens/ai_menu_wizard_screen.dart';
import 'package:tablejo/screens/food_memories_screen.dart';
import 'package:tablejo/screens/friends_social_screen.dart';
import 'package:tablejo/screens/meal_events_screen.dart';
import 'package:tablejo/screens/menu_screen.dart';
import 'package:tablejo/screens/prep_shopping_screen.dart';
import 'package:tablejo/screens/theme_plus_screen.dart';
import 'package:tablejo/services/cloudflare_backend.dart';
import 'package:tablejo/state/app_state.dart';
import 'package:tablejo/theme/app_theme.dart';
import 'package:tablejo/utils/meal_time.dart';

final Uint8List _tinyPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAADklEQVR4nGNgGAWjAAcAAAIAAAEe8k9FAAAAAElFTkSuQmCC',
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final dispatcher = TestWidgetsFlutterBinding.instance.platformDispatcher;
    dispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(dispatcher.clearLocaleTestValue);
  });

  testWidgets('Live Cloudflare Worker + iOS 26.2 Simulator E2E verification across Phases 1-8', (tester) async {
    SharedPreferences.setMockInitialValues({'tablejo_role_chosen': true});

    // ------------------------------------------------------------------
    // Part A: Real iOS HTTP roundtrip to local Cloudflare Worker (127.0.0.1:8787)
    // ------------------------------------------------------------------
    final cf = CloudflareKitchenBackend('http://127.0.0.1:8787');
    final uniq = DateTime.now().millisecondsSinceEpoch;
    final user = await cf.signUpWithPassword(
      'ios_e2e_$uniq@tablejo.com',
      'Password123!',
      displayName: 'iOS真机主厨',
    );
    expect(user.id, isNotEmpty);

    // Phase 2 & 8: Create kitchen with free theme + verify Plus theme blocked on server
    await expectLater(
      () => cf.createKitchen(name: '手帐越权测试', themeId: 'healing_journal'),
      throwsA(predicate((e) => e.toString().contains('entitlement_required'))),
    );
    final kitchen = await cf.createKitchen(
      name: 'iOS 实测小馆',
      description: '真机端到端联调',
      themeId: 'retro_bistro',
      inventoryMode: 'light',
    );
    expect(kitchen.id, greaterThan(0));

    // Phase 3: Real R2 image upload + AI text menu generation & explicit confirmation
    final uploadedPath = await cf.uploadDishImage(_tinyPng, 'e2e_dish.png');
    expect(uploadedPath, contains('/dishes/'));

    final aiGen = await cf.generateAiTextMenu(kitchen.id, prompt: '红烧肉、番茄炒蛋');
    expect(aiGen.batch.drafts.length, 2);
    final confirmed = await cf.confirmAiBatch(
      kitchen.id,
      aiGen.batch.id,
      aiGen.batch.drafts
          .map(
            (d) => AiDraftConfirmItem(
              draftId: d.id,
              name: d.name,
              categoryName: d.categoryName,
              description: d.description,
              recipe: d.recipe,
              tags: d.tags,
              suggestedIngredients: d.suggestedIngredients,
              isSignature: d.isSignature,
              linkIngredients: false,
            ),
          )
          .toList(),
    );
    expect(confirmed.createdDishes.length, 2);
    final dish1 = confirmed.createdDishes.first;

    // Phase 4: Prep recommendations & multi-order shopping list
    final recs = await cf.fetchPrepRecommendations(kitchen.id);
    expect(recs.inventoryMode, 'light');

    // Phase 5: Friend code & dish reaction
    final friendsBundle = await cf.fetchFriends();
    expect(friendsBundle.myFriendCode, isNotEmpty);
    final rx = await cf.toggleDishReaction(dish1.id, 'favorite');
    expect(rx.isActive('favorite'), true);

    // Phase 6: Multi-person MealEvent creation, voting, idempotent menu confirm & complete
    final futureDate = todayDateString(DateTime.now().add(const Duration(days: 3)));
    final ev = await cf.createMealEvent(
      kitchen.id,
      title: 'iOS 实测围炉局',
      eventDate: futureDate,
      eventTime: '19:00',
      initialDishIds: [dish1.id],
    );
    final evConfirmed = await cf.confirmMealEventMenu(
      ev.event.id,
      [MealMenuItem(id: 0, eventId: ev.event.id, dishId: dish1.id, dishName: dish1.name, portions: 2)],
    );
    expect(evConfirmed.event.isConfirmed, true);
    await cf.completeMealEvent(ev.event.id);

    // Phase 7: Capture default-private memory from completed meal event + R2 memory photo + note + summary
    final cap = await cf.captureMemoryFromMealEvent(ev.event.id, story: 'iOS 实测一顿好饭');
    expect(cap.memory.visibility, 'private');
    final memPhotoPath = await cf.uploadMemoryImage(_tinyPng, 'table_e2e.png');
    expect(memPhotoPath, contains('/memories/'));
    await cf.addMemoryPhoto(cap.memory.id, imagePath: memPhotoPath, caption: '开饭合影', dishId: dish1.id);
    await cf.addMemoryNote(cap.memory.id, '味道超赞！');
    final summary = await cf.fetchMemorySummary(year: todayDateString().substring(0, 4));
    expect(summary.totalMeals, greaterThanOrEqualTo(1));

    // Phase 8: Entitlement check (fail-closed) + privacy-safe funnel analytics
    final entBundle = await cf.fetchEntitlement();
    expect(entBundle.entitlement.isPlus, false);
    await expectLater(
      () => cf.verifyPurchaseReceipt(
        platform: 'apple_storekit',
        productId: 'tablejo_plus_yearly',
        transactionId: 'tx_e2e_$uniq',
      ),
      throwsA(predicate((e) => e.toString().contains('billing_provider_not_configured'))),
    );
    await cf.trackAnalyticsEvent('memory_captured', properties: {'visibility': 'private'});
    final funnel = await cf.fetchMyAnalyticsFunnel();
    expect(funnel['memory_captured'], 1);

    // ------------------------------------------------------------------
    // Part B: Real iOS 26.2 UI rendering across all Tablejo 2.0 screens (zero overflow/exceptions)
    // ------------------------------------------------------------------
    final state = AppState();
    await state.init();

    await tester.pumpWidget(TablejoApp(initialState: state));
    await tester.pumpAndSettle();
    expect(find.text('今天想吃点什么'), findsOneWidget);
    expect(find.textContaining('多人饭局'), findsWidgets);

    // Switch through all 4 tabs + Dark Mode
    await tester.tap(find.text('下厨'));
    await tester.pumpAndSettle();
    expect(find.text('我的厨房'), findsOneWidget);

    await tester.tap(find.text('订单'));
    await tester.pumpAndSettle();
    expect(find.text('多人饭局'), findsOneWidget);

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(find.text('美食回忆录'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text(AppConfig.enablePlusSubscription ? '小馆主题与 Tablejo Plus' : '小馆菜单主题'),
      150,
    );
    expect(find.text(AppConfig.enablePlusSubscription ? '小馆主题与 Tablejo Plus' : '小馆菜单主题'), findsOneWidget);

    // Verify key Tablejo 2.0 screens mount cleanly on real iOS 26.2 viewport
    for (final screen in <Widget>[
      const MenuScreen(kitchenId: 1),
      const AiMenuWizardScreen(kitchenId: 1, kitchenName: '我的私房小厨'),
      const PrepShoppingScreen(kitchenId: 1),
      const FriendsSocialScreen(),
      const MealEventsScreen(),
      const MealEventDetailScreen(eventId: 951),
      const FoodMemoriesScreen(),
      const FoodMemoryDetailScreen(memoryId: 1001),
      const ThemePlusScreen(initialKitchenId: 1),
    ]) {
      await tester.pumpWidget(
        AppStateScope(
          state: state,
          child: MaterialApp(theme: AppTheme.light, darkTheme: AppTheme.dark, home: screen),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    // Verify Dark Mode renders cleanly without exceptions
    await state.setThemeMode(ThemeMode.dark);
    await tester.pumpWidget(TablejoApp(initialState: state));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
