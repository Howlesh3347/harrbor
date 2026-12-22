// Golden screenshots of every main screen at phone, tablet and desktop sizes.
//
// A layout overflow fails these tests outright; a shifted or resized control
// fails the image comparison. Regenerate intentionally with a commit message
// containing [update-goldens] (see AGENTS.md).

import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/features/auth/sign_in_screen.dart';
import 'package:harrbor_app/features/hub/hub_screen.dart';
import 'package:harrbor_app/main.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:harrbor_design/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mod_files/mod_files.dart';

Future<HarrborRuntime> _openHub(
  WidgetTester tester,
  HarrborGoldenSize size,
) async {
  tester.view.physicalSize = size.size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  final runtime = bootstrapHarrbor(
    deviceKind: size == HarrborGoldenSize.desktop
        ? DeviceKind.desktop
        : DeviceKind.android,
    // Sample files so the screenshots show a populated list.
    offlineFiles: const SampleDriveRepository(),
  );
  addTearDown(runtime.dispose);

  await tester.pumpWidget(HarrborApp(runtime: runtime, showBootOverlay: false));
  await tester.pumpAndSettle();
  return runtime;
}

Future<void> _openFromDial(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(const ValueKey('dock_dial_trigger')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

/// Scrolls the innermost list until a lazily built row exists, then into view.
Future<void> _revealLazy(WidgetTester tester, Finder target) async {
  for (var i = 0; i < 30 && target.evaluate().isEmpty; i++) {
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -300));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(target);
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

      testWidgets('settings', (tester) async {
        await _openHub(tester, size);
        await _openFromDial(tester, 'half_dial__settings');
        await _expectGolden('settings', size);
      });

      testWidgets('settings system tab', (tester) async {
        await _openHub(tester, size);
        await _openFromDial(tester, 'half_dial__settings');
        // On phones the tab sits past the right edge of the tab bar.
        await tester.ensureVisible(find.text('System').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('System').first);
        await tester.pumpAndSettle();
        await _expectGolden('settings_system', size);
      });

      testWidgets('customise', (tester) async {
        await _openHub(tester, size);
        await _openFromDial(tester, 'half_dial__settings');
        await tester.tap(find.text('Look').first);
        await tester.pumpAndSettle();
        final open = find.byKey(const ValueKey('open_customise_canvas'));
        await _revealLazy(tester, open);
        await tester.tap(open);
        await tester.pumpAndSettle();
        await _expectGolden('customise', size);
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

      testWidgets('portfolio', (tester) async {
        await _openHub(tester, size);
        await _openFromDial(tester, 'half_dial_mod_portfolio');
        await _expectGolden('portfolio', size);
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
                onContinueOffline: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await _expectGolden('sign_in', size);
      });
    });
  }
}
