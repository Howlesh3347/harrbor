import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/bootstrap.dart';
import 'package:harrbor_app/main.dart';
import 'package:harrbor_core/harrbor_core.dart';

void main() {
  testWidgets('Hub renders all modules on desktop and disabling Files preserves fallback', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final runtime = bootstrapHarrbor(deviceKind: DeviceKind.desktop);
    addTearDown(runtime.dispose);

    await tester.pumpWidget(HarrborApp(runtime: runtime));
    await tester.pumpAndSettle();

    expect(find.text('Harrbor'), findsOneWidget);
    expect(find.text('System'), findsWidgets);
    expect(find.text('Files'), findsWidgets);
    expect(find.text('Photos'), findsOneWidget);
    expect(find.text('Foto Scale'), findsOneWidget);
    expect(find.text('Portfolio'), findsOneWidget);

    // Open Settings > App & Module Manager and disable Files.
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('App & Module Manager'), findsOneWidget);
    expect(find.text('System file handler'), findsOneWidget);

    final filesSwitch = find.byKey(const ValueKey('toggle_mod_files'));
    await tester.ensureVisible(filesSwitch);
    await tester.tap(filesSwitch);
    await tester.pumpAndSettle();

    // Return to Hub: Files is removed while System and core shell stay healthy.
    await tester.tap(find.text('Hub'));
    await tester.pumpAndSettle();
    expect(find.text('Files'), findsNothing);
    expect(find.text('System'), findsWidgets);
    expect(find.text('4 active modules'), findsOneWidget);
  });

  testWidgets('Mobile viewport renders bottom navigation with no overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final runtime = bootstrapHarrbor(deviceKind: DeviceKind.android);
    addTearDown(runtime.dispose);

    await tester.pumpWidget(HarrborApp(runtime: runtime));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Harrbor'), findsOneWidget);
    expect(find.text('Personal workspace · Android profile'), findsOneWidget);

    // Open Settings on narrow screen to ensure no overflow.
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('App & Module Manager'), findsOneWidget);
  });
}
