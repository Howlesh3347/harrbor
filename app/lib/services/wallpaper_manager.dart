import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:material_ui/material_ui.dart';

/// Metadata for one synced wallpaper stored in Google Drive and cached locally.
@immutable
class HarrborWallpaperItem {
  const HarrborWallpaperItem({
    required this.id,
    required this.group,
    required this.name,
    required this.remoteUrl,
    required this.accentHex,
    this.localPath = '',
  });

  final String id;
  final String group;
  final String name;
  final String remoteUrl;
  final String accentHex;
  final String localPath;

  File? get localFile {
    if (localPath.isEmpty) return null;
    final f = File(localPath);
    return f.existsSync() ? f : null;
  }

  Color get accentColor {
    var clean = accentHex.trim().replaceFirst('#', '');
    if (clean.length == 6) clean = 'FF$clean';
    final parsed = int.tryParse(clean, radix: 16);
    if (parsed == null) return const Color(0xFF007780);
    return Color(parsed);
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'group': group,
        'name': name,
        'url': remoteUrl,
        'accent_hex': accentHex,
        'local_path': localPath,
      };

  factory HarrborWallpaperItem.fromJson(Map<String, dynamic> json) {
    return HarrborWallpaperItem(
      id: '${json['id'] ?? ''}',
      group: '${json['group'] ?? 'yours'}',
      name: '${json['name'] ?? ''}',
      remoteUrl: '${json['url'] ?? ''}',
      accentHex: '${json['accent_hex'] ?? '#007780'}',
      localPath: '${json['local_path'] ?? ''}',
    );
  }
}

/// Cache-first wallpaper manager syncing `/Personal-Harrbor/Harrbor/Wallpapers`
/// from `harrbor-api` and rotating on a synchronized clock across devices.
class WallpaperManager extends ChangeNotifier {
  WallpaperManager({
    required this.settings,
    required this.connection,
    required this.deviceKind,
  }) {
    connection.addListener(_onConnectionChanged);
    settings.addListener(_onSettingsChanged);
  }

  final SettingsStore settings;
  final HarrborConnectionController connection;
  final DeviceKind deviceKind;

  List<HarrborWallpaperItem> _items = const [];
  String? _manualWallpaperId;
  bool _syncing = false;
  String? _cacheDirPath;
  Timer? _rotationTimer;
  int _lastRotationBucket = -1;
  bool _disposed = false;

  List<HarrborWallpaperItem> get items => List.unmodifiable(_items);
  bool get isSyncing => _syncing;

  String get activeGroup => settings.resolve<String>(
        HarrborSettingKeys.wallpaperGroup,
        device: deviceKind,
        fallback: HarrborSettingKeys.defaultWallpaperGroup,
      );

  int get rotationMinutes => settings.resolve<int>(
        HarrborSettingKeys.wallpaperRotationMinutes,
        device: deviceKind,
        fallback: HarrborSettingKeys.defaultWallpaperRotationMinutes,
      );

  List<HarrborWallpaperItem> get _filteredItems {
    final g = activeGroup;
    final cached = _items.where((it) => it.localFile != null).toList();
    if (cached.isEmpty) return const [];
    if (g == 'all') return cached;
    final subset = cached.where((it) => it.group == g).toList();
    return subset.isNotEmpty ? subset : cached;
  }

  HarrborWallpaperItem? get activeItem {
    final list = _filteredItems;
    if (list.isEmpty) return null;
    if (_manualWallpaperId != null && _manualWallpaperId!.isNotEmpty) {
      for (final it in list) {
        if (it.id == _manualWallpaperId) return it;
      }
      for (final it in _items) {
        if (it.id == _manualWallpaperId && it.localFile != null) return it;
      }
    }
    final mins = rotationMinutes;
    if (mins <= 0) return list.first;
    final bucket = DateTime.now().toUtc().millisecondsSinceEpoch ~/ (mins * 60000);
    return list[bucket % list.length];
  }

  File? get activePhotoFile => activeItem?.localFile;

  Color get activeBrandColor =>
      activeItem?.accentColor ?? const Color(0xFF007780);

  void _onConnectionChanged() {
    if (connection.isConnected && !_syncing) {
      unawaited(syncFromServer());
    }
  }

  void _onSettingsChanged() {
    _startRotationTimer();
    notifyListeners();
  }

  void _startRotationTimer() {
    _rotationTimer?.cancel();
    if (rotationMinutes <= 0) return;
    _rotationTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      final mins = rotationMinutes;
      if (mins <= 0) return;
      final bucket =
          DateTime.now().toUtc().millisecondsSinceEpoch ~/ (mins * 60000);
      if (bucket != _lastRotationBucket) {
        _lastRotationBucket = bucket;
        if (_manualWallpaperId == null && !_disposed) {
          notifyListeners();
        }
      }
    });
  }

  Future<String?> _resolveCacheDir() async {
    if (_cacheDirPath != null) return _cacheDirPath;
    try {
      if (Platform.isWindows) {
        final localAppData = Platform.environment['LOCALAPPDATA'];
        if (localAppData != null && localAppData.isNotEmpty) {
          final dir = Directory('$localAppData\\Harrbor\\wallpapers');
          await dir.create(recursive: true);
          _cacheDirPath = dir.path;
          return _cacheDirPath;
        }
      } else if (Platform.isAndroid) {
        const ch = MethodChannel('com.harrbor.harrbor_app/updater');
        final base = await ch.invokeMethod<String>('getUpdateDir');
        if (base != null && base.isNotEmpty) {
          final dir = Directory('$base/wallpapers');
          await dir.create(recursive: true);
          _cacheDirPath = dir.path;
          return _cacheDirPath;
        }
      }
      final fallback = Directory('${Directory.systemTemp.path}/harrbor-wallpapers');
      await fallback.create(recursive: true);
      _cacheDirPath = fallback.path;
      return _cacheDirPath;
    } catch (_) {
      return null;
    }
  }

  /// Loads cached wallpaper metadata & files immediately without waiting on network.
  Future<void> initFromCache() async {
    final dirPath = await _resolveCacheDir();
    if (dirPath == null || _disposed) return;
    final manifest = File('$dirPath/manifest.json');
    if (await manifest.exists()) {
      try {
        final raw = await manifest.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _items = decoded
              .whereType<Map>()
              .map((m) => HarrborWallpaperItem.fromJson(Map<String, dynamic>.from(m)))
              .toList(growable: false);
          if (!_disposed) notifyListeners();
        }
      } catch (_) {
        // Ignore corrupt cache manifest; server sync will rebuild it.
      }
    }
    _startRotationTimer();
    if (connection.isConnected) {
      unawaited(syncFromServer());
    }
  }

  Future<void> _saveManifest(String dirPath) async {
    final manifest = File('$dirPath/manifest.json');
    await manifest.writeAsString(
      jsonEncode(_items.map((e) => e.toJson()).toList(growable: false)),
    );
  }

  /// Fetches `/api/v1/look/wallpapers` and downloads missing images (`yours/` first).
  Future<void> syncFromServer() async {
    final client = connection.client;
    if (client == null || _syncing || _disposed) return;
    final dirPath = await _resolveCacheDir();
    if (dirPath == null || _disposed) return;

    _syncing = true;
    notifyListeners();
    try {
      final baseUrl = connection.config.normalizedBaseUrl;
      final token = connection.config.apiToken.trim();
      final httpClient = HttpClient()..connectionTimeout = const Duration(seconds: 10);
      late final List<Map<String, dynamic>> rawItems;
      try {
        final req = await httpClient
            .getUrl(Uri.parse('$baseUrl/api/v1/look/wallpapers'))
            .timeout(const Duration(seconds: 10));
        if (token.isNotEmpty) {
          req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
        }
        final res = await req.close().timeout(const Duration(seconds: 10));
        final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 10));
        if (res.statusCode < 200 || res.statusCode >= 300) return;
        final parsed = jsonDecode(body) as Map<String, dynamic>;
        rawItems = (parsed['wallpapers'] as List? ?? const [])
            .whereType<Map<String, dynamic>>()
            .toList(growable: false);
      } finally {
        httpClient.close(force: true);
      }

      // Prioritize user's own wallpapers first so the home screen updates immediately.
      rawItems.sort((a, b) {
        final ag = a['group'] == 'yours' ? 0 : 1;
        final bg = b['group'] == 'yours' ? 0 : 1;
        if (ag != bg) return ag.compareTo(bg);
        return '${a['id']}'.compareTo('${b['id']}');
      });

      final existingById = {for (final it in _items) it.id: it};
      final nextItems = <HarrborWallpaperItem>[];

      for (final raw in rawItems) {
        final id = '${raw['id'] ?? ''}'.trim();
        final group = '${raw['group'] ?? 'yours'}';
        final name = '${raw['name'] ?? id}';
        final remoteUrl = '${raw['url'] ?? ''}';
        final accentHex = '${raw['accent_hex'] ?? '#007780'}';
        if (id.isEmpty || remoteUrl.isEmpty) continue;

        final safeName = id.replaceAll('/', '__');
        final localPath = '$dirPath/$safeName';
        final existing = existingById[id];
        final localFile = File(localPath);

        nextItems.add(
          HarrborWallpaperItem(
            id: id,
            group: group,
            name: name,
            remoteUrl: remoteUrl,
            accentHex: accentHex,
            localPath: localFile.existsSync()
                ? localPath
                : (existing?.localPath ?? ''),
          ),
        );
      }
      _items = nextItems;
      await _saveManifest(dirPath);
      if (!_disposed) notifyListeners();

      // Download missing files in background (limit to yours + first 6 umbrel initially, or all sequentially).
      for (var i = 0; i < _items.length; i++) {
        if (_disposed) break;
        final item = _items[i];
        final safeName = item.id.replaceAll('/', '__');
        final localPath = '$dirPath/$safeName';
        final file = File(localPath);
        if (await file.exists()) continue;

        final ok = await _downloadWithAuth(
          url: '$baseUrl${item.remoteUrl}',
          token: token,
          destinationPath: localPath,
        );
        if (ok && !_disposed) {
          final updated = List<HarrborWallpaperItem>.from(_items);
          updated[i] = HarrborWallpaperItem(
            id: item.id,
            group: item.group,
            name: item.name,
            remoteUrl: item.remoteUrl,
            accentHex: item.accentHex,
            localPath: localPath,
          );
          _items = updated;
          await _saveManifest(dirPath);
          notifyListeners();
        }
      }
    } catch (_) {
      // Cache-first: keep existing local wallpapers quietly on error.
    } finally {
      _syncing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<bool> _downloadWithAuth({
    required String url,
    required String token,
    required String destinationPath,
  }) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(url)).timeout(const Duration(seconds: 20));
      if (token.isNotEmpty) {
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      }
      final res = await req.close().timeout(const Duration(seconds: 40));
      if (res.statusCode < 200 || res.statusCode >= 300) return false;
      final tmp = File('$destinationPath.part');
      final sink = tmp.openWrite();
      try {
        await for (final chunk in res.timeout(const Duration(seconds: 40))) {
          sink.add(chunk);
        }
      } finally {
        await sink.close();
      }
      final dest = File(destinationPath);
      if (await dest.exists()) await dest.delete();
      await tmp.rename(dest.path);
      return true;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  void selectWallpaper(String id) {
    _manualWallpaperId = id;
    notifyListeners();
  }

  void enableAutoRotation() {
    _manualWallpaperId = null;
    notifyListeners();
  }

  void nextWallpaper() {
    final list = _filteredItems;
    if (list.isEmpty) return;
    final current = activeItem;
    if (current == null) {
      _manualWallpaperId = list.first.id;
    } else {
      final idx = list.indexWhere((it) => it.id == current.id);
      _manualWallpaperId = list[(idx + 1) % list.length].id;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _rotationTimer?.cancel();
    connection.removeListener(_onConnectionChanged);
    settings.removeListener(_onSettingsChanged);
    super.dispose();
  }
}
