import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:mod_system/mod_system.dart';

void main() {
  testWidgets('SystemModule renders and is core-protected', (tester) async {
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
    expect(find.text('System overview'), findsOneWidget);
  });
}
