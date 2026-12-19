import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_core/harrbor_core.dart';

class _TestModule extends HarrborModule {
  const _TestModule({
    required this.id,
    required this.displayName,
    this.isCoreProtected = false,
  });

  @override
  final String id;

  @override
  final String displayName;

  @override
  String get description => 'Test module';

  @override
  ModuleCategory get category => ModuleCategory.utility;

  @override
  IconData get icon => Icons.extension;

  @override
  Set<DeviceKind> get supportedDevices =>
      const {DeviceKind.desktop, DeviceKind.android};

  @override
  final bool isCoreProtected;

  @override
  Widget buildHome(BuildContext context, ModuleHost host) => const SizedBox();
}

void main() {
  group('SettingsStore', () {
    test('resolves fallback, shared, and device-specific overrides', () {
      final store = SettingsStore();

      expect(
        store.resolve<String>('theme.mode', device: DeviceKind.desktop, fallback: 'dark'),
        'dark',
      );

      store.setShared<String>('theme.mode', 'obsidian');
      expect(
        store.resolve<String>('theme.mode', device: DeviceKind.desktop, fallback: 'dark'),
        'obsidian',
      );
      expect(
        store.resolve<String>('theme.mode', device: DeviceKind.android, fallback: 'dark'),
        'obsidian',
      );

      store.setDeviceOverride<String>('theme.mode', DeviceKind.android, 'oled');
      expect(store.hasDeviceOverride('theme.mode', DeviceKind.android), isTrue);
      expect(store.hasDeviceOverride('theme.mode', DeviceKind.desktop), isFalse);
      expect(
        store.resolve<String>('theme.mode', device: DeviceKind.desktop, fallback: 'dark'),
        'obsidian',
      );
      expect(
        store.resolve<String>('theme.mode', device: DeviceKind.android, fallback: 'dark'),
        'oled',
      );

      store.clearDeviceOverride('theme.mode', DeviceKind.android);
      expect(
        store.resolve<String>('theme.mode', device: DeviceKind.android, fallback: 'dark'),
        'obsidian',
      );
    });
  });

  group('ModuleRegistry', () {
    test('protects core modules and safely disables or uninstalls optional modules', () async {
      final settings = SettingsStore();
      final registry = ModuleRegistry(settings: settings);
      const storage = SystemFallbackStorageProvider();

      registry.register(const _TestModule(
        id: 'mod_system',
        displayName: 'System',
        isCoreProtected: true,
      ));
      registry.register(const _TestModule(
        id: 'mod_files',
        displayName: 'Files',
      ));
      registry.register(const _TestModule(
        id: 'mod_photos',
        displayName: 'Photos',
      ));

      // Protected module cannot be disabled or uninstalled.
      registry.setEnabled('mod_system', false);
      expect(registry.isEnabled('mod_system', DeviceKind.desktop), isTrue);
      expect(registry.uninstall('mod_system'), isFalse);

      // Device-specific disable leaves the other device enabled.
      registry.setEnabled('mod_photos', false, device: DeviceKind.android);
      expect(registry.isEnabled('mod_photos', DeviceKind.desktop), isTrue);
      expect(registry.isEnabled('mod_photos', DeviceKind.android), isFalse);

      // Uninstalling mod_files succeeds and fallback storage remains healthy.
      expect(registry.uninstall('mod_files'), isTrue);
      expect(registry.byId('mod_files'), isNull);
      final res = await storage.openLocation('/Personal-Harrbor');
      expect(res.ok, isTrue);
      expect(storage.isFallback, isTrue);

      final reports = await registry.runAllHealthChecks();
      expect(reports.length, 2);
      expect(reports.every((r) => r.status == ModuleHealthStatus.healthy), isTrue);
    });
  });
}
