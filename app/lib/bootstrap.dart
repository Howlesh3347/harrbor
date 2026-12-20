import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:mod_files/mod_files.dart';
import 'package:mod_fotosuper/mod_fotosuper.dart';
import 'package:mod_photos/mod_photos.dart';
import 'package:mod_portfolio/mod_portfolio.dart';
import 'package:mod_system/mod_system.dart';

import 'services/platform_updater.dart';
import 'services/session_store.dart';
import 'services/wallpaper_manager.dart';
import 'version.dart';

/// Assembled Layer 0 runtime shared across the Harrbor Hub shell and modules.
class HarrborRuntime {
  HarrborRuntime({
    required this.settings,
    required this.registry,
    required this.storage,
    required this.connection,
    required this.updater,
    required this.installedApps,
    required this.wallpapers,
    required this.notifications,
    required this.defaultDeviceKind,
    this.persistence,
    this.sessionPersistence,
  }) {
    if (persistence != null) {
      settings.addListener(_schedulePersist);
    }
  }

  final SettingsStore settings;
  final ModuleRegistry registry;
  final StorageProvider storage;
  final HarrborConnectionController connection;
  final HarrborUpdateController updater;
  final InstalledAppsStore installedApps;
  final WallpaperManager wallpapers;
  final HarrborNotificationController notifications;
  final DeviceKind defaultDeviceKind;
  final SettingsPersistence? persistence;
  final SessionPersistence? sessionPersistence;
  Timer? _persistTimer;

  void _schedulePersist() {
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 350), () {
      persistence?.save(settings);
    });
  }

  Future<void> loadPersistedSettings() async {
    final p = persistence;
    if (p != null) {
      try {
        await p.loadInto(settings);
        final savedUrl = settings.resolve<String>(
          HarrborSettingKeys.syncServerUrl,
          device: defaultDeviceKind,
          fallback: HarrborSettingKeys.defaultSyncServerUrl,
        );
        connection.updateConfig(HarrborServerConfig(baseUrl: savedUrl));
      } catch (_) {
        // Fall back silently to defaults if local file is missing or unreadable.
      }
    }
    final sp = sessionPersistence;
    if (sp != null) {
      try {
        final saved = await sp.load();
        if (saved != null && saved.apiToken.isNotEmpty) {
          connection.updateConfig(saved);
          unawaited(
            HarrborApiClient(config: saved).checkHealth().then((health) {
              connection.setHealth(health);
            }),
          );
        }
      } catch (_) {
        // Keep local-first state quietly on load error.
      }
    }
    await wallpapers.initFromCache();
  }

  void dispose() {
    _persistTimer?.cancel();
    if (persistence != null) {
      settings.removeListener(_schedulePersist);
    }
    wallpapers.dispose();
    installedApps.dispose();
    notifications.dispose();
    updater.dispose();
    connection.dispose();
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

/// Resolves a writable local JSON path for desktop/mobile settings persistence.
SettingsPersistence? defaultSettingsPersistence() {
  try {
    if (Platform.isWindows) {
      final localAppData = Platform.environment['LOCALAPPDATA'];
      if (localAppData != null && localAppData.isNotEmpty) {
        return JsonFileSettingsPersistence(
          '$localAppData\\Harrbor\\settings.json',
        );
      }
    }
    if (Platform.isLinux || Platform.isMacOS) {
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        return JsonFileSettingsPersistence(
          '$home/.config/harrbor/settings.json',
        );
      }
    }
  } catch (_) {
    return null;
  }
  return null;
}

/// Wires Layer 0 services and registers all installed Layer 1 modules.
HarrborRuntime bootstrapHarrbor({
  DeviceKind? deviceKind,
  SettingsPersistence? persistence,
  SessionPersistence? sessionPersistence,
  HarrborUpdateController? updater,
}) {
  final kind = deviceKind ?? detectDeviceKind();
  final settings = SettingsStore();
  final registry = ModuleRegistry(settings: settings);
  const storage = SystemFallbackStorageProvider();
  final connection = HarrborConnectionController();
  final installedApps = InstalledAppsStore(settings: settings);
  final wallpapers = WallpaperManager(
    settings: settings,
    connection: connection,
    deviceKind: kind,
  );
  final notifications = HarrborNotificationController();
  final appUpdater = updater ??
      HarrborUpdateController(
        currentVersion: kHarrborAppVersion,
        installer: installHarrborUpdate,
      );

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
    connection: connection,
    updater: appUpdater,
    installedApps: installedApps,
    wallpapers: wallpapers,
    notifications: notifications,
    defaultDeviceKind: kind,
    persistence: persistence,
    sessionPersistence: sessionPersistence,
  );
}
