import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mod_fotosuper/mod_fotosuper.dart';

void main() {
  testWidgets(
      'FotoSuperModule queues jobs, starts worker on desktop, and clears completed',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const module = FotoSuperModule();
    final host = ModuleHost(
      deviceKind: DeviceKind.desktop,
      settings: SettingsStore(),
      storage: const SystemFallbackStorageProvider(),
      openModule: (_) {},
    );

    expect(module.supportedDevices,
        containsAll([DeviceKind.desktop, DeviceKind.android]));

    await tester.pumpWidget(
      MaterialApp(
        theme: HarrborTheme.dark(),
        home: Scaffold(body: Builder(builder: (c) => module.buildHome(c, host))),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('harbor_dusk.png'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('enqueue_foto_job')));
    await tester.pumpAndSettle();
    expect(find.text('Start worker (2 pending)'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('start_worker_button')));
    await tester.pumpAndSettle();
    expect(find.text('Processing'), findsWidgets);

    await tester.tap(find.text('Clear completed'));
    await tester.pumpAndSettle();
    expect(find.text('studio_desk.png'), findsNothing);
  });

  testWidgets('FotoSuperModule shows desktop execution notice on Android',
      (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const module = FotoSuperModule();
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
    expect(
      find.text('Queue synced · executes on Desktop Harrbor'),
      findsOneWidget,
    );
  });
}
