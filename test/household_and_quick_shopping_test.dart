import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tablekin/models/models.dart';
import 'package:tablekin/screens/members_screen.dart';
import 'package:tablekin/screens/prep_shopping_screen.dart';
import 'package:tablekin/state/app_state.dart';
import 'package:tablekin/theme/app_theme.dart';
import 'package:tablekin/utils/dietary_rules.dart';

void main() {
  group('Quick shopping input parser', () {
    test('parses trailing amount and unit naturally', () {
      final a = parseQuickShoppingInput('五花肉 500g');
      expect(a.name, '五花肉');
      expect(a.amount, 500);
      expect(a.unit, 'g');

      final b = parseQuickShoppingInput('小葱 2把');
      expect(b.name, '小葱');
      expect(b.amount, 2);
      expect(b.unit, '把');

      final c = parseQuickShoppingInput('香菜');
      expect(c.name, '香菜');
      expect(c.amount, isNull);
      expect(c.unit, '');

      final d = parseQuickShoppingInput('牛奶 1.5 L');
      expect(d.name, '牛奶');
      expect(d.amount, 1.5);
      expect(d.unit, 'L');
    });
  });

  group('Household dietary rule matching', () {
    test('matches spicy, allergen, ingredient, and custom rules cleanly', () {
      const profiles = [
        KitchenHouseholdProfile(
          id: 1,
          kitchenId: 1,
          name: '奶奶',
          isNonApp: true,
          foodRules: ['不吃辣', '少盐少油'],
        ),
        KitchenHouseholdProfile(
          id: 2,
          kitchenId: 1,
          name: '小宝',
          isNonApp: true,
          foodRules: ['花生/坚果过敏', '不吃香菜'],
        ),
      ];

      const spicyDish = Dish(
        id: 10,
        kitchenId: 1,
        name: '水煮牛肉',
        description: '麻辣鲜香',
        tags: ['川菜'],
      );
      final spicyHits = matchDishDietaryConflicts(spicyDish, profiles);
      expect(spicyHits.length, 1);
      expect(spicyHits.first.personName, '奶奶');
      expect(spicyHits.first.rule, '不吃辣');

      const coldDish = Dish(
        id: 11,
        kitchenId: 1,
        name: '老醋拌菜',
        description: '清爽开胃',
      );
      final ingHits = matchDishDietaryConflicts(
        coldDish,
        profiles,
        ingredientNames: const ['花生米', '香菜'],
      );
      expect(ingHits.length, 2);
      expect(ingHits.map((h) => h.rule), containsAll(['花生/坚果过敏', '不吃香菜']));
    });
  });

  testWidgets('PrepShoppingScreen inline quick-add adds item with parsed quantity in one line', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
    await state.init();

    await tester.pumpWidget(
      AppStateScope(
        state: state,
        child: MaterialApp(
          theme: AppTheme.light,
          home: const PrepShoppingScreen(kitchenId: 1, initialSegment: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(TextField), findsOneWidget);
    await tester.enterText(find.byType(TextField), '小葱 2把');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    final list = await state.backend.fetchShoppingList(1);
    expect(list.items.any((i) => i.name == '小葱' && i.amount == 2 && i.unit == '把'), true);
  });

  testWidgets('MembersScreen renders non-app household diners and adds a new diner with food rules', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final state = AppState();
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

    // Seeded non-app diner "奶奶" is visible
    await tester.scrollUntilVisible(
      find.text('奶奶'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('奶奶'), findsOneWidget);
    expect(find.text('不吃辣'), findsOneWidget);

    // Tap add non-app diner button cleanly by icon
    final targetBtn = find.byIcon(CupertinoIcons.person_badge_plus);
    await tester.scrollUntilVisible(
      targetBtn,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(targetBtn);
    await tester.pumpAndSettle();
    await tester.tap(targetBtn);
    await tester.pumpAndSettle();

    // Enter name & select a preset rule, then save
    await tester.enterText(find.byType(TextField).first, '小宝');
    final nutRule = find.text('Peanut / nut allergy').evaluate().isNotEmpty
        ? find.text('Peanut / nut allergy')
        : find.text('花生/坚果过敏');
    await tester.tap(nutRule);
    await tester.pumpAndSettle();

    final saveBtn = find.text('Save').evaluate().isNotEmpty ? find.text('Save') : find.text('保存');
    await tester.ensureVisible(saveBtn);
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();

    final profiles = await state.backend.fetchHouseholdProfiles(1);
    expect(profiles.any((p) => p.name == '小宝' && p.isNonApp && p.foodRules.isNotEmpty), true);
  });
}
