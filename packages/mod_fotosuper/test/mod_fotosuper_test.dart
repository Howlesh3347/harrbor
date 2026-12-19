import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:mod_fotosuper/mod_fotosuper.dart';

void main() {
  testWidgets('FotoSuperModule supports desktop and android', (tester) async {
    const module = FotoSuperModule();
    final host = ModuleHost(
      deviceKind: DeviceKind.android,
      settings: SettingsStore(),
      storage: const SystemFallbackStorageProvider(),
      openModule: (_) {},
    );

    expect(module.supportedDevices, containsAll([DeviceKind.desktop, DeviceKind.android]));
    expect(module.isCoreProtected, isFalse);

    await tester.pumpWidget(
      MaterialApp(
        theme: HarrborTheme.dark(),
        home: Scaffold(body: Builder(builder: (c) => module.buildHome(c, host))),
      ),
    );
    expect(find.text('Foto Scale queue'), findsOneWidget);
    expect(find.text('Queue client'), findsOneWidget);
  });
}
