import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mod_files/mod_files.dart';

void main() {
  testWidgets(
      'FilesModule navigates folders, toggles grid/list, and isolates Work root',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const module = FilesModule(repository: SampleDriveRepository());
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

    expect(find.text('Documents'), findsOneWidget);

    await tester.tap(find.text('Documents'));
    await tester.pumpAndSettle();
    expect(find.text('Architecture-Notes.md'), findsOneWidget);

    await tester.tap(find.text('Grid'));
    await tester.pumpAndSettle();
    expect(find.text('Architecture-Notes.md'), findsOneWidget);

    await tester.tap(find.text('Work (read-only)').first);
    await tester.pumpAndSettle();
    expect(find.text('Read-only'), findsWidgets);
    expect(find.text('Projects'), findsOneWidget);
  });

  testWidgets('FilesModule renders cleanly on narrow mobile screen',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const module = FilesModule(repository: SampleDriveRepository());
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
    expect(find.text('My files'), findsWidgets);
  });

  testWidgets('signed out, Files never shows made-up files', (tester) async {
    const module = FilesModule();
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
    expect(find.text('Sign in to see your files'), findsOneWidget);
    expect(find.text('Documents'), findsNothing);
  });
}
