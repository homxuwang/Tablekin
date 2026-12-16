import 'package:tablejo/screens/meal_events_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tablejo/main.dart';
import 'package:tablejo/screens/auth_screen.dart';
import 'package:tablejo/screens/kitchen_form_screen.dart';
import 'package:tablejo/screens/quick_menu_screen.dart';
import 'package:tablejo/screens/members_screen.dart';
import 'package:tablejo/state/app_state.dart';
import 'package:tablejo/theme/app_theme.dart';

void main() {
  testWidgets(
    'English navigation, login, kitchen starter and invites on a small phone',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final state = AppState();
      await state.init();
      addTearDown(state.dispose);
      Future<void> show(Widget screen) async {
        await tester.pumpWidget(
          AppStateScope(
            state: state,
            child: MaterialApp(theme: AppTheme.light, home: screen),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await tester.pumpWidget(TablejoApp(initialState: state));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(find.text('Orders'), findsWidgets);
      expect(find.byKey(const ValueKey('home.search')).hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await show(const AuthScreen());
      expect(find.text('Sign in'), findsWidgets);
      expect(find.text('Sign in with Google'), findsOneWidget);
      await show(const KitchenFormScreen());
      expect(find.text('New kitchen'), findsOneWidget);
      await show(const QuickMenuScreen(kitchenId: 1));
      await tester.tap(find.text('Pancakes'));
      await tester.enterText(find.byType(TextField), 'pancakes\nApple pie');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Add to menu · 2'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Add to menu · 2').hitTestable(), findsOneWidget);
      await show(const MembersScreen(kitchenId: 1));
      expect(find.text('People & invites'), findsOneWidget);
      await show(const MealEventDetailScreen(eventId: 951));
      expect(find.text('RSVP & dietary notes'), findsOneWidget);
      expect(find.byTooltip('Share invite'), findsOneWidget);
    },
  );
}
