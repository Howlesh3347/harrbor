import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mod_photos/mod_photos.dart';

void main() {
  testWidgets(
      'PhotosModule zooms density, opens swipe viewer without arrows, compares, and exits directly',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const module = PhotosModule();
    final host = ModuleHost(
      deviceKind: DeviceKind.desktop,
      settings: SettingsStore(),
      storage: const SystemFallbackStorageProvider(),
      openModule: (_) {},
    );

    expect(module.isCoreProtected, isFalse);

    await tester.pumpWidget(
      MaterialApp(
        theme: HarrborTheme.dark(),
        home: Scaffold(body: Builder(builder: (c) => module.buildHome(c, host))),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('3x'), findsOneWidget);
    await tester.tap(find.byTooltip('Zoom out'));
    await tester.pumpAndSettle();
    expect(find.text('4x'), findsOneWidget);

    await tester.tap(find.text('Harbor Dusk'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('viewer_page_view')), findsOneWidget);
    expect(find.byIcon(Icons.chevron_left), findsNothing);
    expect(find.byIcon(Icons.chevron_right), findsNothing);

    await tester.tap(find.byKey(const ValueKey('viewer_compare_button')));
    await tester.pumpAndSettle();
    expect(find.byType(HarrborCompareSlider), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('viewer_back_button')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('viewer_page_view')), findsNothing);
    expect(find.text('TODAY'), findsOneWidget);
  });

  testWidgets('PhotosModule renders cleanly on mobile viewport',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const module = PhotosModule();
    final host = ModuleHost(
      deviceKind: DeviceKind.android,
      settings: SettingsStore(),
      storage: const SystemFallbackStorageProvider(),
      openModule: (_) {},
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: HarrborTheme.dark(),
        home: Scaffold(body: Builder(builder: (c) => module.buildHome(c, host))),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Photos'), findsOneWidget);
  });
}
