// Golden screenshots of every main screen at phone, tablet and desktop sizes.
//
// A layout overflow fails these tests outright; a shifted or resized control
// fails the image comparison. Regenerate intentionally with a commit message
// containing [update-goldens] (see AGENTS.md).

import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/auth/sign_in_screen.dart';
import 'package:harrbor_app/features/hub/hub_screen.dart';
import 'package:harrbor_app/features/share/share_app.dart';
import 'package:harrbor_app/main.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:harrbor_design/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mod_files/mod_files.dart';

import 'support/fake_server_apps.dart';
import 'support/fake_share_inbox.dart';
import 'support/fake_web_page.dart';

Future<HarrborRuntime> _openHub(
  WidgetTester tester,
  HarrborGoldenSize size, {
  HarrborConnectionController? connection,
}) async {
  tester.view.physicalSize = size.size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final runtime = bootstrapHarrbor(
    deviceKind: size == HarrborGoldenSize.desktop
        ? DeviceKind.desktop
        : DeviceKind.android,
    // Sample files so the screenshots show a populated list.
    offlineFiles: const SampleDriveRepository(),
    connection: connection,
  );
  addTearDown(runtime.dispose);

  await tester.pumpWidget(HarrborApp(
    runtime: runtime,
    showBootOverlay: false,
    webPages: FakeWebPage.new,
  ));
  await tester.pumpAndSettle();
  return runtime;
}

Future<void> _openFromDial(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

Future<void> _openSettingsPage(WidgetTester tester, String page) async {
  await _openFromDial(tester, 'half_dial__settings');
  final row = find.byKey(ValueKey('open_$page'));
  for (var i = 0; i < 20 && row.evaluate().isEmpty; i++) {
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -250));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(row);
  await tester.pumpAndSettle();
  await tester.tap(row);
  await tester.pumpAndSettle();
}

Future<void> _expectGolden(String screen, HarrborGoldenSize size) {
  return expectLater(
    find.byType(MaterialApp).first,
    matchesGoldenFile('goldens/${screen}_${size.name}.png'),
  );
}

void main() {
  setUpAll(() async {
    await loadHarrborTestFonts();
    // Fixed evening time so the greeting never changes the screenshots.
    HubScreen.clock = () => DateTime(2026, 12, 21, 19);
  });

  for (final size in HarrborGoldenSize.all) {
    group(size.name, () {
      testWidgets('home', (tester) async {
        await _openHub(tester, size);
        await _expectGolden('home', size);
      });

      testWidgets('dial', (tester) async {
        await _openHub(tester, size);
        await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
        await tester.pumpAndSettle();
        await _expectGolden('dial', size);
      });

      testWidgets('an app on the ring chosen for it', (tester) async {
        final runtime = await _openHub(tester, size);
        runtime.settings.setShared<String>(HarrborSettingKeys.hubItemRings, '{"mod_photos":3}');
        await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
        await tester.pumpAndSettle();
        await tester.longPress(find.byKey(const ValueKey('half_dial_mod_photos')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byKey(const ValueKey('app_ring')));
        await tester.pumpAndSettle();
        await _expectGolden('dial_ring', size);
      });

      testWidgets('settings', (tester) async {
        await _openHub(tester, size);
        await _openFromDial(tester, 'half_dial__settings');
        await _expectGolden('settings', size);
      });

      for (final page in ['wallpaper', 'themes', 'updates', 'advanced']) {
        testWidgets('settings $page', (tester) async {
          await _openHub(tester, size);
          await _openSettingsPage(tester, page);
          await _expectGolden('settings_$page', size);
        });
      }

      testWidgets('settings apps, with the shared sign-in', (tester) async {
        final server = FakeServerApps();
        server.features = {'one': true, 'two': false, 'three': true};
        await _openHub(tester, size, connection: server.connection);
        await _openSettingsPage(tester, 'apps');
        await tester.tap(find.byKey(const ValueKey('features_notes')));
        await tester.pumpAndSettle();
        await _expectGolden('settings_apps', size);
      });

      testWidgets('app store', (tester) async {
        await _openHub(tester, size, connection: FakeServerApps().connection);
        await _openFromDial(tester, 'half_dial__store');
        await _expectGolden('store', size);
        await tester.tap(find.byKey(const ValueKey('listing_photos:shop')));
        await tester.pumpAndSettle();
        await _expectGolden('store_app', size);
      });

      testWidgets('a store app with a phone app', (tester) async {
        final server = FakeServerApps();
        server.installed.add({
          'urn': 'immich:shop',
          'name': 'Immich',
          'status': 'running',
          'url': 'https://immich.example.com',
        });
        await _openHub(tester, size, connection: server.connection);
        await _openFromDial(tester, 'half_dial__store');
        await tester.tap(find.byKey(const ValueKey('installed_immich:shop')));
        await tester.pumpAndSettle();
        await _expectGolden('store_phone_app', size);
      });

      testWidgets('a server app', (tester) async {
        final runtime =
            await _openHub(tester, size, connection: FakeServerApps().connection);
        await runtime.serverApps.refresh();
        await tester.pumpAndSettle();
        await _openFromDial(tester, 'half_dial_server:notes:shop');
        await _expectGolden('web_app', size);
      });

      testWidgets('customise', (tester) async {
        await _openHub(tester, size);
        await _openSettingsPage(tester, 'home');
        await _expectGolden('customise', size);
      });

      testWidgets('dock panel on the home screen', (tester) async {
        await _openHub(tester, size);
        await tester.longPress(find.byKey(const ValueKey('dock_dial_trigger')));
        await tester.pumpAndSettle();
        await _expectGolden('dock_panel', size);
      });

      testWidgets('menu style', (tester) async {
        final runtime = await _openHub(tester, size);
        runtime.settings.setShared<String>(HarrborSettingKeys.hubLauncherLayout, 'grid');
        await tester.pumpAndSettle();
        await _expectGolden('home_menu', size);
      });

      testWidgets('files', (tester) async {
        await _openHub(tester, size);
        await _openFromDial(tester, 'half_dial_mod_files');
        await _expectGolden('files', size);
      });

      testWidgets('system', (tester) async {
        await _openHub(tester, size);
        await _openFromDial(tester, 'half_dial_mod_system');
        await _expectGolden('system', size);
      });

      testWidgets('an app that fills the screen', (tester) async {
        final server = FakeServerApps();
        final runtime = await _openHub(tester, size, connection: server.connection);
        await runtime.serverApps.refresh();
        runtime.settings.setDeviceOverride(
          HarrborSettingKeys.appsFull,
          runtime.defaultDeviceKind,
          true,
        );
        await tester.pumpAndSettle();
        await _openFromDial(tester, 'half_dial_server:notes:shop');
        await _expectGolden('app_full', size);
        await tester.tap(find.byKey(const ValueKey('edge_tab')));
        await tester.pumpAndSettle();
        await _expectGolden('app_full_panel', size);
      });

      testWidgets('share from another app', (tester) async {
        tester.view.physicalSize = size.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final runtime = bootstrapHarrbor(deviceKind: DeviceKind.android);
        addTearDown(runtime.dispose);
        // White stands for the browser behind it.
        await tester.pumpWidget(ColoredBox(
          color: const Color(0xFFFFFFFF),
          child: ShareApp(
            runtime: runtime,
            inbox: FakeShareInbox([sharedFile('IMG_2041.jpg'), sharedFile('IMG_2042.jpg')]),
            client: FakeServerApps().connection.client,
          ),
        ));
        await tester.pumpAndSettle();
        await _expectGolden('share', size);
      });

      testWidgets('sign in', (tester) async {
        tester.view.physicalSize = size.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final runtime = bootstrapHarrbor(deviceKind: DeviceKind.desktop);
        addTearDown(runtime.dispose);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: HarrborTheme.dark(),
            home: Scaffold(
              body: SignInScreen(
                runtime: runtime,
                brandMarkId: 'umbrella',
                wallpaperId: 'midnight_anchor',
                onSignedIn: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _expectGolden('sign_in', size);
      });

      testWidgets('sign in with a recovery code', (tester) async {
        tester.view.physicalSize = size.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        final runtime = bootstrapHarrbor(deviceKind: DeviceKind.desktop);
        addTearDown(runtime.dispose);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: HarrborTheme.dark(),
            home: Scaffold(
              body: SignInScreen(
                runtime: runtime,
                brandMarkId: 'umbrella',
                wallpaperId: 'midnight_anchor',
                initialForceTwoFactor: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _expectGolden('sign_in_code', size);
        await tester.tap(find.byKey(const ValueKey('signin_use_recovery')));
        await tester.pumpAndSettle();
        await _expectGolden('sign_in_recovery', size);
      });
    });
  }
}
