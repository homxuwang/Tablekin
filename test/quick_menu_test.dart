import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tablekin/screens/quick_menu_screen.dart';
import 'package:tablekin/screens/guest_preview_screen.dart';
import 'package:tablekin/state/app_state.dart';

void main() {
  test('Paste removes duplicate, blank and previously saved names', () {
    expect(
      newDishNames([' Soup ', 'SOUP', 'rice', '  ', '烧卖', '烧卖'], ['Rice']),
      ['Soup', '烧卖'],
    );
  });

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
