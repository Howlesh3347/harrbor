import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/settings/pages/apps_page.dart';
import 'package:harrbor_app/main.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_server_apps.dart';
import 'support/fake_web_page.dart';

void main() {
  late FakeServerApps server;

  Future<void> open(WidgetTester tester, {Size size = const Size(1000, 1200)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final runtime = bootstrapHarrbor(
      deviceKind: DeviceKind.desktop,
      connection: server.connection,
    );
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

  setUp(() => server = FakeServerApps());

  Finder inRow(String app, Finder what) => find.descendant(
        of: find.byKey(ValueKey('sign_in_$app')),
        matching: what,
      );

  testWidgets('an app can ask for the password only', (tester) async {
    await open(tester);
    await tester.tap(inRow('foto-scale', find.text('Password and code')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Password only').last);
    await tester.pumpAndSettle();
    expect(server.calls.last, 'PUT sign-in/apps/foto-scale');
    expect(server.lastBody, {'mode': 'password'});
    expect(inRow('foto-scale', find.text('Password only')), findsOneWidget);
    // Runtipi has nothing to choose.
    expect(inRow('runtipi', find.byType(HarrborSelect<AppSignInMode>)), findsNothing);
    expect(inRow('runtipi', find.text('Password and code')), findsOneWidget);
  });

  testWidgets('Immich is connected with a key, and says why when it is refused', (tester) async {
    await open(tester);
    for (final key in ['bad', ' good ']) {
      await tester.tap(find.text('Use Harrbor sign-in'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('immich_key')), key);
      await tester.tap(find.text('Connect'));
      await tester.pumpAndSettle();
      if (key == 'bad') {
        expect(find.text('Immich did not accept this key.'), findsOneWidget);
      }
    }
    expect(inRow('immich', find.text('Password and code')), findsOneWidget);
    // Its own password stays until the shared one worked.
    final own = find.byKey(const ValueKey('own_password_immich'));
    expect(tester.widget<Switch>(own).onChanged, isNull);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
  });

  testWidgets("Immich's own password can go once the shared one worked", (tester) async {
    server.signIns['immich']!.addAll({'connected': true, 'mode': 'both', 'worked': true});
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('own_password_immich')));
    await tester.pumpAndSettle();
    expect(server.lastBody, {'mode': 'both', 'own_password': false});
    expect(tester.widget<Switch>(find.byKey(const ValueKey('own_password_immich'))).value, isFalse);
  });

  testWidgets('says that codes are off, and fits a phone', (tester) async {
    server.codes = false;
    await open(tester, size: const Size(360, 1400));
    expect(find.textContaining('Codes are off in Account'), findsOneWidget);
  });

  testWidgets('an app opened in Harrbor goes in by a signed-in link', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    FakeWebPage.made.clear();
    final runtime = bootstrapHarrbor(
      deviceKind: DeviceKind.desktop,
      connection: server.connection,
    );
    addTearDown(runtime.dispose);
    await runtime.serverApps.refresh();
    await tester.pumpWidget(HarrborApp(
      runtime: runtime,
      showBootOverlay: false,
      webPages: FakeWebPage.new,
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('half_dial_server:notes:shop')));
    await tester.pumpAndSettle();
    final page = FakeWebPage.made.single;
    expect(page.home.host, 'notes.example.com', reason: 'reload and outside use the app itself');
    expect(page.startedAt, Uri.parse('https://api.example.com/sign-in/enter?ticket=1'));
    expect(server.lastBody, {'to': 'https://notes.example.com'});
  });
}
