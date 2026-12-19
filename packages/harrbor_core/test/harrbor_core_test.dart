import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:material_ui/material_ui.dart';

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
        store.resolve<String>(
          'theme.mode',
          device: DeviceKind.desktop,
          fallback: 'dark',
        ),
        'dark',
      );

      store.setShared<String>('theme.mode', 'obsidian');
      expect(
        store.resolve<String>(
          'theme.mode',
          device: DeviceKind.desktop,
          fallback: 'dark',
        ),
        'obsidian',
      );
      expect(
        store.resolve<String>(
          'theme.mode',
          device: DeviceKind.android,
          fallback: 'dark',
        ),
        'obsidian',
      );

      store.setDeviceOverride<String>('theme.mode', DeviceKind.android, 'oled');
      expect(store.hasDeviceOverride('theme.mode', DeviceKind.android), isTrue);
      expect(store.overrideCountFor(DeviceKind.android), 1);
      expect(store.hasDeviceOverride('theme.mode', DeviceKind.desktop), isFalse);
      expect(
        store.resolve<String>(
          'theme.mode',
          device: DeviceKind.desktop,
          fallback: 'dark',
        ),
        'obsidian',
      );
      expect(
        store.resolve<String>(
          'theme.mode',
          device: DeviceKind.android,
          fallback: 'dark',
        ),
        'oled',
      );

      store.clearDeviceOverride('theme.mode', DeviceKind.android);
      expect(
        store.resolve<String>(
          'theme.mode',
          device: DeviceKind.android,
          fallback: 'dark',
        ),
        'obsidian',
      );
    });

    test('exports and imports JSON snapshot via JsonFileSettingsPersistence',
        () async {
      final tempDir = await Directory.systemTemp.createTemp('harrbor_core_test_');
      addTearDown(() async {
        if (await tempDir.exists()) await tempDir.delete(recursive: true);
      });
      final path = '${tempDir.path}${Platform.pathSeparator}settings.json';
      final persistence = JsonFileSettingsPersistence(path);

      final source = SettingsStore()
        ..setShared<String>(HarrborSettingKeys.hubDisplayName, 'Talha')
        ..setDeviceOverride<String>(
          HarrborSettingKeys.hubLauncherLayout,
          DeviceKind.desktop,
          'grid',
        );
      await persistence.save(source);

      final restored = SettingsStore();
      final loaded = await persistence.loadInto(restored);
      expect(loaded, isTrue);
      expect(
        restored.resolve<String>(
          HarrborSettingKeys.hubDisplayName,
          device: DeviceKind.android,
          fallback: 'Howlesh',
        ),
        'Talha',
      );
      expect(
        restored.resolve<String>(
          HarrborSettingKeys.hubLauncherLayout,
          device: DeviceKind.desktop,
          fallback: 'dial',
        ),
        'grid',
      );
      expect(
        restored.resolve<String>(
          HarrborSettingKeys.hubLauncherLayout,
          device: DeviceKind.android,
          fallback: 'dial',
        ),
        'dial',
      );

      restored.clearAllOverridesFor(DeviceKind.desktop);
      expect(restored.overrideCountFor(DeviceKind.desktop), 0);
    });
  });

  group('ModuleRegistry', () {
    test('protects core modules and safely disables or uninstalls optional modules',
        () async {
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

      registry.setEnabled('mod_system', false);
      expect(registry.isEnabled('mod_system', DeviceKind.desktop), isTrue);
      expect(registry.uninstall('mod_system'), isFalse);

      registry.setEnabled('mod_photos', false, device: DeviceKind.android);
      expect(registry.isEnabled('mod_photos', DeviceKind.desktop), isTrue);
      expect(registry.isEnabled('mod_photos', DeviceKind.android), isFalse);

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
