import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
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
    this.thumbUrl = '',
    this.paths = const [],
    this.localPath = '',
  });

  final String id;
  final String group;
  final String name;
  final String remoteUrl;
  final String accentHex;

  /// Small preview on the server.
  final String thumbUrl;

  /// The picture and its smaller copies on Drive, removed together.
  final List<String> paths;

  /// Set once the picture is on this device. Checked when the saved list is
  /// loaded, not on every rebuild: that would touch the disk while scrolling.
  final String localPath;

  File? get localFile => localPath.isEmpty ? null : File(localPath);

  HarrborWallpaperItem withLocalPath(String path) => HarrborWallpaperItem(
        id: id,
        group: group,
        name: name,
        remoteUrl: remoteUrl,
        accentHex: accentHex,
        thumbUrl: thumbUrl,
        paths: paths,
        localPath: path,
      );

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
        'thumb_url': thumbUrl,
        'paths': paths,
        'local_path': localPath,
      };

  factory HarrborWallpaperItem.fromJson(Map<String, dynamic> json) {
    return HarrborWallpaperItem(
      id: '${json['id'] ?? ''}',
      group: '${json['group'] ?? 'yours'}',
      name: '${json['name'] ?? ''}',
      remoteUrl: '${json['url'] ?? ''}',
      accentHex: '${json['accent_hex'] ?? '#007780'}',
      thumbUrl: '${json['thumb_url'] ?? ''}',
      paths: json['paths'] is List
          ? (json['paths'] as List).map((e) => '$e').toList(growable: false)
          : const [],
      localPath: '${json['local_path'] ?? ''}',
    );
  }
}

/// Pictures you grouped under a name of your own.
@immutable
class WallpaperCollection {
  const WallpaperCollection({
    required this.id,
    required this.name,
    this.items = const [],
  });

  final String id;
  final String name;

  /// Ids of the wallpapers in it.
  final List<String> items;

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'items': items};

  static List<WallpaperCollection> listFrom(String json) {
    try {
      final decoded = jsonDecode(json);
      if (decoded is! List) return const [];
      return [
        for (final c in decoded.whereType<Map>())
          if (c['id'] is String && (c['id'] as String).isNotEmpty)
            WallpaperCollection(
              id: c['id'] as String,
              name: '${c['name'] ?? 'Collection'}',
              items: c['items'] is List
                  ? [for (final i in c['items'] as List) '$i']
                  : const [],
            ),
      ];
    } on FormatException {
      return const [];
    }
  }
}

/// Keeps your wallpapers on this device and decides which one shows.
///
/// The choice depends only on the full list and the clock, never on how many
/// pictures have finished downloading, so it is the same on every device and
/// does not change while a sync is running.
class WallpaperManager extends ChangeNotifier {
  WallpaperManager({
    required this.settings,
    required this.connection,
    required this.deviceKind,
    this.cacheDir,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    connection.addListener(_onConnectionChanged);
    settings.addListener(_onSettingsChanged);
    _seen = _relevantSettings();
  }

  final SettingsStore settings;
  final HarrborConnectionController connection;
  final DeviceKind deviceKind;

  /// Overrides where pictures are kept, for tests.
  final String? cacheDir;
  final DateTime Function() _clock;

  static const Color _defaultAccent = Color(0xFF007780);

  List<HarrborWallpaperItem> _items = const [];
  HarrborWallpaperItem? _shown;

  /// Picture chosen with "Next" while rotating; holds until the next turn.
  (String id, int turn)? _held;
  bool _syncing = false;
  bool _syncAgain = false;
  bool _busyUploading = false;
  String? _dir;
  Timer? _timer;
  bool _disposed = false;
  late String _seen;

  List<HarrborWallpaperItem> get items => List.unmodifiable(_items);
  bool get isSyncing => _syncing;
  bool get isUploading => _busyUploading;

  T _setting<T>(String key, T fallback) =>
      settings.resolve<T>(key, device: deviceKind, fallback: fallback);

  List<WallpaperCollection> get collections => WallpaperCollection.listFrom(
      _setting(HarrborSettingKeys.wallpaperCollections, '[]'));

  /// The collection in use, or null for all pictures.
  WallpaperCollection? get activeCollection {
    final id = _setting(HarrborSettingKeys.wallpaperCollection, '');
    if (id.isEmpty) return null;
    for (final c in collections) {
      if (c.id == id) return c;
    }
    return null;
  }

  int get rotationMinutes => _setting(
        HarrborSettingKeys.wallpaperRotationMinutes,
        HarrborSettingKeys.defaultWallpaperRotationMinutes,
      );

  String get _chosenId => _setting(HarrborSettingKeys.wallpaperCurrent, '');

  /// Pictures that take turns, downloaded or not. A collection with nothing
  /// ticked yet uses all of them, so the screen is never empty.
  List<HarrborWallpaperItem> get inRotation {
    final ids = activeCollection?.items.toSet();
    if (ids == null) return _items;
    final some = _items.where((i) => ids.contains(i.id)).toList(growable: false);
    return some.isEmpty ? _items : some;
  }

  /// The wallpaper on screen now.
  HarrborWallpaperItem? get activeItem => _shown;
  File? get activePhotoFile => _shown?.localFile;
  Color get activeBrandColor => _shown?.accentColor ?? _defaultAccent;

  int get _turn {
    final minutes = rotationMinutes;
    return minutes <= 0
        ? 0
        : _clock().toUtc().millisecondsSinceEpoch ~/ (minutes * 60000);
  }

  /// The wallpaper that should be showing, downloaded or not.
  HarrborWallpaperItem? get _wanted {
    final list = inRotation;
    if (list.isEmpty) return null;
    HarrborWallpaperItem? byId(String id) {
      for (final item in _items) {
        if (item.id == id) return item;
      }
      return null;
    }

    if (rotationMinutes <= 0) return byId(_chosenId) ?? list.first;
    final held = _held;
    if (held != null && held.$2 == _turn) {
      final item = byId(held.$1);
      if (item != null) return item;
    }
    return list[_turn % list.length];
  }

  /// Moves to the wanted picture once it is on this device; until then the
  /// current one stays. Returns true when the picture changed.
  bool _settle() {
    final wanted = _wanted;
    var next = _shown;
    if (wanted?.localFile != null) {
      next = wanted;
    } else if (next == null) {
      for (final item in [...inRotation, ..._items]) {
        if (item.localFile != null) {
          next = item;
          break;
        }
      }
    }
    final changed = next?.localPath != _shown?.localPath;
    _shown = next;
    return changed;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _onConnectionChanged() {
    if (connection.isConnected && !_syncing) unawaited(syncFromServer());
  }

  String _relevantSettings() =>
      '${_setting(HarrborSettingKeys.wallpaperCollection, '')}|'
      '${_setting(HarrborSettingKeys.wallpaperCollections, '')}|$rotationMinutes|$_chosenId|${_setting(HarrborSettingKeys.wallpaperFrames, '')}';

  void _onSettingsChanged() {
    final now = _relevantSettings();
    // Moving any other slider must not rebuild everything that shows a
    // wallpaper.
    if (now == _seen) return;
    _seen = now;
    _startTimer();
    _settle();
    _notify();
    if (inRotation.any((i) => i.localFile == null)) {
      unawaited(syncFromServer());
    }
  }

  void _startTimer() {
    _timer?.cancel();
    if (rotationMinutes <= 0) return;
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (_settle()) _notify();
    });
  }

  Future<String?> _resolveDir() async {
    if (_dir != null) return _dir;
    try {
      String? base = cacheDir;
      if (base == null && Platform.isWindows) {
        final local = Platform.environment['LOCALAPPDATA'];
        if (local != null && local.isNotEmpty) base = '$local\\Harrbor';
      } else if (base == null && Platform.isAndroid) {
        // Private storage, not the cache: Android may empty that any time,
        // and the wallpaper has to be there for the opening animation.
        const channel = MethodChannel('com.harrbor.harrbor_app/updater');
        base = await channel.invokeMethod<String>('getPrivateDir');
      }
      base ??= '${Directory.systemTemp.path}/harrbor';
      final dir = Directory('$base${Platform.pathSeparator}wallpapers');
      await dir.create(recursive: true);
      return _dir = dir.path;
    } catch (_) {
      return null;
    }
  }

  String _pathFor(String dir, String id) =>
      '$dir${Platform.pathSeparator}${id.replaceAll('/', '__')}';

  /// Shows the saved wallpaper. Never waits for the network, so it can run
  /// before the first frame.
  Future<void> initFromCache() async {
    final dir = await _resolveDir();
    if (dir == null || _disposed) return;
    try {
      final manifest = File('$dir${Platform.pathSeparator}manifest.json');
      final decoded = jsonDecode(await manifest.readAsString());
      if (decoded is List) {
        final loaded = <HarrborWallpaperItem>[];
        for (final raw in decoded.whereType<Map>()) {
          final item =
              HarrborWallpaperItem.fromJson(Map<String, dynamic>.from(raw));
          final there =
              item.localPath.isNotEmpty && await File(item.localPath).exists();
          loaded.add(there ? item : item.withLocalPath(''));
        }
        _items = loaded;
      }
    } catch (_) {
      // First run, or an unreadable list: the next sync rebuilds it.
    }
    if (_disposed) return;
    _settle();
    _startTimer();
    _notify();
    if (connection.isConnected) unawaited(syncFromServer());
  }

  Future<void> _saveManifest(String dir) async {
    final file = File('$dir${Platform.pathSeparator}manifest.json');
    final part = File('${file.path}.part');
    await part.writeAsString(jsonEncode([for (final i in _items) i.toJson()]));
    await part.rename(file.path);
  }

  /// Downloads [item] now if this device does not have it, and returns it.
  Future<HarrborWallpaperItem?> ensureLocal(HarrborWallpaperItem item) async {
    if (item.localFile != null) return item;
    final dir = await _resolveDir();
    if (dir == null || connection.client == null) return null;
    final path = _pathFor(dir, item.id);
    if (!await _download(item.remoteUrl, path)) return null;
    final got = item.withLocalPath(path);
    _items = [for (final i in _items) i.id == item.id ? got : i];
    await _saveManifest(dir);
    _notify();
    return got;
  }

  /// Reads the list from the server, then downloads what this device needs:
  /// the wanted picture first, then the others that take turns.
  Future<void> syncFromServer() async {
    if (connection.client == null || _disposed) return;
    if (_syncing) {
      _syncAgain = true;
      return;
    }
    final dir = await _resolveDir();
    if (dir == null || _disposed) return;
    _syncing = true;
    _notify();
    try {
      final fresh = await _fetchList();
      if (_disposed) return;
      final known = {for (final i in _items) i.id: i.localPath};
      final next = <HarrborWallpaperItem>[];
      for (final item in fresh) {
        final path = _pathFor(dir, item.id);
        final saved = known[item.id] ?? '';
        next.add(item.withLocalPath(
          saved.isNotEmpty ? saved : (await File(path).exists() ? path : ''),
        ));
      }
      final before = known.keys.toSet();
      _items = next;
      _adoptOldGroup();
      if (_addNewToCollection && before.isNotEmpty) {
        _addNewToCollection = false;
        _tick([
          for (final i in next)
            if (!before.contains(i.id)) i.id,
        ], true);
      }
      _settle();
      await _saveManifest(dir);
      _notify();

      final failed = <String>{};
      while (!_disposed) {
        final wanted = _wanted;
        final missing = [
          if (wanted != null) wanted,
          ...inRotation,
        ].where((i) => i.localFile == null && !failed.contains(i.id));
        if (missing.isEmpty) break;
        final item = missing.first;
        final path = _pathFor(dir, item.id);
        if (!await _download(item.remoteUrl, path)) {
          failed.add(item.id);
          continue;
        }
        _items = [
          for (final i in _items) i.id == item.id ? i.withLocalPath(path) : i,
        ];
        await _saveManifest(dir);
        // Quiet unless the picture on screen changes: the gallery is told once
        // at the end.
        if (_settle()) _notify();
      }
      await _removeLeftovers(dir);
    } catch (_) {
      // Keep the saved wallpapers when the server cannot be reached.
    } finally {
      _syncing = false;
      _notify();
      if (_syncAgain && !_disposed) {
        _syncAgain = false;
        unawaited(syncFromServer());
      }
    }
  }

  Future<List<HarrborWallpaperItem>> _fetchList() async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await http
          .getUrl(Uri.parse(
              '${connection.config.normalizedBaseUrl}/api/v1/look/wallpapers'))
          .timeout(const Duration(seconds: 10));
      authHeaders.forEach(request.headers.set);
      final response =
          await request.close().timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      final body = await response.transform(utf8.decoder).join();
      final list = (jsonDecode(body) as Map<String, dynamic>)['wallpapers'];
      final items = [
        for (final raw in (list as List? ?? const []).whereType<Map>())
          HarrborWallpaperItem.fromJson({
            ...Map<String, dynamic>.from(raw),
            'local_path': '',
          }),
      ].where((i) => i.id.isNotEmpty && i.remoteUrl.isNotEmpty).toList();
      return items
        ..sort((a, b) {
          if (a.group != b.group) return a.group == 'yours' ? -1 : 1;
          return a.id.compareTo(b.id);
        });
    } finally {
      http.close(force: true);
    }
  }

  /// Sent with every picture request, also by the gallery's previews.
  Map<String, String> get authHeaders => connection.authHeaders;

  String thumbUrlFor(HarrborWallpaperItem item) =>
      '${connection.config.normalizedBaseUrl}'
      '${item.thumbUrl.isEmpty ? item.remoteUrl : item.thumbUrl}';

  Future<bool> _download(String url, String destination) async {
    final http = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    final part = File('$destination.part');
    try {
      final request = await http
          .getUrl(Uri.parse('${connection.config.normalizedBaseUrl}$url'))
          .timeout(const Duration(seconds: 20));
      authHeaders.forEach(request.headers.set);
      final response =
          await request.close().timeout(const Duration(seconds: 40));
      if (response.statusCode != 200) return false;
      await response
          .timeout(const Duration(seconds: 40))
          .pipe(part.openWrite());
      await part.rename(destination);
      return true;
    } catch (_) {
      return false;
    } finally {
      http.close(force: true);
    }
  }

  /// Deletes pictures no longer in the list, such as small copies replaced by
  /// their originals.
  Future<void> _removeLeftovers(String dir) async {
    final keep = {
      for (final i in _items)
        if (i.localPath.isNotEmpty) i.localPath,
      if (_shown != null) _shown!.localPath,
      '$dir${Platform.pathSeparator}manifest.json',
    };
    await for (final entry in Directory(dir).list()) {
      if (entry is File && !keep.contains(entry.path)) {
        try {
          await entry.delete();
        } on FileSystemException {
          // In use; the next sync tries again.
        }
      }
    }
  }

  // --- Collections ---

  /// Set after an upload: the new pictures join the collection in use.
  bool _addNewToCollection = false;

  void _saveCollections(List<WallpaperCollection> all) =>
      settings.setShared<String>(
        HarrborSettingKeys.wallpaperCollections,
        jsonEncode([for (final c in all) c.toJson()]),
      );

  void _replace(WallpaperCollection next) => _saveCollections([
        for (final c in collections) c.id == next.id ? next : c,
      ]);

  /// 0.9.0 had two fixed groups. Whichever was chosen becomes a collection you
  /// can rename and change.
  void _adoptOldGroup() {
    final group = _setting(HarrborSettingKeys.oldWallpaperGroup, '');
    if (group.isEmpty) return;
    final members = [
      for (final i in _items)
        if (i.group == group) i.id,
    ];
    settings.batch(() {
      if (collections.isEmpty && members.isNotEmpty) {
        _saveCollections([
          WallpaperCollection(
              id: 'first', name: 'My collection', items: members),
        ]);
        useCollection('first');
      }
      settings.removeShared(HarrborSettingKeys.oldWallpaperGroup);
    });
  }

  /// Uses the collection with [id]; an empty id uses all pictures.
  void useCollection(String id) {
    _held = null;
    settings.setShared<String>(HarrborSettingKeys.wallpaperCollection, id);
  }

  /// Adds an empty collection and uses it.
  void createCollection(String name) {
    final id = _clock().microsecondsSinceEpoch.toRadixString(36);
    settings.batch(() {
      _saveCollections(
          [...collections, WallpaperCollection(id: id, name: name)]);
      useCollection(id);
    });
  }

  void renameCollection(WallpaperCollection c, String name) => _replace(
      WallpaperCollection(id: c.id, name: name, items: c.items));

  /// Removes the collection only; its pictures stay.
  void deleteCollection(WallpaperCollection c) => settings.batch(() {
        _saveCollections([
          for (final other in collections)
            if (other.id != c.id) other,
        ]);
        useCollection('');
      });

  void _tick(Iterable<String> ids, bool on) {
    final c = activeCollection;
    if (c == null || ids.isEmpty) return;
    final changed = ids.toSet();
    _replace(WallpaperCollection(id: c.id, name: c.name, items: [
      for (final i in c.items)
        if (!changed.contains(i)) i,
      if (on) ...changed,
    ]));
  }

  /// Adds [item] to the collection in use, or takes it out.
  void setInCollection(HarrborWallpaperItem item, bool on) =>
      _tick([item.id], on);

  /// Uses one picture and stops rotating.
  void selectWallpaper(String id) {
    _held = null;
    settings.batch(() {
      settings.setShared<String>(HarrborSettingKeys.wallpaperCurrent, id);
      settings.setShared<int>(HarrborSettingKeys.wallpaperRotationMinutes, 0);
    });
  }

  /// Turns rotation on every [minutes], or off (0) keeping today's picture.
  void setRotation(int minutes) {
    _held = null;
    settings.batch(() {
      if (minutes <= 0 && _shown != null) {
        settings.setShared<String>(
            HarrborSettingKeys.wallpaperCurrent, _shown!.id);
      } else if (minutes > 0) {
        settings.setShared<int>(
            HarrborSettingKeys.wallpaperRotationEvery, minutes);
      }
      settings.setShared<int>(
          HarrborSettingKeys.wallpaperRotationMinutes, minutes);
    });
  }

  /// Interval used when rotation is switched on.
  int get rotationEvery => rotationMinutes > 0
      ? rotationMinutes
      : _setting(HarrborSettingKeys.wallpaperRotationEvery,
          HarrborSettingKeys.defaultWallpaperRotationMinutes);

  void nextWallpaper() {
    final list = inRotation.where((i) => i.localFile != null).toList();
    if (list.length < 2) return;
    final at = list.indexWhere((i) => i.id == _shown?.id);
    final next = list[(at + 1) % list.length];
    if (rotationMinutes <= 0) {
      settings.setShared<String>(HarrborSettingKeys.wallpaperCurrent, next.id);
      return;
    }
    _held = (next.id, _turn);
    if (_settle()) _notify();
  }

  // --- Framing ---

  Map<String, dynamic> get _frames {
    try {
      final decoded =
          jsonDecode(_setting(HarrborSettingKeys.wallpaperFrames, '{}'));
      if (decoded is Map<String, dynamic>) return decoded;
    } on FormatException {
      // Unreadable: every picture is centred.
    }
    return {};
  }

  /// Which part of the picture [device] shows.
  WallpaperFrame frameFor(String? id, [DeviceKind? device]) {
    final entry = id == null ? null : _frames[id];
    return WallpaperFrame.fromJson(
      entry is Map ? entry[(device ?? deviceKind).name] : null,
    );
  }

  void saveFrames(String id, Map<DeviceKind, WallpaperFrame> frames) {
    final all = _frames;
    if (frames.values.every((f) => f.isDefault)) {
      all.remove(id);
    } else {
      all[id] = {for (final e in frames.entries) e.key.name: e.value.toJson()};
    }
    settings.setShared<String>(
        HarrborSettingKeys.wallpaperFrames, jsonEncode(all));
  }

  // --- Adding and removing ---

  static const String _yoursFolder =
      '/Personal-Harrbor/Harrbor/Wallpapers/yours';

  /// Adds pictures to your collection in their original quality.
  Future<int> upload(List<File> files) async {
    final client = connection.client;
    if (client == null) throw const HttpException('Sign in to add wallpapers.');
    _busyUploading = true;
    _notify();
    var added = 0;
    try {
      for (final file in files) {
        await client.uploadFile(
          folder: _yoursFolder,
          name: file.uri.pathSegments.last,
          size: await file.length(),
          openRead: file.openRead,
        );
        added++;
      }
    } finally {
      _busyUploading = false;
      _notify();
      if (added > 0) {
        _addNewToCollection = activeCollection != null;
        unawaited(syncFromServer());
      }
    }
    return added;
  }

  /// Moves a picture to Trash, where it stays for 30 days.
  Future<void> remove(HarrborWallpaperItem item) async {
    final client = connection.client;
    if (client == null) throw const HttpException('Sign in to remove wallpapers.');
    await client.deleteFiles(item.paths);
    _items = [
      for (final i in _items)
        if (i.id != item.id) i,
    ];
    if (_shown?.id == item.id) _shown = null;
    if (collections.any((c) => c.items.contains(item.id))) {
      _saveCollections([
        for (final c in collections)
          WallpaperCollection(id: c.id, name: c.name, items: [
            for (final i in c.items)
              if (i != item.id) i,
          ]),
      ]);
    }
    _settle();
    _notify();
    unawaited(syncFromServer());
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    connection.removeListener(_onConnectionChanged);
    settings.removeListener(_onSettingsChanged);
    super.dispose();
  }
}
