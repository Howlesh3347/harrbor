import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/settings/pages/apps_page.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_server_apps.dart';

void main() {
  late FakeServerApps server;

  Future<void> open(WidgetTester tester, {Size size = const Size(1000, 1600)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final runtime = bootstrapHarrbor(deviceKind: DeviceKind.desktop, connection: server.connection);
    addTearDown(runtime.dispose);
    await tester.pumpWidget(MaterialApp(
      theme: HarrborTheme.dark(HarrborThemeTokens.darkDefaults),
      builder: (_, child) => HarrborToastScope(
        controller: runtime.notifications,
        child: HarrborToastHost(controller: runtime.notifications, child: child!),
      ),
      home: Scaffold(body: AppsPage(runtime: runtime, onLaunchApp: (_) {})),
    ));
    await tester.pumpAndSettle();
  }

  setUp(() => server = FakeServerApps()..features = {'grid_zoom': true, 'compare': true});

  final compare = find.byKey(const ValueKey('feature_immich_compare'));

  testWidgets('every feature is listed with a switch, below one line for the app', (tester) async {
    await open(tester);
    expect(find.text('2 of 2 on'), findsOneWidget);
    expect(compare, findsNothing);
    await tester.tap(find.byKey(const ValueKey('features_immich')));
    await tester.pumpAndSettle();
    await tester.tap(compare);
    await tester.pumpAndSettle();
    expect(server.calls.last, 'PUT app-features/immich/compare');
    expect(server.lastBody, {'on': false});
    expect(tester.widget<Switch>(compare).value, isFalse);
    expect(find.text('1 of 2 on'), findsOneWidget);
  });

  testWidgets('a switch goes back when the app does not answer', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('features_immich')));
    await tester.pumpAndSettle();
    server.features = null;
    await tester.tap(compare);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(compare).value, isTrue);
    expect(find.text('Not changed'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets('a server without them shows nothing', (tester) async {
    server.features = null;
    await open(tester);
    expect(find.text('Added by Harrbor'), findsNothing);
  });

  testWidgets('fits a phone', (tester) async {
    server.features = {'grid_zoom': true};
    await open(tester, size: const Size(360, 1800));
    await tester.tap(find.byKey(const ValueKey('features_immich')));
    await tester.pumpAndSettle();
    expect(find.byType(Switch), findsWidgets);
  });
}
