import 'dart:convert';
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
        id: 'mod_portfolio',
        displayName: 'Portfolio',
      ));

      registry.setEnabled('mod_system', false);
      expect(registry.isEnabled('mod_system', DeviceKind.desktop), isTrue);
      expect(registry.uninstall('mod_system'), isFalse);

      registry.setEnabled('mod_portfolio', false, device: DeviceKind.android);
      expect(registry.isEnabled('mod_portfolio', DeviceKind.desktop), isTrue);
      expect(registry.isEnabled('mod_portfolio', DeviceKind.android), isFalse);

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

  group('HarrborApiClient', () {
    test('checks health, enforces bearer auth, and syncs settings over loopback',
        () async {
      Map<String, dynamic> stored = {
        'shared': <String, Object?>{},
        'overrides': {'desktop': <String, Object?>{}, 'android': <String, Object?>{}},
      };

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        if (req.uri.path == '/health') {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({
              'ok': true,
              'version': '0.3.0',
              'kvm_required': false,
              'immich_required': false,
              'db_ok': true,
            }));
          await req.response.close();
          return;
        }

        final auth = req.headers.value(HttpHeaders.authorizationHeader);
        if (auth != 'Bearer test-token') {
          req.response.statusCode = HttpStatus.unauthorized;
          await req.response.close();
          return;
        }

        if (req.uri.path == '/api/v1/settings' && req.method == 'PUT') {
          final raw = await utf8.decoder.bind(req).join();
          stored = jsonDecode(raw) as Map<String, dynamic>;
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'ok': true}));
          await req.response.close();
          return;
        }

        if (req.uri.path == '/api/v1/settings' && req.method == 'GET') {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode(stored));
          await req.response.close();
          return;
        }

        if (req.uri.path == '/api/v1/files/list') {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({
              'path': '/Personal-Harrbor',
              'read_only': false,
              'entries': [],
            }));
          await req.response.close();
          return;
        }

        if (req.uri.path == '/api/v1/portfolio/quotes') {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'btc_usd': 47000.0, 'usd_pkr': 277.0}));
          await req.response.close();
          return;
        }

        if (req.uri.path == '/api/v1/backups/status' && req.method == 'GET') {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({
              'configured': true,
              'target_name': 'Hetzner Storage Box',
              'provider_type': 'sftp',
              'encryption': 'restic AES-256',
              'last_status': 'ok',
              'pending_run': false,
              'snapshots': [
                {'short_id': '3d55e526', 'time': '2026-12-20T15:14:04Z'},
              ],
            }));
          await req.response.close();
          return;
        }

        if (req.uri.path == '/api/v1/backups/run' && req.method == 'POST') {
          req.response
            ..statusCode = HttpStatus.ok
            ..headers.contentType = ContentType.json
            ..write(jsonEncode({'ok': true, 'queued': true}));
          await req.response.close();
          return;
        }

        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
      });

      final baseUrl = 'http://${server.address.host}:${server.port}';
      final client = HarrborApiClient(
        config: HarrborServerConfig(baseUrl: baseUrl, apiToken: 'test-token'),
      );

      final health = await client.checkHealth();
      expect(health.ok, isTrue);
      expect(health.version, '0.3.0');
      expect(health.kvmRequired, isFalse);
      expect(health.immichRequired, isFalse);
      expect(health.dbOk, isTrue);

      final files = await client.listFiles('/Personal-Harrbor');
      expect(files['read_only'], isFalse);

      final quotes = await client.fetchPortfolioQuotes();
      expect(quotes['btc_usd'], 47000.0);

      final backupStatus = await client.fetchBackupStatus();
      expect(backupStatus['configured'], isTrue);
      expect(backupStatus['provider_type'], 'sftp');
      final backupRun = await client.triggerBackupNow();
      expect(backupRun['queued'], isTrue);

      final conn = HarrborConnectionController();
      conn.updateConfig(
        HarrborServerConfig(baseUrl: baseUrl, apiToken: 'test-token'),
        health: health,
      );
      expect(conn.isConnected, isTrue);
      expect(conn.client, isNotNull);
      expect(conn.authHeaders[HttpHeaders.authorizationHeader], 'Bearer test-token');

      final local = SettingsStore()
        ..setShared<String>(HarrborSettingKeys.hubDisplayName, 'SyncedUser');
      await client.pushSettings(local);

      final pulled = SettingsStore();
      await client.pullSettingsInto(pulled);
      expect(
        pulled.resolve<String>(
          HarrborSettingKeys.hubDisplayName,
          device: DeviceKind.desktop,
          fallback: 'Howlesh',
        ),
        'SyncedUser',
      );

      // Invalid token must throw HttpException (401).
      final badClient = HarrborApiClient(
        config: HarrborServerConfig(baseUrl: baseUrl, apiToken: 'wrong'),
      );
      expect(
        () => badClient.pullSettingsInto(SettingsStore()),
        throwsA(isA<HttpException>()),
      );
    });

    test('retries once on transient socket drop during health check', () async {
      var hits = 0;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        hits++;
        if (hits == 1) {
          final socket = await req.response.detachSocket(writeHeaders: false);
          socket.destroy();
          return;
        }
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({
            'ok': true,
            'version': '0.3.0',
            'kvm_required': false,
            'immich_required': false,
            'db_ok': true,
          }));
        await req.response.close();
      });

      final client = HarrborApiClient(
        config: HarrborServerConfig(
          baseUrl: 'http://${server.address.host}:${server.port}',
        ),
        timeout: const Duration(seconds: 2),
        maxAttempts: 2,
      );

      final health = await client.checkHealth();
      expect(hits, 2);
      expect(health.ok, isTrue);
      expect(health.version, '0.3.0');
    });
  });

  group('HarrborUpdateController', () {
    test('compareSemVer handles prefixes and build metadata', () {
      expect(compareSemVer('v0.2.1', '0.2.0'), greaterThan(0));
      expect(compareSemVer('0.10.0', '0.2.9'), greaterThan(0));
      expect(compareSemVer('0.2.1+3', 'v0.2.1'), equals(0));
      expect(compareSemVer('0.1.9', '0.2.0'), lessThan(0));
    });

    test('test builds sort before the finished version', () {
      expect(compareSemVer('0.10.0-beta.1', '0.9.0'), greaterThan(0));
      expect(compareSemVer('0.10.0-beta.10', '0.10.0-beta.2'), greaterThan(0));
      expect(compareSemVer('0.10.0', '0.10.0-beta.2'), greaterThan(0));
      expect(compareSemVer('0.10.0-beta.2', 'v0.10.0-beta.2+7'), 0);
    });

    test('newestRelease skips drafts and releases still uploading', () {
      Map<String, dynamic> r(String tag, {bool draft = false, int files = 1}) => {
            'tag_name': tag,
            'draft': draft,
            'assets': List.filled(files, <String, dynamic>{}),
          };
      final best = HarrborUpdateController.newestRelease([
        r('v0.9.0'),
        r('v0.10.0-beta.2'),
        r('v0.10.0-beta.3', files: 0),
        r('v1.0.0', draft: true),
      ]);
      expect(best['tag_name'], 'v0.10.0-beta.2');
    });

    test('automatic checks follow the chosen interval and can be off', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        req.response.write(jsonEncode({'tag_name': 'v0.1.0', 'assets': []}));
        await req.response.close();
      });
      final c = HarrborUpdateController(
        currentVersion: '0.1.0',
        latestReleaseUriOverride:
            Uri.parse('http://${server.address.host}:${server.port}/latest'),
      );
      expect(c.isCheckDue(60), isTrue, reason: 'never checked');
      expect(c.isCheckDue(0), isFalse, reason: 'turned off');
      await c.checkForUpdates(silent: true);
      final at = c.lastCheckedAt!;
      expect(c.isCheckDue(60, now: at.add(const Duration(minutes: 59))), isFalse);
      expect(c.isCheckDue(60, now: at.add(const Duration(minutes: 60))), isTrue);
    });

    test('detects newer GitHub release, parses assets, and runs installer',
        () async {
      var latestTag = 'v0.3.0';
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));

      server.listen((req) async {
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({
            'tag_name': latestTag,
            'body': 'Bug fixes and speed improvements.',
            'html_url': 'https://example.com/releases/$latestTag',
            'published_at': '2026-12-20T12:00:00Z',
            'assets': [
              {
                'name': 'harrbor-windows-x64.zip',
                'browser_download_url':
                    'https://example.com/$latestTag/harrbor-windows-x64.zip',
              },
              {
                'name': 'harrbor-android-universal.apk',
                'browser_download_url':
                    'https://example.com/$latestTag/harrbor-android-universal.apk',
              },
            ],
          }));
        await req.response.close();
      });

      HarrborAppRelease? installedRelease;
      final controller = HarrborUpdateController(
        currentVersion: '0.2.1',
        latestReleaseUriOverride:
            Uri.parse('http://${server.address.host}:${server.port}/latest'),
        installer: (release, onProgress) async {
          onProgress(0.5, 'Downloading v${release.version}...');
          onProgress(1.0, 'Installing v${release.version}...');
          installedRelease = release;
          return const HarrborUpdateInstallResult(
            ok: true,
            message: 'Installer launched.',
          );
        },
      );

      await controller.checkForUpdates();
      expect(controller.status, HarrborUpdateStatus.available);
      expect(controller.hasUpdate, isTrue);
      expect(controller.availableRelease?.version, '0.3.0');
      expect(
        controller.availableRelease?.windowsAssetUrl,
        contains('harrbor-windows-x64.zip'),
      );
      expect(
        controller.availableRelease?.androidAssetUrl,
        contains('harrbor-android-universal.apk'),
      );

      await controller.installAvailableUpdate();
      expect(installedRelease?.version, '0.3.0');
      expect(controller.status, HarrborUpdateStatus.readyToInstall);

      latestTag = 'v0.2.1';
      await controller.checkForUpdates();
      expect(controller.status, HarrborUpdateStatus.upToDate);
      expect(controller.hasUpdate, isFalse);
    });
  });

  group('InstalledAppsStore', () {
    test('starts empty by default, supports add/remove, and checks device support',
        () {
      final settings = SettingsStore();
      final store = InstalledAppsStore(settings: settings);
      addTearDown(store.dispose);

      expect(store.apps, isEmpty);

      store.addApp(
        const InstalledAppEntry(
          id: 'app_desktop_tool',
          name: 'Obsidian',
          windowsTarget: 'Obsidian.exe',
        ),
      );
      final tool = store.byId('app_desktop_tool')!;
      expect(tool.isSupportedOn(DeviceKind.desktop), isTrue);
      expect(tool.isSupportedOn(DeviceKind.android), isFalse);

      store.addApp(
        const InstalledAppEntry(
          id: 'app_custom_apk',
          name: 'Aves Gallery',
          androidPackage: 'deckers.thibault.aves',
        ),
      );
      expect(store.byId('app_custom_apk')?.isSupportedOn(DeviceKind.android), isTrue);
      expect(store.byId('app_custom_apk')?.isSupportedOn(DeviceKind.desktop), isFalse);

      store.toggleInDial('app_custom_apk', false);
      expect(store.dialApps.any((a) => a.id == 'app_custom_apk'), isFalse);

      store.removeApp('app_custom_apk');
      expect(store.byId('app_custom_apk'), isNull);
    });
  });
}
