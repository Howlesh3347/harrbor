import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/hub/hub_screen.dart';
import 'package:harrbor_app/features/settings/pages/server_apps_page.dart';
import 'package:harrbor_app/services/app_launcher.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_server_apps.dart';

void main() {
  late FakeServerApps server;
  late HarrborRuntime runtime;
  final opened = <String>[];

  Future<void> open(WidgetTester tester, {bool connected = true, Size size = const Size(900, 1000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    opened.clear();
    server = FakeServerApps(connected: connected);
    runtime = bootstrapHarrbor(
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
      home: Scaffold(
        body: ServerAppsPage(
          runtime: runtime,
          openAddress: (a) async {
            opened.add(a);
            return true;
          },
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  /// Lets a task on the server finish, and its message go away.
  Future<void> finish(WidgetTester tester, [int seconds = 3]) async {
    for (var i = 0; i < seconds; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump(const Duration(milliseconds: 500));
  }

  testWidgets('connects with a key, and says why when it is refused', (tester) async {
    await open(tester, connected: false);
    await tester.enterText(find.byKey(const ValueKey('runtipi_key')), 'bad');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.text('That is not a Runtipi access key.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('runtipi_key')), ' good ');
    await tester.tap(find.text('Connect'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('installed_notes:shop')), findsOneWidget);
    expect('${runtime.settings.exportSnapshot()}', isNot(contains('good')),
        reason: 'the key stays on the server');
  });

  testWidgets('opens a running app and starts a stopped one', (tester) async {
    await open(tester);
    await tester.tap(find.text('Open').first);
    expect(opened, ['https://notes.example.com']);
    await tester.tap(find.text('Start'));
    await tester.pump();
    expect(find.text('Starting'), findsOneWidget);
    await finish(tester);
    expect(server.calls, contains('POST /music:shop/start'));
    expect(find.text('Starting'), findsNothing);
  });

  for (final size in const [Size(900, 1000), Size(360, 740)]) {
    testWidgets('installs an app with its answers at ${size.width}', (tester) async {
      await open(tester, size: size);
      final listing = find.byKey(const ValueKey('listing_photos:shop'));
      await tester.scrollUntilVisible(listing, 200, scrollable: find.byType(Scrollable).first);
      final button = find.descendant(of: listing, matching: find.text('Install'));
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('Opens at photos.example.com'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('install_address')), 'pics');
      await tester.pump();
      expect(find.text('Opens at pics.example.com'), findsOneWidget);
      final mail = find.descendant(
        of: find.byType(InstallFormView),
        matching: find.byType(TextField),
      );
      await tester.enterText(mail.at(1), 'me@example.com');
      await tester.tap(find.widgetWithText(HarrborButton, 'Install').last);
      await tester.pump(const Duration(milliseconds: 500));
      await finish(tester);
      expect(server.lastBody, {
        'address': 'pics',
        'protect': true,
        'values': {'MAIL': 'me@example.com', 'DARK': true, 'SIZE': 'm'},
      });
      expect(runtime.serverApps.byUrn('photos:shop')?.url, 'https://pics.example.com');
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });
  }

  testWidgets('an app that needs a newer Runtipi cannot be installed', (tester) async {
    await open(tester);
    final button = tester.widget<HarrborButton>(find.descendant(
      of: find.byKey(const ValueKey('listing_old:shop')),
      matching: find.byType(HarrborButton),
    ));
    expect(button.onPressed, isNull);
  });

  testWidgets('removing asks first', (tester) async {
    await open(tester);
    Future<void> remove(String answer) async {
      await tester.tap(find.byTooltip('More for Notes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(HarrborButton, answer));
      await tester.pump(const Duration(milliseconds: 500));
    }

    await remove('Cancel');
    expect(server.calls, isNot(contains('POST /notes:shop/uninstall')));
    await tester.pumpAndSettle();
    await remove('Remove');
    await finish(tester);
    expect(runtime.serverApps.byUrn('notes:shop'), isNull);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });

  test('home screen shows server apps with their logos', () async {
    final server = FakeServerApps();
    final runtime = bootstrapHarrbor(
      deviceKind: DeviceKind.desktop,
      connection: server.connection,
    );
    addTearDown(runtime.dispose);
    await runtime.serverApps.refresh();
    final items = hubItems(
      modules: const [],
      apps: const [],
      serverApps: runtime.serverApps.apps,
      serverLogo: runtime.serverLogo,
      look: HomeLook.of(runtime.settings, DeviceKind.desktop),
    );
    final notes = items.firstWhere((i) => i.id == 'server:notes:shop');
    expect(notes.label, 'Notes');
    expect((notes.image! as NetworkImage).url, endsWith('/api/v1/apps/notes:shop/logo'));
  });

  test('a failed task says why; a dropped answer does not end it', () async {
    final server = FakeServerApps()..task = ['running', 'failed'];
    server.taskMessage = 'Not enough space';
    final runtime = bootstrapHarrbor(connection: server.connection);
    addTearDown(runtime.dispose);
    final store = ServerAppsStore(
      settings: runtime.settings,
      connection: server.connection,
      pollEvery: const Duration(milliseconds: 1),
    );
    addTearDown(store.dispose);
    await expectLater(
      store.act('notes:shop', 'restart'),
      throwsA(isA<ServerAppsException>()
          .having((e) => e.message, 'message', 'Not enough space')),
    );
    expect(store.busyWith('notes:shop'), isNull);
  });

  test('only secure web addresses open', () async {
    expect(await openWebAddress('http://example.com'), isFalse);
    expect(await openWebAddress('file:///etc/passwd'), isFalse);
    expect(await openWebAddress(r'C:\Windows\notepad.exe'), isFalse);
  });
}
