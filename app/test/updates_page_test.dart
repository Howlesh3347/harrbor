import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/settings/pages/updates_page.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a failed update says so in one line and keeps details in a log window',
      (tester) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final runtime = bootstrapHarrbor(deviceKind: DeviceKind.desktop);
    addTearDown(runtime.dispose);
    final huge = List.generate(500, (i) => '<- Instance of Thing $i').join('\n');
    await tester.pumpWidget(MaterialApp(
      theme: HarrborTheme.dark(),
      home: Scaffold(
        body: HarrborToastScope(
          controller: runtime.notifications,
          child: UpdatesPage(runtime: runtime),
        ),
      ),
    ));
    runtime.updater.offerForTest(
      const HarrborAppRelease(
        tagName: 'v9.9.9',
        version: '9.9.9',
        releaseNotes: 'One\nTwo',
        htmlUrl: '',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Update to v9.9.9'), findsOneWidget);

    await runtime.updater.installAvailableUpdate(
      using: (_, onProgress) async {
        for (var i = 0; i <= 100; i++) {
          onProgress(i / 100, 'Downloading v9.9.9 $i%');
        }
        throw StateError(huge);
      },
    );
    await tester.pumpAndSettle();
    expect(find.text('Try again'), findsOneWidget);
    expect(runtime.updater.errorMessage, isNot(contains('Instance of')));
    expect(
      runtime.updater.log.where((l) => l.contains('Downloading')).length,
      1,
      reason: 'one line per stage, not per percent',
    );
    final log = find.descendant(
      of: find.byKey(const ValueKey('update_log')),
      matching: find.byType(HarrborLogPanel),
    );
    expect(tester.getSize(log).height, lessThanOrEqualTo(180));
    expect(tester.takeException(), isNull);
  });
}
