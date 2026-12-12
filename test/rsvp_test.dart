import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:tablekin/widgets/rsvp_dialog.dart';

void main() {
  testWidgets('Respond, trim notes and clear them on decline', (tester) async {
    (String, String)? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showDialog<(String, String)>(
                  context: context,
                  builder: (_) => const RsvpDialog(),
                );
              },
              child: const Text('RSVP'),
            ),
          ),
        ),
      ),
    );
    for (final decline in [false, true]) {
      await tester.tap(find.text('RSVP'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '  No peanuts  ');
      await tester.tap(find.text(decline ? 'Can’t go' : 'Maybe'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(result, decline ? ('declined', '') : ('maybe', 'No peanuts'));
    }
  });
}
