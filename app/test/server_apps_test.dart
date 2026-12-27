import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/hub/hub_screen.dart';
import 'package:harrbor_app/features/store/app_store.dart';
import 'package:harrbor_app/services/app_launcher.dart';
import 'package:harrbor_app/services/server_logo.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_server_apps.dart';

void main() {
  late FakeServerApps server;
  late HarrborRuntime runtime;
  final opened = <String>[];
  final webVersions = <String>[];
  var phoneApps = <String>{};

  Future<void> open(WidgetTester tester, {bool connected = true, bool immich = false, Size size = const Size(900, 1000)}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    opened.clear();
    webVersions.clear();
    server = FakeServerApps(connected: connected);
    if (immich) {
      server.installed.add({
        'urn': 'immich:shop',
        'name': 'Immich',
        'status': 'running',
        'url': 'https://immich.example.com',
      });
    }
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
        body: AppStoreView(
          runtime: runtime,
          openAddress: (a) async {
            opened.add(a);
            return true;
          },
          openWebVersion: (app) => webVersions.add(app.urn),
          phoneAppInstalled: (package) async => phoneApps.contains(package),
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
      await tester.tap(listing);
      await tester.pumpAndSettle();
      expect(find.text('By Someone, version 2.0'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('store_install')));
      await tester.pumpAndSettle();
      expect(find.text('Opens at photos.example.com'), findsOneWidget);
      expect(find.byKey(const ValueKey('install_protect')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('install_address')), 'pics');
      await tester.pump();
      expect(find.text('Opens at pics.example.com'), findsOneWidget);
      final fields = find.descendant(
        of: find.byType(InstallFormView),
        matching: find.byType(TextField),
      );
      await tester.enterText(fields.at(1), 'me@example.com');
      await tester.tap(find.widgetWithText(HarrborButton, 'Install').last);
      await tester.pump(const Duration(milliseconds: 500));
      await finish(tester);
      expect(server.lastBody, {
        'address': 'pics',
        'protect': true,
        'values': {'MAIL': 'me@example.com', 'DARK': true, 'SIZE': 'm'},
      });
      expect(runtime.serverApps.byUrn('photos:shop')?.url, 'https://pics.example.com');
      expect(find.widgetWithText(HarrborButton, 'Open'), findsOneWidget,
          reason: 'its page now opens it');
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });
  }

  testWidgets('an app with a phone app leads to Google Play, then opens on the web', (tester) async {
    phoneApps = {};
    await open(tester, immich: true);
    await tester.tap(find.byKey(const ValueKey('installed_notes:shop')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('get_phone_app')), findsNothing,
        reason: 'Notes has none');
    await tester.tap(find.byKey(const ValueKey('page_back')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('installed_immich:shop')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('get_phone_app')));
    expect(opened, ['https://play.google.com/store/apps/details?id=app.alextran.immich']);
    // Installed there, and back in Harrbor.
    phoneApps = {'app.alextran.immich'};
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('get_phone_app')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('open_web_version')));
    expect(webVersions, ['immich:shop']);
  });

  testWidgets('a search also goes to Google Play', (tester) async {
    await open(tester);
    expect(find.byKey(const ValueKey('search_play')), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('server_app_search')), 'photo & video');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    final play = find.byKey(const ValueKey('search_play'));
    await tester.scrollUntilVisible(play, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(play);
    expect(Uri.parse(opened.single).queryParameters, {'q': 'photo & video', 'c': 'apps'});
  });

  testWidgets('categories and search ask the server', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('category_finance')));
    await tester.pumpAndSettle();
    expect(server.calls.last, 'GET /search?q=&cursor=&category=finance');
    expect(find.text('ON YOUR SERVER'), findsNothing);
    await tester.enterText(find.byKey(const ValueKey('server_app_search')), 'two words');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(server.calls.last, 'GET /search?q=two+words&cursor=&category=finance');
  });

  testWidgets('an app that needs a newer Runtipi cannot be installed', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('listing_old:shop')));
    await tester.pumpAndSettle();
    expect(tester.widget<HarrborButton>(find.byKey(const ValueKey('store_install'))).onPressed, isNull);
    expect(find.text('This app needs a newer Runtipi.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('page_back')));
    await tester.pumpAndSettle();
    expect(find.text('App store'), findsOneWidget);
  });

  testWidgets('no sign-in switch for an app without a sign-in of its own', (tester) async {
    await open(tester);
    final form = InstallForm(await runtime.serverApps.details('notes:shop'));
    await tester.pumpWidget(MaterialApp(
      theme: HarrborTheme.dark(HarrborThemeTokens.darkDefaults),
      home: Scaffold(body: InstallFormView(form: form)),
    ));
    expect(find.byKey(const ValueKey('install_address')), findsOneWidget);
    expect(find.byKey(const ValueKey('install_protect')), findsNothing);
  });

  testWidgets('removing asks first', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('installed_notes:shop')));
    await tester.pumpAndSettle();
    Future<void> remove(String answer) async {
      await tester.tap(find.widgetWithText(HarrborButton, 'Remove').first);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(HarrborButton, answer).last);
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
    expect('${(notes.image! as ServerLogo).address}', endsWith('/api/v1/apps/notes:shop/logo'));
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

  testWidgets('an update is on the card itself, and gone once it is installed', (tester) async {
    await open(tester);
    expect(find.text('Update available'), findsNothing);
    server.installed.first['update'] = '2.1';
    await runtime.serverApps.refresh();
    await tester.pumpAndSettle();
    expect(find.text('Update available'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('update_notes:shop')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Version 2.1'), findsOneWidget);
    server.installed.first['update'] = '';
    await tester.tap(find.widgetWithText(HarrborButton, 'Update').last);
    await tester.pump(const Duration(milliseconds: 500));
    await finish(tester);
    expect(server.calls, contains('POST /notes:shop/update'));
    expect(find.text('Update available'), findsNothing);
    expect(find.widgetWithText(HarrborButton, 'Open'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 1));
  });
}
