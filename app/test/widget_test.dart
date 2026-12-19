import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/main.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
      'Desktop Hub runs boot overlay, radial dial, module open, and Files fallback',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final runtime = bootstrapHarrbor(deviceKind: DeviceKind.desktop);
    addTearDown(runtime.dispose);

    await tester.pumpWidget(HarrborApp(runtime: runtime));
    expect(find.byType(HarrborBootOverlay), findsOneWidget);
    await tester.pumpAndSettle();

    expect(find.byType(HarrborBootOverlay), findsNothing);
    expect(find.byType(HarrborRadialDial), findsOneWidget);
    expect(find.byType(HarrborFloatingDock), findsOneWidget);
    expect(find.text('Howlesh'), findsOneWidget);
    expect(find.text('5 modules'), findsOneWidget);

    // Open Files module via dial and return to Hub.
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(find.text('/Personal-Harrbor'), findsOneWidget);

    await tester.tap(find.byTooltip('Back to Hub'));
    await tester.pumpAndSettle();
    expect(find.byType(HarrborRadialDial), findsOneWidget);

    // Switch Hub to Grid mode via floating dock trigger.
    await tester.tap(find.byKey(const ValueKey('dock_dial_toggle')));
    await tester.pumpAndSettle();
    expect(find.byType(HarrborRadialDial), findsNothing);
    expect(find.text('Portfolio'), findsOneWidget);

    // Open Settings via floating dock, disable Files, verify fallback survives.
    await tester.tap(find.byKey(const ValueKey('dock_settings')));
    await tester.pumpAndSettle();
    expect(find.text('App & Module Manager'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('System file handler'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('System file handler'), findsOneWidget);

    final filesSwitch = find.byKey(const ValueKey('toggle_mod_files'));
    await tester.ensureVisible(filesSwitch);
    await tester.tap(filesSwitch);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Hub'));
    await tester.pumpAndSettle();
    expect(find.text('Files'), findsNothing);
    expect(find.text('System'), findsWidgets);
  });

  testWidgets('Mobile viewport renders Dial and Grid with zero overflow',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final runtime = bootstrapHarrbor(deviceKind: DeviceKind.android);
    addTearDown(runtime.dispose);

    await tester.pumpWidget(
      HarrborApp(runtime: runtime, showBootOverlay: false),
    );
    await tester.pumpAndSettle();

    expect(find.byType(HarrborRadialDial), findsOneWidget);
    expect(find.byType(HarrborFloatingDock), findsOneWidget);
    expect(find.text('Android'), findsOneWidget);

    // Toggle to Grid mode on narrow mobile viewport.
    await tester.tap(find.byKey(const ValueKey('dock_dial_toggle')));
    await tester.pumpAndSettle();
    expect(find.byType(HarrborRadialDial), findsNothing);
    expect(find.text('Foto Scale'), findsOneWidget);

    // Open Settings via dock, update display name, confirm morph renders cleanly.
    await tester.tap(find.byKey(const ValueKey('dock_settings')));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);

    final nameField = find.byKey(const ValueKey('display_name_field'));
    await tester.ensureVisible(nameField);
    await tester.enterText(nameField, 'Talha');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Hub'));
    await tester.pumpAndSettle();
    expect(find.text('Talha'), findsOneWidget);
  });

  testWidgets('Device-specific Hub layout overrides stay independent',
      (tester) async {
    final runtime = bootstrapHarrbor(deviceKind: DeviceKind.desktop);
    addTearDown(runtime.dispose);

    runtime.settings.setShared<String>(
      HarrborSettingKeys.hubLauncherLayout,
      HubLauncherLayout.dial.name,
    );
    runtime.settings.setDeviceOverride<String>(
      HarrborSettingKeys.hubLauncherLayout,
      DeviceKind.desktop,
      HubLauncherLayout.grid.name,
    );

    expect(
      runtime.settings.resolve<String>(
        HarrborSettingKeys.hubLauncherLayout,
        device: DeviceKind.desktop,
        fallback: 'dial',
      ),
      'grid',
    );
    expect(
      runtime.settings.resolve<String>(
        HarrborSettingKeys.hubLauncherLayout,
        device: DeviceKind.android,
        fallback: 'dial',
      ),
      'dial',
    );
  });
}
