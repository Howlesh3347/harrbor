import 'package:flutter/foundation.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:mod_files/mod_files.dart';
import 'package:mod_fotosuper/mod_fotosuper.dart';
import 'package:mod_photos/mod_photos.dart';
import 'package:mod_portfolio/mod_portfolio.dart';
import 'package:mod_system/mod_system.dart';

/// Assembled Layer 0 runtime shared across the Harrbor Hub shell and modules.
class HarrborRuntime {
  HarrborRuntime({
    required this.settings,
    required this.registry,
    required this.storage,
    required this.defaultDeviceKind,
  });

  final SettingsStore settings;
  final ModuleRegistry registry;
  final StorageProvider storage;
  final DeviceKind defaultDeviceKind;

  void dispose() {
    registry.dispose();
    settings.dispose();
  }
}

/// Detects the current platform's [DeviceKind].
DeviceKind detectDeviceKind() {
  if (defaultTargetPlatform == TargetPlatform.android) {
    return DeviceKind.android;
  }
  return DeviceKind.desktop;
}

/// Wires Layer 0 services and registers all installed Layer 1 modules.
HarrborRuntime bootstrapHarrbor({DeviceKind? deviceKind}) {
  final settings = SettingsStore();
  final registry = ModuleRegistry(settings: settings);
  const storage = SystemFallbackStorageProvider();

  // Core-protected system module.
  registry.register(const SystemModule());

  // Swappable Layer 1 modules.
  registry.register(const FilesModule());
  registry.register(const PhotosModule());
  registry.register(const FotoSuperModule());
  registry.register(const PortfolioModule());

  return HarrborRuntime(
    settings: settings,
    registry: registry,
    storage: storage,
    defaultDeviceKind: deviceKind ?? detectDeviceKind(),
  );
}
