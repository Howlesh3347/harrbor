import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:mod_files/mod_files.dart';
import 'package:mod_photos/mod_photos.dart';
import 'package:mod_system/mod_system.dart';

import 'services/gigapixel.dart';
import 'services/platform_updater.dart';
import 'services/server_logo.dart';
import 'services/session_store.dart';
import 'services/theme_clock.dart';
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
    required this.serverApps,
    required this.wallpapers,
    required this.notifications,
    required this.defaultDeviceKind,
    this.persistence,
    this.sessionPersistence,
  }) {
    if (persistence != null) {
      settings.addListener(_schedulePersist);
    }
    settings.addListener(_scheduleAutoSync);
  }

  late final ThemeClock themeClock =
      ThemeClock(settings: settings, device: defaultDeviceKind);

  final SettingsStore settings;
  final ModuleRegistry registry;
  final StorageProvider storage;
  final HarrborConnectionController connection;
  final HarrborUpdateController updater;
  final InstalledAppsStore installedApps;
  final ServerAppsStore serverApps;
  final WallpaperManager wallpapers;
  final HarrborNotificationController notifications;
  final DeviceKind defaultDeviceKind;
  final SettingsPersistence? persistence;
  final SessionPersistence? sessionPersistence;
  SettingsPersistence? _resolvedPersistence;
  Timer? _persistTimer;
  Timer? _syncTimer;
  bool _isPullingSettings = false;
  bool _initialLoadDone = false;
  bool _readOnly = false;

  /// Works Gigapixel on this PC. Null elsewhere.
  UpscaleWorker? upscaling;

  /// Logo of a server app, from the server.
  ServerLogo serverLogo(ServerApp app) => ServerLogo(
        app.urn,
        address: serverApps.logoUri(app.urn),
        headers: connection.authHeaders,
        folder: switch (_activePersistence) {
          JsonFileSettingsPersistence(:final filePath) => Directory(
              '${File(filePath).parent.path}${Platform.pathSeparator}logos',
            ),
          _ => null,
        },
      );

  /// Prepares the logos of the installed apps, so the dial opens with them.
  /// [keptOnly] leaves out those that still have to come from the server.
  Future<void> prepareLogos({bool keptOnly = false}) async {
    for (final app in serverApps.apps) {
      final logo = serverLogo(app);
      if (!keptOnly || logo.isKept) await HarrborLogo.of(logo);
    }
  }

  ImageProvider serverLogoFor(String urn) => NetworkImage(
        '${serverApps.logoUri(urn)}',
        headers: connection.authHeaders,
      );

  SettingsPersistence? get _activePersistence => _resolvedPersistence ?? persistence;

  void _schedulePersist() {
    _persistTimer?.cancel();
    _persistTimer = Timer(const Duration(milliseconds: 350), () {
      _activePersistence?.save(settings);
    });
  }

  void _scheduleAutoSync() {
    if (!_initialLoadDone || _isPullingSettings || !connection.isConnected) return;
    _syncTimer?.cancel();
    _syncTimer = Timer(const Duration(seconds: 2), () {
      final client = connection.client;
      if (client == null || _isPullingSettings) return;
      unawaited(
        client.pushSettings(settings).catchError((_) {}),
      );
    });
  }

  /// Harrbor opens only for someone who is signed in. A saved sign-in counts,
  /// also while the server cannot be reached.
  bool get needsSignIn =>
      sessionPersistence != null && connection.config.apiToken.trim().isEmpty;

  /// Removes the sign-in from this device.
  Future<void> forgetSession() async {
    connection.updateConfig(
      HarrborServerConfig(baseUrl: connection.config.normalizedBaseUrl),
    );
    connection.disconnect();
    try {
      await sessionPersistence?.clear();
    } on FileSystemException {
      // The server has ended the session, so what is left cannot sign in.
    }
  }

  /// Starts using a new sign-in and keeps it for next time.
  Future<void> signIn(HarrborServerConfig config) async {
    try {
      await sessionPersistence?.save(config);
    } on FileSystemException {
      // Signed in for now; Harrbor asks again next time.
    }
    await _goOnline(config);
    settings.setShared<String>(
      HarrborSettingKeys.syncServerUrl,
      config.normalizedBaseUrl,
    );
    unawaited(wallpapers.syncFromServer());
  }

  Future<void> _goOnline(HarrborServerConfig config) async {
    connection.updateConfig(config);
    final api = HarrborApiClient(config: config);
    final health = await api.checkHealth();
    // Settings come down BEFORE wallpapers sync and before anything is sent
    // up, so this device never overwrites newer choices.
    if (health.ok) {
      try {
        await pullSettingsQuietly(api);
      } catch (_) {
        // Online but settings could not be read: use the saved ones.
      }
    }
    if (connection.config.apiToken == config.apiToken) {
      connection.setHealth(health);
    }
  }

  /// Runs a server pull without triggering the debounced auto-sync push loop.
  ///
  /// The server refusing the session means it was ended elsewhere, so this
  /// device is signed out too.
  Future<void> pullSettingsQuietly(HarrborApiClient client) async {
    _isPullingSettings = true;
    try {
      await client.pullSettingsInto(settings);
      await _activePersistence?.save(settings);
    } on HttpException catch (error) {
      if (error.message.startsWith('HTTP 401') &&
          connection.config.apiToken == client.config.apiToken) {
        await forgetSession();
      }
      rethrow;
    } finally {
      _isPullingSettings = false;
    }
  }

  Future<void> _ensureAndroidPersistence() async {
    if (_activePersistence != null) return;
    if (!Platform.isAndroid) return;
    try {
      const ch = MethodChannel('com.harrbor.harrbor_app/updater');
      final base = await ch.invokeMethod<String>('getPrivateDir');
      if (base != null && base.isNotEmpty) {
        _resolvedPersistence = JsonFileSettingsPersistence('$base/settings.json');
        if (!_readOnly) settings.addListener(_schedulePersist);
      }
    } catch (_) {
      // Keep in-memory settings cleanly if channel unavailable.
    }
  }

  /// Loads everything saved on this device: settings, session, wallpaper.
  ///
  /// No network, so it finishes in a moment and can run before the first
  /// frame. The opening animation then has the right logo and wallpaper.
  ///
  /// [readOnly] is for a second Harrbor beside the open one, such as the share
  /// sheet: it never writes the settings.
  Future<void> loadLocal({bool readOnly = false}) async {
    _readOnly = readOnly;
    await _ensureAndroidPersistence();
    try {
      await _activePersistence?.loadInto(settings);
    } catch (_) {
      // Missing or unreadable file: start from the defaults.
    }
    // Known before the first frame, so it shows either home or the sign-in.
    final saved = await sessionPersistence?.load();
    connection.updateConfig(saved != null && saved.apiToken.isNotEmpty
        ? saved
        : HarrborServerConfig(
            baseUrl: settings.resolve<String>(
              HarrborSettingKeys.syncServerUrl,
              device: defaultDeviceKind,
              fallback: HarrborSettingKeys.defaultSyncServerUrl,
            ),
          ));
    await wallpapers.initFromCache();
  }

  /// Signs in with the saved session and brings settings up to date.
  Future<void> connect() async {
    try {
      if (sessionPersistence != null && !needsSignIn) {
        await _goOnline(connection.config);
      }
    } catch (_) {
      // Stay with what is saved on this device.
    }
    _initialLoadDone = true;
    // After settings are up to date, so an old schedule is not applied.
    themeClock.start();
    if (connection.isConnected) {
      unawaited(serverApps.refresh().then((_) => prepareLogos()));
      unawaited(_askAhead());
    }
  }

  /// Asks for what Settings shows first, so it opens filled in.
  Future<void> _askAhead() async {
    final client = connection.client;
    if (client == null) return;
    for (final (name, ask) in [
      ('telemetry', client.fetchTelemetry),
      ('drive_quota', client.fetchDriveQuota),
      ('auth_status', client.fetchAuthStatus),
    ]) {
      try {
        connection.lastKnown.keep(name, await ask());
      } catch (_) {
        // The page asks again when it opens.
      }
    }
  }

  void dispose() {
    _persistTimer?.cancel();
    _syncTimer?.cancel();
    if (persistence != null || _resolvedPersistence != null) {
      settings.removeListener(_schedulePersist);
    }
    settings.removeListener(_scheduleAutoSync);
    upscaling?.dispose();
    themeClock.dispose();
    wallpapers.dispose();
    installedApps.dispose();
    serverApps.dispose();
    notifications.dispose();
    updater.dispose();
    connection.dispose();
    registry.dispose();
    settings.dispose();
  }
}

/// The colours of Harrbor as they are set now.
HarrborThemeTokens harrborTokens(HarrborRuntime runtime) {
  final look = HomeLook.of(runtime.settings, runtime.defaultDeviceKind);
  return HarrborThemeTokens.darkDefaults
      .withBrand(runtime.wallpapers.activeBrandColor)
      .withGlass(
        window: look(LookSliders.windowTransparency),
        menu: look(LookSliders.menuTransparency),
      );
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

/// Resolves a writable local JSON cache path for the Files module.
String? defaultFilesCachePath() {
  try {
    if (Platform.isWindows) {
      final localAppData = Platform.environment['LOCALAPPDATA'];
      if (localAppData != null && localAppData.isNotEmpty) {
        return '$localAppData\\Harrbor\\cache\\files_cache.json';
      }
    }
    if (Platform.isLinux || Platform.isMacOS) {
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        return '$home/.cache/harrbor/files_cache.json';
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
  DriveRepository offlineFiles = const SignedOutDriveRepository(),
  HarrborConnectionController? connection,
  PhotoLibrary? photos,
}) {
  final kind = deviceKind ?? detectDeviceKind();
  final settings = SettingsStore();
  final registry = ModuleRegistry(settings: settings);
  const storage = SystemFallbackStorageProvider();
  connection ??= HarrborConnectionController();
  final installedApps = InstalledAppsStore(settings: settings);
  final serverApps =
      ServerAppsStore(settings: settings, connection: connection);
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
  registry.register(
    FilesModule(
      repository: offlineFiles,
      cacheFilePath: persistence != null ? defaultFilesCachePath() : null,
    ),
  );

  registry.register(PhotosModule(library: photos));

  return HarrborRuntime(
    settings: settings,
    registry: registry,
    storage: storage,
    connection: connection,
    updater: appUpdater,
    installedApps: installedApps,
    serverApps: serverApps,
    wallpapers: wallpapers,
    notifications: notifications,
    defaultDeviceKind: kind,
    persistence: persistence,
    sessionPersistence: sessionPersistence,
  );
}
