import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mod_system/mod_system.dart';

void main() {
  testWidgets('SystemModule renders bento telemetry, logs, backup, and watcher',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const module = SystemModule();
    final host = ModuleHost(
      deviceKind: DeviceKind.desktop,
      settings: SettingsStore(),
      storage: const SystemFallbackStorageProvider(),
      openModule: (_) {},
    );

    expect(module.isCoreProtected, isTrue);
    final report = await module.runHealthCheck();
    expect(report.status, ModuleHealthStatus.healthy);

    await tester.pumpWidget(
      MaterialApp(
        theme: HarrborTheme.dark(),
        home: Scaffold(body: Builder(builder: (c) => module.buildHome(c, host))),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Live Usage'), findsOneWidget);
    expect(find.textContaining('System overview'), findsOneWidget);
    expect(find.text('No KVM required'), findsOneWidget);
    expect(find.text('CPU'), findsOneWidget);
    expect(find.text('Google Drive'), findsOneWidget);
    expect(find.text('System logs'), findsOneWidget);

    await tester.tap(find.text('WARN'));
    await tester.pumpAndSettle();
    expect(find.textContaining('preview snapshot'), findsOneWidget);
  });

  testWidgets('SystemModule renders cleanly on narrow mobile screen',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const module = SystemModule();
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
    expect(find.text('Live Usage'), findsOneWidget);
    expect(find.textContaining('System overview'), findsOneWidget);
  });
}
