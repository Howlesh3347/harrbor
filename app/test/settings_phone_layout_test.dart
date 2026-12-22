import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/hub/hub_screen.dart';
import 'package:harrbor_app/main.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('greeting follows the time of day', () {
    expect(HubScreen.greetingPrefix(DateTime(2026, 1, 1, 9)), 'Good morning,');
    expect(HubScreen.greetingPrefix(DateTime(2026, 1, 1, 13)), 'Good afternoon,');
    expect(HubScreen.greetingPrefix(DateTime(2026, 1, 1, 20)), 'Good evening,');
  });

  testWidgets('phone Settings: search is on screen first and results are not buried',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    HubScreen.clock = () => DateTime(2026, 12, 22, 9);
    addTearDown(() => HubScreen.clock = DateTime.now);
    final runtime = bootstrapHarrbor(deviceKind: DeviceKind.android);
    addTearDown(runtime.dispose);
    await tester.pumpWidget(HarrborApp(runtime: runtime, showBootOverlay: false));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('half_dial__settings')));
    await tester.pumpAndSettle();

    // The preview card uses the same greeting as the home screen.
    expect(find.text('Good evening, Howlesh.'), findsNothing);
    expect(find.text('Good morning, Howlesh.'), findsOneWidget);

    final search = find.descendant(
      of: find.byKey(const ValueKey('settings_tab_bar')),
      matching: find.byType(TextField),
    );
    expect(tester.getRect(search).bottom, lessThan(300));

    await tester.enterText(search, 'backups');
    await tester.pumpAndSettle();
    expect(find.text('Backups'), findsWidgets);
    expect(tester.getRect(find.text('Backups').first).bottom, lessThan(500));
    // Typing must not rebuild the field and drop the keyboard.
    expect(tester.widget<TextField>(search).focusNode!.hasFocus, isTrue);
  });
}
