import 'package:tablejo/utils/invite_links.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:tablejo/services/cloudflare_backend.dart';
import 'dart:typed_data';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tablejo/config/app_config.dart';
import 'package:tablejo/main.dart';
import 'package:tablejo/models/models.dart';
import 'package:tablejo/screens/ai_menu_wizard_screen.dart';
import 'package:tablejo/screens/auth_screen.dart';
import 'package:tablejo/screens/dish_detail_screen.dart';
import 'package:tablejo/screens/food_memories_screen.dart';
import 'package:tablejo/screens/friends_social_screen.dart';
import 'package:tablejo/screens/kitchen_form_screen.dart';
import 'package:tablejo/screens/meal_events_screen.dart';
import 'package:tablejo/screens/menu_screen.dart';
import 'package:tablejo/screens/prep_shopping_screen.dart';
import 'package:tablejo/screens/theme_plus_screen.dart';
import 'package:tablejo/screens/wish_pool_screen.dart';
import 'package:tablejo/services/local_demo_backend.dart';
import 'package:tablejo/state/app_state.dart';
import 'package:tablejo/theme/app_theme.dart';
import 'package:tablejo/utils/availability.dart';
import 'package:tablejo/utils/meal_time.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    final dispatcher = TestWidgetsFlutterBinding.instance.platformDispatcher;
    dispatcher.localeTestValue = const Locale('zh', 'CN');
    addTearDown(dispatcher.clearLocaleTestValue);
  });

  test('invite routes validate the host and code', () {
    expect(inviteCodeFromLink(Uri.parse('tablejo://join?code=abc123')), 'ABC123');
    expect(inviteCodeFromLink(Uri.parse('${AppConfig.productionApiBaseUrl}/invite/aB12')), 'AB12');
    expect(inviteCodeFromLink(Uri.parse('https://example.org/invite/aB12')), isNull);
    expect(inviteCodeFromLink(Uri.parse('tablejo://join?code=a%2Fb')), isNull);
  });

  test('retryable outage keeps session, confirmed expiry clears it', () async {
    const key = 'tablejo_cf_jwt_token_v1';
    SharedPreferences.setMockInitialValues({key: 'test-token'});
    var status = 503;
    final backend = CloudflareKitchenBackend('https://example.test', client: MockClient((request) async {
      expect(request.headers['Authorization'], 'Bearer test-token');
      return http.Response(status == 401 ? '{"error":"session_expired"}' : '{}', status);
    }));
    await expectLater(backend.restoreSession(), throwsException);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(key), 'test-token');
    status = 401;
    expect(await backend.restoreSession(), isNull);
    expect(prefs.getString(key), isNull);
  });

  group('Availability & MealTime logic', () {
    test('smart mode ignores counts and exact mode excludes reserved stock', () {
      const dishes = [Dish(id: 1, kitchenId: 1, name: '汤')];
      const pantry = [Ingredient(id: 1, kitchenId: 1, name: '水', unit: 'ml', stock: 50, reservedStock: 40)];
      const recipes = [DishIngredient(kitchenId: 1, dishId: 1, ingredientId: 1, amount: 20)];
      expect(buildAvailability(dishes, pantry, recipes)[1]!.blocked, isTrue);
      expect(buildAvailability(dishes, pantry, recipes, smart: true)[1]!.blocked, isFalse);
      expect(checkOrderAvailability(dishes, pantry, recipes, {1: 1}).ok, isFalse);
    });

    test('buildAvailability computes canMake and lacks accurately', () {
      const dishes = [
        Dish(id: 1, kitchenId: 1, name: '红烧排骨'),
        Dish(id: 2, kitchenId: 1, name: '清炒时蔬'),
      ];
      const ingredients = [
        Ingredient(id: 10, kitchenId: 1, name: '猪肋排', unit: '克', stock: 700),
      ];
      const recipes = [
        DishIngredient(kitchenId: 1, dishId: 1, ingredientId: 10, amount: 300),
      ];

      final map = buildAvailability(dishes, ingredients, recipes);
      expect(map[1]?.canMake, 2);
      expect(map[1]?.soldOut, false);
      expect(map[2]?.canMake, isNull);
    });

    test('checkOrderAvailability detects shortage across dishes', () {
      const dishes = [
        Dish(id: 1, kitchenId: 1, name: '番茄炒蛋'),
        Dish(id: 2, kitchenId: 1, name: '鸡蛋羹'),
      ];
      const ingredients = [
        Ingredient(id: 10, kitchenId: 1, name: '鸡蛋', unit: '个', stock: 4),
      ];
      const recipes = [
        DishIngredient(kitchenId: 1, dishId: 1, ingredientId: 10, amount: 3),
        DishIngredient(kitchenId: 1, dishId: 2, ingredientId: 10, amount: 2),
      ];

      final check = checkOrderAvailability(dishes, ingredients, recipes, {1: 1, 2: 1});
      expect(check.ok, false);
      expect(check.problems.length, 1);
      expect(check.problems.first.needed, 5);
      expect(check.problems.first.short, 1);
    });

    test('expired & expiringSoon ingredients and linkIngredients toggle work properly', () {
      final now = DateTime.now();
      const dishes = [
        Dish(id: 1, kitchenId: 1, name: '豆腐汤'),
        Dish(id: 2, kitchenId: 1, name: '番茄炒蛋'),
      ];
      final ingredients = [
        Ingredient(
          id: 10,
          kitchenId: 1,
          name: '嫩豆腐',
          unit: '盒',
          stock: 2,
          expiresAt: now.subtract(const Duration(days: 1)),
        ),
        Ingredient(
          id: 11,
          kitchenId: 1,
          name: '番茄',
          unit: '个',
          stock: 4,
          expiresAt: now.add(const Duration(days: 1)),
        ),
      ];
      const recipes = [
        DishIngredient(kitchenId: 1, dishId: 1, ingredientId: 10, amount: 1),
        DishIngredient(kitchenId: 1, dishId: 2, ingredientId: 11, amount: 2),
      ];

      expect(ingredients[0].isExpired, true);
      expect(ingredients[1].isExpiringSoon, true);

      // When linked (default): expired blocks dish 1, expiringSoon warns dish 2
      final linked = buildAvailability(dishes, ingredients, recipes, linkIngredients: true);
      expect(linked[1]?.hasExpired, true);
      expect(linked[1]?.blocked, true);
      expect(linked[1]?.text, '食材已过期');
      expect(linked[2]?.hasExpiringSoon, true);
      expect(linked[2]?.blocked, false);

      final linkedOrder = checkOrderAvailability(
        dishes,
        ingredients,
        recipes,
        {1: 1},
        linkIngredients: true,
      );
      expect(linkedOrder.ok, false);
      expect(linkedOrder.hasExpired, true);

      // When unlinked: neither shortage nor expiration blocks menu or ordering
      final unlinked = buildAvailability(dishes, ingredients, recipes, linkIngredients: false);
      expect(unlinked[1]?.blocked, false);
      expect(unlinked[1]?.canMake, isNull);

      final unlinkedOrder = checkOrderAvailability(
        dishes,
        ingredients,
        recipes,
        {1: 1},
        linkIngredients: false,
      );
      expect(unlinkedOrder.ok, true);
    });

    test('validateMealSchedule rejects asap on future date and invalid range', () {
      final tomorrow = todayDateString(DateTime.now().add(const Duration(days: 1)));
      expect(
        validateMealSchedule(orderDate: tomorrow, mealTimeType: 'asap'),
        isNotNull,
      );
      expect(
        validateMealSchedule(
          orderDate: todayDateString(),
          mealTimeType: 'range',
          start: '19:00',
          end: '18:00',
        ),
        isNotNull,
      );
      expect(
        validateMealSchedule(
          orderDate: tomorrow,
          mealTimeType: 'point',
          start: '18:30',
        ),
        isNull,
      );
    });
  });

  group('LocalDemoKitchenBackend end-to-end flow', () {
    test('place order, ack, accept with stock deduction, and finish', () async {
      final backend = LocalDemoKitchenBackend();
      final dishes = await backend.fetchDishes(1);
      final ribs = dishes.firstWhere((d) => d.name == '秘制红烧排骨');

      final beforeIngs = await backend.fetchIngredients(1);
      final beforeRibsStock = beforeIngs.firstWhere((i) => i.name == '猪肋排').stock;

      final order = await backend.createOrder(
        kitchenId: 1,
        items: [CartEntry(dish: ribs, count: 1)],
        dinerName: '测试好友',
        orderDate: todayDateString(),
        mealTimeType: 'asap',
      );
      expect(order.status, 'pending');

      await backend.ackOrder(order.id);
      final acked = await backend.fetchOrder(order.id);
      expect(acked?.ackedAt, isNotNull);

      final acceptRes = await backend.acceptOrder(order.id);
      expect(acceptRes.ok, true);

      final afterIngs = await backend.fetchIngredients(1);
      final afterRibsStock = afterIngs.firstWhere((i) => i.name == '猪肋排').stock;
      expect(afterRibsStock, beforeRibsStock - 350);

      await backend.finishOrder(order.id);
      final done = await backend.fetchOrder(order.id);
      expect(done?.status, 'done');
    });

    test('recount detects stock conflict when expectedStock is stale', () async {
      final backend = LocalDemoKitchenBackend();
      await expectLater(
        () => backend.adjustStock(
          ingredientId: 100,
          mode: 'recount',
          value: 500,
          expectedStock: 100, // stale
        ),
        throwsA(predicate((e) => e.toString().contains('stock_changed'))),
      );
    });

    test('join kitchen by invite code works', () async {
      final backend = LocalDemoKitchenBackend();
      final joined = await backend.joinKitchenByCode('MING2026', nickname: '老铁');
      expect(joined.name, '阿明的小灶');
      final mine = await backend.fetchMyKitchens();
      expect(mine.any((k) => k.id == joined.id), true);
    });

    test('upload, sign, update, and clear custom kitchen cover image', () async {
      final backend = LocalDemoKitchenBackend();
      final samplePng = Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]);
      final path = await backend.uploadKitchenCover(samplePng, 'my_kitchen.png');
      expect(path.startsWith('demo-cover://'), true);

      final signed = await backend.signImageUrls([path]);
      expect(signed[path]?.startsWith('data:image/png;base64,'), true);

      final updated = await backend.updateKitchen(
        1,
        name: '我的私房小厨',
        description: '更新简介',
        isPublic: true,
        coverPath: path,
      );
      expect(updated.coverPath, path);

      final cleared = await backend.updateKitchen(
        1,
        name: '我的私房小厨',
        description: '更新简介',
        isPublic: true,
        clearCover: true,
      );
      expect(cleared.coverPath, isNull);
    });

    test('dish ratings, single-kitchen stats, and global kitchen stats compute accurately', () async {
      final backend = LocalDemoKitchenBackend();
      final saved = await backend.submitDishRating(
        kitchenId: 2,
        dishId: 202,
        orderId: 999,
        score: 5,
        comment: '很香',
        raterName: '测试',
      );
      expect(saved.score, 5);

      final dishRatings = await backend.fetchDishRatings(dishId: 202);
      expect(dishRatings.length, 1);
      expect(dishRatings.first.comment, '很香');

      final k2Stats = await backend.fetchDishStats(kitchenId: 2);
      final chicken = k2Stats.firstWhere((d) => d.dishId == 202);
      expect(chicken.avgScore, 5.0);
      expect(chicken.ratingCount, 1);

      final globalStats = await backend.fetchAllKitchenStats();
      expect(globalStats.length, greaterThanOrEqualTo(3));
      expect(globalStats.any((k) => k.kitchenId == 1 && k.ratingCount >= 3), true);
    });

    test('menu update red-dot toggle and markDishesSeen state work properly', () async {
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      await state.init();

      final newDish = Dish(
        id: 888,
        kitchenId: 2,
        name: '新菜测试',
        createdAt: DateTime.now(),
      );
      expect(state.showMenuUpdateBadges, true);
      expect(state.isDishUnseen(newDish, isOwnKitchen: false), true);
      expect(state.isDishUnseen(newDish, isOwnKitchen: true), false);

      await state.setShowMenuUpdateBadges(false);
      expect(state.isDishUnseen(newDish, isOwnKitchen: false), false);

      await state.setShowMenuUpdateBadges(true);
      expect(state.isDishUnseen(newDish, isOwnKitchen: false), true);

      await state.markDishesSeen([888]);
      expect(state.isDishUnseen(newDish, isOwnKitchen: false), false);
    });

    test('kitchen linkIngredients toggle skips stock check/deduction and ingredient expiresAt persists', () async {
      final backend = LocalDemoKitchenBackend();
      final ing = await backend.createIngredient(
        kitchenId: 1,
        name: '牛奶',
        unit: '盒',
        initialStock: 1,
        expiresAt: DateTime.now().add(const Duration(days: 2)),
      );
      expect(ing.isExpiringSoon, true);

      final cleared = await backend.updateIngredient(
        ing.id,
        name: ing.name,
        unit: ing.unit,
        alertThreshold: ing.alertThreshold,
        clearExpiresAt: true,
      );
      expect(cleared.expiresAt, isNull);

      // Turn off linkIngredients on Kitchen #1 -> shrimp dish (stock 0) can still be accepted
      final updatedKitchen = await backend.updateKitchen(
        1,
        name: '我的私房小厨',
        description: '家常菜',
        isPublic: true,
        linkIngredients: false,
      );
      expect(updatedKitchen.linkIngredients, false);

      final dishes = await backend.fetchDishes(1);
      final shrimp = dishes.firstWhere((d) => d.id == 103);
      final order = await backend.createOrder(
        kitchenId: 1,
        items: [CartEntry(dish: shrimp, count: 1)],
        dinerName: '测试',
        orderDate: todayDateString(),
        mealTimeType: 'asap',
      );
      final acceptRes = await backend.acceptOrder(order.id);
      expect(acceptRes.ok, true);
    });

    test('Phase 1 RBAC roles, scoped invite links, revocation, and derived availability', () async {
      final backend = LocalDemoKitchenBackend();

      // Verify seeded roles: owner on kitchen 1, guest on friend kitchens 2 & 3
      final myKitchens = await backend.fetchMyKitchens();
      final k1 = myKitchens.firstWhere((k) => k.id == 1);
      final k2 = myKitchens.firstWhere((k) => k.id == 2);
      expect(k1.isOwner, true);
      expect(k1.canManage, true);
      expect(k1.roleText, '店主');
      expect(k2.isGuest, true);
      expect(k2.canManage, false);
      expect(k2.roleText, '食客');

      // Backward compatibility: legacy 'member' role maps to 'chef'
      final legacyChef = KitchenMember(
        id: 99,
        kitchenId: 1,
        userId: 'u-legacy',
        role: 'member',
        nickname: '老搭档',
        createdAt: DateTime.now(),
      );
      expect(legacyChef.isChef, true);
      expect(legacyChef.canManage, true);
      expect(legacyChef.roleText, '共同主厨');

      // Create guest & chef invite links and revoke one
      final guestLink = await backend.createKitchenInvite(1, role: 'guest', expiresInDays: 7);
      final chefLink = await backend.createKitchenInvite(1, role: 'chef', expiresInDays: 7);
      expect(guestLink.isGuestInvite, true);
      expect(chefLink.isChefInvite, true);
      expect(guestLink.shareUrl.contains(guestLink.code), true);

      await backend.revokeKitchenInvite(guestLink.id);
      await expectLater(
        () => backend.joinKitchenByCode(guestLink.code),
        throwsA(predicate((e) => e.toString().contains('invite_revoked'))),
      );

      // Update member role chef -> guest -> chef, and protect owner role
      final members = await backend.fetchMembers(1);
      final partner = members.firstWhere((m) => !m.isOwner);
      final demoted = await backend.updateMemberRole(partner.id, 'guest');
      expect(demoted.isGuest, true);
      expect(demoted.canManage, false);

      final promoted = await backend.updateMemberRole(partner.id, 'chef');
      expect(promoted.isChef, true);
      expect(promoted.canManage, true);

      final owner = members.firstWhere((m) => m.isOwner);
      await expectLater(
        () => backend.updateMemberRole(owner.id, 'guest'),
        throwsA(predicate((e) => e.toString().contains('cannot_change_owner_role'))),
      );

      // Derived availability works for guest without raw pantry exposure
      final avail = await backend.fetchKitchenAvailability(1);
      expect(avail.isNotEmpty, true);
    });

    test('Phase 2 private bistro fields, status toggle, theme presets, and signature dishes', () async {
      final backend = LocalDemoKitchenBackend();

      final created = await backend.createKitchen(
        name: '山谷小酒馆',
        description: '周末营业',
        themeId: 'olive_garden',
        chefBio: '阿山 · 热爱炖汤',
        story: '为喜欢的人，留一双筷子',
        openStatus: 'reservation',
        bookingHours: '周六 18:00 后',
        menuStyle: 'card',
      );
      expect(created.themeId, 'olive_garden');
      expect(created.openStatus, 'reservation');
      expect(created.openStatusText, '仅接受预约');
      expect(created.menuStyle, 'card');
      expect(KitchenThemePreset.byId(created.themeId).name, '橄榄花园');

      final closed = await backend.updateKitchenStatus(created.id, openStatus: 'closed');
      expect(closed.isClosed, true);
      expect(closed.openStatusText, '暂时打烊');

      final sigDish = await backend.createDish(
        kitchenId: created.id,
        name: '慢炖牛尾汤',
        isSignature: true,
      );
      expect(sigDish.isSignature, true);
    });

    test('Phase 3 AI draft staging isolation, confirmation, and safe non-linking default', () async {
      final backend = LocalDemoKitchenBackend();
      final k = await backend.createKitchen(name: 'AI 测试小馆');
      final beforeDishes = await backend.fetchDishes(k.id);
      expect(beforeDishes, isEmpty);

      final gen = await backend.generateAiTextMenu(
        k.id,
        prompt: '红烧肉、番茄炒蛋、拍黄瓜',
      );
      expect(gen.batch.drafts.length, 3);
      expect(gen.batch.status, 'draft');

      // Drafts must NOT enter real dishes before explicit confirmation
      expect((await backend.fetchDishes(k.id)), isEmpty);
      expect((await backend.fetchAiDraftBatches(k.id)).length, 1);

      final confirmRes = await backend.confirmAiBatch(
        k.id,
        gen.batch.id,
        gen.batch.drafts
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
      expect(confirmRes.createdDishes.length, 3);
      expect(confirmRes.linkedRecipeCount, 0);
      expect((await backend.fetchDishes(k.id)).length, 3);
      expect((await backend.fetchRecipes(kitchenId: k.id)), isEmpty);
      expect((await backend.fetchAiDraftBatches(k.id)), isEmpty);
    });

    test('Phase 4 three inventory modes, future reservation shortage-allow, recommendations, and shopping list', () async {
      final backend = LocalDemoKitchenBackend();
      final k = await backend.createKitchen(name: '智能备菜小馆', inventoryMode: 'light');
      expect(k.isLightMode, true);
      expect(k.linkIngredients, false);

      final d1 = await backend.createDish(kitchenId: k.id, name: '招牌红烧肉', isSignature: true);
      await backend.updateDishPrepStatus(d1.id, 'need_buy');
      final lightRecs = await backend.fetchPrepRecommendations(k.id);
      expect(lightRecs.inventoryMode, 'light');
      expect(lightRecs.needBuy.length, 1);

      // Switch to exact mode and test future reservation shortage-allow + reservation consume/release
      await backend.updateKitchenInventoryMode(k.id, 'exact');
      final pork = await backend.createIngredient(
        kitchenId: k.id,
        name: '五花肉',
        unit: 'g',
        initialStock: 300,
      );
      await backend.replaceDishIngredients(d1.id, k.id, [
        DishIngredient(kitchenId: k.id, dishId: d1.id, ingredientId: pork.id, amount: 500),
      ]);

      final futureDate = todayDateString(DateTime.now().add(const Duration(days: 3)));
      final futureOrder = await backend.createOrder(
        kitchenId: k.id,
        items: [CartEntry(dish: d1, count: 1)],
        dinerName: '朋友',
        orderDate: futureDate,
        mealTimeType: 'point',
        mealTimeStart: '19:00',
      );
      final acc = await backend.acceptOrder(futureOrder.id);
      expect(acc.ok, true);
      expect(acc.isReservation, true);
      expect(acc.reservedCount, 1);
      expect(acc.shoppingAdded, 1);

      final ingsAfterReserve = await backend.fetchIngredients(k.id);
      expect(ingsAfterReserve.first.stock, 300);
      expect(ingsAfterReserve.first.reservedStock, 300);

      // Generate shopping list & check off with restock
      final shop = await backend.generateShoppingList(k.id);
      expect(shop.items.isNotEmpty, true);
      await backend.updateShoppingListItem(shop.items.first.id, checked: true, restock: true);
      final ingsAfterRestock = await backend.fetchIngredients(k.id);
      expect(ingsAfterRestock.first.stock, 500);

      // Finish order consumes 300g reservation -> stock becomes 200g, reserved becomes 0
      await backend.finishOrder(futureOrder.id);
      final ingsAfterFinish = await backend.fetchIngredients(k.id);
      expect(ingsAfterFinish.first.stock, 200);
      expect(ingsAfterFinish.first.reservedStock, 0);
    });

    test('Phase 5 independent friends, wishes, treat invitations, reactions, feed, and block', () async {
      final backend = LocalDemoKitchenBackend();

      final fBundle = await backend.fetchFriends();
      expect(fBundle.myFriendCode, isNotEmpty);
      expect(fBundle.friends.length, 2);

      // Dish wish create & respond with convertToDish
      final wish = await backend.createDishWish(1, dishName: '鲜虾云吞面', note: '周末想吃');
      final responded = await backend.respondDishWish(
        wish.id,
        action: 'accept',
        reply: '安排！',
        convertToDish: true,
      );
      expect(responded.status, 'accepted');
      expect(responded.createdDishId, isNotNull);

      // Treat invitation create & RSVP
      final invsBefore = await backend.fetchTreatInvitations();
      expect(invsBefore.received.isNotEmpty, true);
      final rsvp = await backend.rsvpTreatInvitation(
        invsBefore.received.first.id,
        status: 'accepted',
        note: '一定到！',
      );
      expect(rsvp.status, 'accepted');

      // Dish reaction toggle + favorites
      final rx = await backend.toggleDishReaction(101, 'favorite');
      expect(rx.isActive('favorite'), true);
      final favs = await backend.fetchFavoriteDishes();
      expect(favs.any((d) => d.id == 101), true);

      // Block friend hides their kitchen from visit list
      final friendToBlock = fBundle.friends.first;
      await backend.blockUser(friendToBlock.friendUserId);
      final visitAfterBlock = await backend.fetchVisitKitchens();
      expect(
        visitAfterBlock.friendKitchens.any((k) => k.ownerId == friendToBlock.friendUserId),
        false,
      );
    });

    test('Phase 6 multi-person meal event voting, potluck tasks, idempotent confirm with Phase 4 reuse, and completion', () async {
      final backend = LocalDemoKitchenBackend();

      // Switch kitchen 1 to exact mode & create a future meal event
      await backend.updateKitchenInventoryMode(1, 'exact');
      final futureDate = todayDateString(DateTime.now().add(const Duration(days: 5)));
      final created = await backend.createMealEvent(
        1,
        title: '周五深夜食堂',
        description: '自带饮品，轻松小聚',
        eventDate: futureDate,
        eventTime: '19:30',
        locationNote: '我家客厅',
        initialDishIds: [101],
      );
      expect(created.event.status, 'voting');
      expect(created.candidates.length, 1);

      // Nominate another candidate & toggle vote
      final c2 = await backend.addMealCandidate(
        created.event.id,
        dishId: 102,
        dishName: '番茄炒蛋',
        note: '经典必点',
      );
      expect(c2.voteCount, 1);
      await backend.toggleMealCandidateVote(created.event.id, c2.id);
      final afterUnvote = await backend.fetchMealEventDetail(created.event.id);
      expect(afterUnvote.candidates.firstWhere((c) => c.id == c2.id).voteCount, 0);

      // Add, claim, and complete potluck task (no payment/AA)
      final task = await backend.addMealTask(
        created.event.id,
        kind: 'bring_drink',
        title: '带两瓶气泡水',
      );
      expect(task.status, 'open');
      await backend.claimMealTask(created.event.id, task.id);
      await backend.toggleMealTaskDone(created.event.id, task.id);
      final withTask = await backend.fetchMealEventDetail(created.event.id);
      expect(withTask.tasks.firstWhere((t) => t.id == task.id).status, 'done');

      // Confirm final menu -> creates single linked order & reuses Phase 4 reservation/procurement
      final confirmed = await backend.confirmMealEventMenu(
        created.event.id,
        [
          MealMenuItem(
            id: 0,
            eventId: created.event.id,
            dishId: 101,
            dishName: '红烧排骨',
            portions: 2,
          ),
        ],
      );
      expect(confirmed.event.isConfirmed, true);
      expect(confirmed.event.linkedOrderId, isNotNull);
      expect(confirmed.menuItems.length, 1);

      // Re-confirming must throw meal_event_already_confirmed (idempotency guard)
      await expectLater(
        () => backend.confirmMealEventMenu(
          created.event.id,
          [
            MealMenuItem(
              id: 0,
              eventId: created.event.id,
              dishId: 101,
              dishName: '红烧排骨',
              portions: 1,
            ),
          ],
        ),
        throwsA(predicate((e) => e.toString().contains('meal_event_already_confirmed'))),
      );

      // Complete meal event cleanly
      await backend.completeMealEvent(created.event.id);
      final completed = await backend.fetchMealEventDetail(created.event.id);
      expect(completed.event.isCompleted, true);
    });

    test('Phase 7 food memories: default-private capture, idempotency, collaborative photo/note, dish story, and summary', () async {
      final backend = LocalDemoKitchenBackend();

      final initialMems = await backend.fetchMemories();
      expect(initialMems.length, greaterThanOrEqualTo(2));

      // Capture from seeded meal event 951 -> defaults to 'private'
      final cap1 = await backend.captureMemoryFromMealEvent(951, story: '大伙一起烤肉聊天');
      expect(cap1.alreadyExists, false);
      expect(cap1.memory.visibility, 'private');

      // Idempotent second capture returns same memory
      final cap2 = await backend.captureMemoryFromMealEvent(951);
      expect(cap2.alreadyExists, true);
      expect(cap2.memory.id, cap1.memory.id);

      // Update visibility -> participants & add collaborative photo + note
      final updated = await backend.updateMemory(cap1.memory.id, visibility: 'participants');
      expect(updated.visibility, 'participants');

      final imgPath = await backend.uploadMemoryImage(Uint8List.fromList([137, 80, 78, 71]), 'dinner.png');
      final ph = await backend.addMemoryPhoto(cap1.memory.id, imagePath: imgPath, caption: '开饭大合照', dishId: 101);
      expect(ph.caption, '开饭大合照');

      final note = await backend.addMemoryNote(cap1.memory.id, '下次还来蹭饭！');
      expect(note.content, '下次还来蹭饭！');

      // Dish story & real stats
      await backend.updateDishStory(101, '焦糖冰糖小火慢炖，香气四溢');
      final dishStory = await backend.fetchDishStory(101);
      expect(dishStory.story, '焦糖冰糖小火慢炖，香气四溢');
      expect(dishStory.memoryCount, greaterThanOrEqualTo(2));
      expect(dishStory.photoPaths.contains(imgPath), true);

      // Annual summary computes real stats
      final year = todayDateString().substring(0, 4);
      final summary = await backend.fetchMemorySummary(year: year);
      expect(summary.totalMeals, greaterThanOrEqualTo(3));
      expect(summary.totalPhotos, greaterThanOrEqualTo(1));
      expect(summary.topDishes.isNotEmpty, true);
    });

    test('Phase 8 Theme Engine, entitlement Plus gating, fail-closed billing, and privacy-safe analytics', () async {
      final backend = LocalDemoKitchenBackend();

      expect(KitchenThemePreset.all.length, 6);
      expect(KitchenThemePreset.freePresets.length, 3);

      // Free user cannot create kitchen with Plus theme
      await expectLater(
        () => backend.createKitchen(name: '手帐测试', themeId: 'healing_journal'),
        throwsA(predicate((e) => e.toString().contains('entitlement_required'))),
      );

      // Fail-closed non-sandbox billing rejects forged verification
      await expectLater(
        () => backend.verifyPurchaseReceipt(
          platform: 'apple_storekit',
          productId: 'tablejo_plus_yearly',
          transactionId: 'tx-fake',
        ),
        throwsA(predicate((e) => e.toString().contains('billing_provider_not_configured'))),
      );

      // Sandbox verification unlocks all 6 themes & 200 daily AI quota
      final ent = await backend.verifyPurchaseReceipt(
        platform: 'sandbox_dev',
        productId: 'tablejo_plus_yearly',
        transactionId: 'tx-demo-001',
      );
      expect(ent.isPlus, true);
      expect(ent.aiDailyQuota, 200);
      expect(ent.isThemeUnlocked('healing_journal'), true);

      final plusKitchen = await backend.createKitchen(name: '手帐小馆', themeId: 'healing_journal');
      expect(plusKitchen.themeId, 'healing_journal');

      // Analytics funnel tracking & opt-out
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      await state.init();
      await state.setAnalyticsOptIn(false);
      await state.trackFunnelEvent('theme_applied', properties: {'theme_id': 'retro_bistro'});
      expect((await state.backend.fetchMyAnalyticsFunnel()).isEmpty, true);

      await state.setAnalyticsOptIn(true);
      await state.trackFunnelEvent('theme_applied', properties: {'theme_id': 'retro_bistro'});
      expect((await state.backend.fetchMyAnalyticsFunnel())['theme_applied'], 1);
    });
  });

  testWidgets('TablejoApp renders 4 iOS tabs, onboarding guide, and switches theme mode cleanly', (tester) async {
    SharedPreferences.setMockInitialValues({'tablejo_role_chosen': true});
    final state = AppState();
    await state.init();

    await tester.pumpWidget(TablejoApp(initialState: state));
    await tester.pumpAndSettle();

    expect(find.text('今天想吃点什么'), findsOneWidget);
    expect(find.text('逛厨房'), findsOneWidget);
    expect(find.text('下厨'), findsOneWidget);
    expect(find.text('订单'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);

    await tester.tap(find.text('下厨'));
    await tester.pumpAndSettle();
    expect(find.text('我的厨房'), findsOneWidget);

    await tester.tap(find.text('订单'));
    await tester.pumpAndSettle();
    expect(find.text('我点的'), findsOneWidget);
    expect(find.textContaining('进行中 ·'), findsWidgets);
    await tester.tap(find.text('我点的'));
    await tester.pumpAndSettle();
    state.openReceivedOrders();
    await tester.pumpAndSettle();
    expect(find.textContaining('找我做的'), findsOneWidget);

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('主题模式'), 150);
    expect(find.text('主题模式'), findsOneWidget);

    await state.setThemeMode(ThemeMode.dark);
    await tester.pumpAndSettle();
    expect(state.themeMode, ThemeMode.dark);

    // MenuScreen renders retro bistro signature section & operating status badge
    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const MenuScreen(kitchenId: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('主厨招牌推荐'), findsOneWidget);
    expect(find.text('今日营业'), findsOneWidget);
  });

  testWidgets('v1 friends-only default flag & AuthScreen shows configured Google login', (tester) async {
    expect(AppConfig.enablePublicKitchens, false);

    SharedPreferences.setMockInitialValues({'tablejo_role_chosen': true});
    final state = AppState();
    await state.init();

    await tester.pumpWidget(
      TablejoApp(initialState: state),
    );
    await tester.pumpAndSettle();
    expect(find.text('亲友的厨房'), findsOneWidget);

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: const MaterialApp(home: AuthScreen()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('一桌人'), findsOneWidget);
    expect(find.text('通过 Google 登录'), findsOneWidget);
    expect(find.text('或使用邮箱'), findsOneWidget);
    expect(find.text('登录'), findsWidgets);
  });

  testWidgets('Phase 3 AiMenuWizardScreen generates text drafts and confirms into kitchen menu', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();

    final beforeCount = (await state.backend.fetchDishes(1)).length;

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const AiMenuWizardScreen(kitchenId: 1, kitchenName: '我家小厨房'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('AI 极速建菜'), findsOneWidget);
    expect(find.text('一句话建菜'), findsOneWidget);
    expect(find.text('拍照/导图'), findsOneWidget);
    expect(find.text('菜谱提取'), findsOneWidget);

    // Tap preset chip and generate drafts
    await tester.tap(find.text('家常下饭 5 道'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('生成菜单草稿'));
    await tester.pumpAndSettle();

    expect(find.text('审核草稿并确认'), findsOneWidget);
    expect(find.text('确认加入菜单（5 道菜）'), findsOneWidget);

    // Still not inserted into real menu before pressing confirm
    expect((await state.backend.fetchDishes(1)).length, beforeCount);

    // Confirm drafts into menu
    await tester.tap(find.text('确认加入菜单（5 道菜）'));
    await tester.pumpAndSettle();

    final afterCount = (await state.backend.fetchDishes(1)).length;
    expect(afterCount, beforeCount + 5);
  });

  testWidgets('Phase 4 PrepShoppingScreen renders recommendations and multi-order shopping list cleanly', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const PrepShoppingScreen(kitchenId: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('智能备菜与采购'), findsOneWidget);
    expect(find.text('今日可做推荐'), findsOneWidget);
    expect(find.text('多订单采购清单'), findsOneWidget);

    await tester.tap(find.text('多订单采购清单'));
    await tester.pumpAndSettle();
    expect(find.text('从订单合并生成采购清单'), findsOneWidget);
  });

  testWidgets('Phase 5 FriendsSocialScreen and WishPoolScreen render cleanly', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const FriendsSocialScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('好友与请客'), findsOneWidget);
    expect(find.text('我的专属好友码'), findsOneWidget);

    await tester.tap(find.textContaining('请客函'));
    await tester.pumpAndSettle();
    expect(find.text('发一张请客邀请函'), findsOneWidget);

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const WishPoolScreen(kitchenId: 1, kitchenName: '我的私房小厨', canManage: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('我的私房小厨 · 许愿池'), findsOneWidget);
    expect(find.text('回复许愿'), findsOneWidget);
  });

  testWidgets('Phase 6 MealEventsScreen and MealEventDetailScreen render cleanly', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const MealEventsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('多人饭局'), findsOneWidget);
    expect(find.text('发起饭局'), findsOneWidget);
    expect(find.text('周末好友围炉小聚'), findsOneWidget);

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const MealEventDetailScreen(eventId: 951),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('周末好友围炉小聚'), findsWidgets);
    expect(find.textContaining('共同选菜与投票'), findsOneWidget);
    expect(find.text('回复邀请和填写忌口'), findsOneWidget);
    await tester.drag(find.byType(ListView).first, const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(find.textContaining('聚餐分工带菜'), findsOneWidget);
    expect(find.text('主厨敲定最终菜单与份数'), findsOneWidget);
  });

  testWidgets('Phase 7 FoodMemoriesScreen, Detail, ShareCard, and DishDetail story render cleanly', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();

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

    expect(find.text('美食回忆录'), findsOneWidget);
    expect(find.text('时间轴'), findsOneWidget);
    expect(find.text('用餐日历'), findsOneWidget);
    expect(find.text('照片墙'), findsOneWidget);
    expect(find.text('雨夜的一锅红烧排骨'), findsOneWidget);

    await tester.tap(find.text('用餐日历'));
    await tester.pumpAndSettle();
    expect(find.textContaining('天有记录'), findsOneWidget);

    await tester.tap(find.text('照片墙'));
    await tester.pumpAndSettle();
    expect(find.text('照片墙还是空的'), findsOneWidget);

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const FoodMemoryDetailScreen(memoryId: 1001),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('当晚菜单'), findsOneWidget);
    expect(find.textContaining('餐桌相册'), findsOneWidget);
    expect(find.textContaining('同桌留言'), findsOneWidget);

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const Scaffold(body: MemoryShareCardSheet()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('餐桌回忆分享卡'), findsOneWidget);
    expect(find.text('保存 / 分享'), findsOneWidget);
    expect(find.text('复制文字'), findsOneWidget);

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const DishDetailScreen(dishId: 101, canEdit: true),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('菜品故事与制作记录'), 200);
    expect(find.text('菜品故事与制作记录'), findsOneWidget);
  });

  testWidgets('Phase 8 ThemePlusScreen renders 6 data-driven themes and transparent Plus center cleanly', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const ThemePlusScreen(initialKitchenId: 1, showPlusOverride: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('小馆主题与 Plus'), findsOneWidget);
    expect(find.text('复古小馆'), findsWidgets);
    expect(find.text('治愈手帐风'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Tablejo Plus 权益说明'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Tablejo Plus 权益说明'), findsOneWidget);
    expect(find.textContaining('永久免费'), findsWidgets);
  });

  testWidgets('KitchenFormScreen renders all 6 themes in 2-column grid with Plus gating on narrow viewport', (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const KitchenFormScreen(showPlusOverride: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final more = find.text('更多设置 · 营业、风格与库存');
    expect(find.byType(TextField), findsOneWidget);
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('法式烘焙沙龙'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('小馆风格氛围（6 套主题）'), findsOneWidget);
    expect(find.text('预览 / Plus'), findsOneWidget);
    expect(find.text('复古小馆'), findsOneWidget);
    expect(find.text('日式暖木食堂'), findsOneWidget);
    expect(find.text('橄榄花园'), findsOneWidget);
    expect(find.text('治愈手帐风'), findsOneWidget);
    expect(find.text('深夜酒馆'), findsOneWidget);
    expect(find.text('法式烘焙沙龙'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.lock_fill), findsNWidgets(3));
  });

  testWidgets('Global Skin System switches to Hand-Drawn Sticker skin, persists, and renders stickers cleanly', (tester) async {
    SharedPreferences.setMockInitialValues({'tablejo_role_chosen': true});
    final state = AppState();
    await state.init();
    expect(state.skinId, AppSkinId.brightMinimal);

    await tester.pumpWidget(TablejoApp(initialState: state));
    await tester.pumpAndSettle();

    // Switch to Settings tab and tap Hand-Drawn Sticker skin card
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('手绘贴纸'), 150);
    await tester.pumpAndSettle();
    expect(find.text('界面皮肤'), findsOneWidget);
    expect(find.text('极简明朗'), findsOneWidget);
    expect(find.text('手绘贴纸'), findsOneWidget);

    await tester.tap(find.text('手绘贴纸'));
    await tester.pumpAndSettle();
    expect(state.skinId, AppSkinId.handDrawnSticker);

    // Switch back to Home tab and verify sticker UI renders cleanly
    await tester.tap(find.text('逛厨房'));
    await tester.pumpAndSettle();
    expect(find.text('今天想吃点什么'), findsOneWidget);

    // Also test dark mode with sticker skin
    await state.setThemeMode(ThemeMode.dark);
    await tester.pumpAndSettle();
    expect(state.themeMode, ThemeMode.dark);

    // Verify persistence on fresh AppState init
    final restored = AppState();
    await restored.init();
    expect(restored.skinId, AppSkinId.handDrawnSticker);
  });

  testWidgets('v1 App Store defaults hide AI menu and Plus paywall while keeping 3 free themes', (tester) async {
    expect(AppConfig.enableAiMenu, false);
    expect(AppConfig.enablePlusSubscription, false);
    expect(AppConfig.productionApiBaseUrl, 'https://tablejo.com');

    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();

    // Default ThemePlusScreen hides Plus upsell & restore button
    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const ThemePlusScreen(initialKitchenId: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('小馆菜单主题'), findsOneWidget);
    expect(find.text('复古小馆'), findsWidgets);
    expect(find.text('恢复购买'), findsNothing);
    expect(find.text('Tablejo Plus 权益说明'), findsNothing);
    expect(find.text('治愈手帐风'), findsNothing);

    // Default KitchenFormScreen shows only 3 free themes without Plus lock icon
    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const KitchenFormScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final more = find.text('更多设置 · 营业、风格与库存');
    expect(find.byType(TextField), findsOneWidget);
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('橄榄花园'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('小馆风格氛围（3 套主题）'), findsOneWidget);
    expect(find.text('预览主题'), findsOneWidget);
    expect(find.byIcon(CupertinoIcons.lock_fill), findsNothing);
  });
}
