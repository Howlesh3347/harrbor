import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' hide BytesBuilder;
import 'package:flutter/painting.dart';
import 'package:harrbor_core/harrbor_core.dart';

/// A picture as the grid needs it. One with a [stack] above 1 stands for all of
/// its versions.
@immutable
class Picture {
  const Picture({
    required this.id,
    required this.ratio,
    required this.when,
    this.isVideo = false,
    this.stack = 1,
    this.favourite = false,
    this.version = '',
  });

  /// From the short form of the server: see `photos.py`.
  factory Picture.fromRow(List<Object?> row) => Picture(
        id: row[0]! as String,
        ratio: (row[1]! as num).toDouble().clamp(0.05, 20),
        when: DateTime.fromMillisecondsSinceEpoch((row[2]! as int) * 1000, isUtc: true),
        isVideo: row[3] == 1,
        stack: row[4]! as int,
        favourite: row[5] == true,
        version: row[6]! as String,
      );

  final String id;

  /// Width divided by height.
  final double ratio;

  /// The time on the clock where it was taken, marked as UTC.
  final DateTime when;
  final bool isVideo;
  final int stack;
  final bool favourite;

  /// Another one when the picture itself changed.
  final String version;
}

@immutable
class Album {
  Album.fromJson(Map<String, Object?> j)
      : id = '${j['id']}',
        name = '${j['name']}',
        count = j['count'] as int? ?? 0,
        cover = '${j['cover'] ?? ''}';

  final String id;
  final String name;
  final int count;

  /// The picture on its front, or empty.
  final String cover;
}

/// One version of a picture.
@immutable
class PictureFile {
  PictureFile.fromJson(Map<String, Object?> j)
      : id = '${j['id']}',
        name = '${j['name']}',
        width = j['width'] as int? ?? 0,
        height = j['height'] as int? ?? 0,
        bytes = j['bytes'] as int? ?? 0,
        version = '${j['version'] ?? ''}';

  final String id;
  final String name;
  final int width;
  final int height;
  final int bytes;
  final String version;

  double? get ratio => width > 0 && height > 0 ? width / height : null;

  /// "4368 x 3312, 14.5 MP, 12.1 MB", as far as it is known.
  String get facts => [
        if (width > 0 && height > 0) ...[
          '$width × $height',
          '${(width * height / 1e6).toStringAsFixed(width * height < 1e7 ? 1 : 0)} MP',
        ],
        if (bytes > 0) '${(bytes / 1e6).toStringAsFixed(1)} MB',
      ].join(', ');
}

@immutable
class PictureDetails {
  PictureDetails.fromJson(Map<String, Object?> j)
      : file = PictureFile.fromJson(j),
        when = DateTime.fromMillisecondsSinceEpoch((j['when'] as int? ?? 0) * 1000, isUtc: true),
        camera = '${j['camera'] ?? ''}',
        about = '${j['about'] ?? ''}',
        place = '${j['place'] ?? ''}',
        albums = [for (final a in j['albums'] as List? ?? const []) '$a'],
        stack = [
          for (final s in (j['stack'] as List? ?? const []).whereType<Map>())
            PictureFile.fromJson(Map<String, Object?>.from(s)),
        ];

  final PictureFile file;
  final DateTime when;
  final String camera;
  final String about;
  final String place;
  final List<String> albums;

  /// All versions, the one on top first. Empty for a single picture.
  final List<PictureFile> stack;
}

/// What a picture is asked for in.
enum PictureSize {
  /// About 250 pixels, for a grid of many.
  small,

  /// 640 pixels.
  tile,

  /// 1440 pixels, for the whole screen.
  screen,

  /// 4096 pixels, for looking closely.
  large,
}

/// Where the pictures come from. The only thing Photos knows about it.
abstract class PhotoLibrary {
  /// What was shown last time, at once and without the server.
  Future<List<Picture>?> keptPictures({String? album});
  Future<List<Album>?> keptAlbums();

  /// Newest first.
  Future<List<Picture>> pictures({String? album});
  Future<List<Album>> albums();
  Future<PictureDetails> details(String id);
  Future<Uint8List> image(String id, String version, PictureSize size);
}

class PhotosException implements Exception {
  const PhotosException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The library on the server, with everything seen kept on this device.
class ServerPhotoLibrary implements PhotoLibrary {
  ServerPhotoLibrary(this.connection, {Directory? folder, this.maxBytes = 2 * 1024 * 1024 * 1024})
      : folder = folder ??
            Directory('${Directory.systemTemp.path}${Platform.pathSeparator}harrbor-photos') {
    unawaited(_trim());
  }

  final HarrborConnectionController connection;
  final Directory folder;
  final int maxBytes;

  final Map<String, List<Picture>> _pictures = {};
  final Map<String, PictureDetails> _details = {};
  List<Album>? _albums;

  // One client, so a grid of pictures shares a few open connections.
  late final HttpClient _http = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..idleTimeout = const Duration(seconds: 40)
    ..maxConnectionsPerHost = 16;
  final _tiles = _NewestFirst(10);

  File _file(String name) => File('${folder.path}${Platform.pathSeparator}$name');

  Future<HttpClientResponse> _get(String path, {String? etag}) async {
    final config = connection.config;
    try {
      final request = await _http.getUrl(Uri.parse('${config.normalizedBaseUrl}/api/v1/library/$path'));
      connection.authHeaders.forEach(request.headers.set);
      if (etag != null) request.headers.set(HttpHeaders.ifNoneMatchHeader, etag);
      final response = await request.close().timeout(const Duration(seconds: 40));
      if (response.statusCode < 400) return response;
      final said = await response.transform(utf8.decoder).join();
      String? why;
      try {
        why = (jsonDecode(said) as Map)['detail'] as String?;
      } catch (_) {
        // Not from Harrbor's server.
      }
      throw PhotosException(why ?? 'Your server did not answer. Try again.');
    } on PhotosException {
      rethrow;
    } catch (_) {
      throw const PhotosException('Your server did not answer. Try again.');
    }
  }

  static Future<Uint8List> _bytes(HttpClientResponse response) async {
    final all = BytesBuilder(copy: false);
    await response.forEach(all.add);
    return all.takeBytes();
  }

  /// The last answer to [path], from this device.
  Future<Map<String, Object?>?> _kept(String name) async {
    try {
      return jsonDecode(await _file('$name.json').readAsString()) as Map<String, Object?>;
    } catch (_) {
      return null;
    }
  }

  Future<Map<String, Object?>> _ask(String name, String path) async {
    final kept = await _kept(name);
    final response = await _get(path, etag: kept?['etag'] as String?);
    if (response.statusCode == HttpStatus.notModified && kept != null) {
      await response.drain<void>();
      return kept;
    }
    final answer = jsonDecode(utf8.decode(await _bytes(response))) as Map<String, Object?>;
    answer['etag'] = response.headers.value(HttpHeaders.etagHeader);
    try {
      await folder.create(recursive: true);
      await SafeFile(_file('$name.json').path).write(jsonEncode(answer));
    } catch (_) {
      // Only means that it is asked for again next time.
    }
    return answer;
  }

  static List<Picture> _read(Map<String, Object?> answer) =>
      [for (final row in answer['pictures']! as List) Picture.fromRow(row as List)];

  static List<Album> _readAlbums(Map<String, Object?> answer) =>
      [for (final a in answer['albums']! as List) Album.fromJson(a as Map<String, Object?>)];

  @override
  Future<List<Picture>?> keptPictures({String? album}) async {
    final name = 'pictures-${album ?? 'all'}';
    if (_pictures[name] case final known?) return known;
    final kept = await _kept(name);
    return kept == null ? null : _pictures[name] = _read(kept);
  }

  @override
  Future<List<Picture>> pictures({String? album}) async {
    final name = 'pictures-${album ?? 'all'}';
    _details.clear();
    return _pictures[name] = _read(await _ask(name, 'pictures${album == null ? '' : '?album=$album'}'));
  }

  @override
  Future<List<Album>?> keptAlbums() async {
    if (_albums != null) return _albums;
    final kept = await _kept('albums');
    return kept == null ? null : _albums = _readAlbums(kept);
  }

  @override
  Future<List<Album>> albums() async => _albums = _readAlbums(await _ask('albums', 'albums'));

  @override
  Future<PictureDetails> details(String id) async => _details[id] ??= PictureDetails.fromJson(
        jsonDecode(utf8.decode(await _bytes(await _get('pictures/$id')))) as Map<String, Object?>,
      );

  @override
  Future<Uint8List> image(String id, String version, PictureSize size) async {
    final file = _file('${size.name}${Platform.pathSeparator}$id-$version');
    try {
      return await file.readAsBytes();
    } on FileSystemException {
      // Not seen on this device before.
    }
    Future<Uint8List> fetch() async => _bytes(await _get('pictures/$id/${size.name}?v=$version'));
    final small = size == PictureSize.small || size == PictureSize.tile;
    final bytes = await (small ? _tiles.run(fetch) : fetch());
    if (bytes.isEmpty) throw const PhotosException('This picture is empty.');
    unawaited(_keep(file, bytes));
    return bytes;
  }

  Future<void> _keep(File file, Uint8List bytes) async {
    try {
      await file.parent.create(recursive: true);
      final part = File('${file.path}.part${identityHashCode(bytes)}');
      await part.writeAsBytes(bytes);
      await part.rename(file.path);
    } catch (_) {
      // Full or in use: fetched again next time.
    }
  }

  Future<void> _trim() {
    final path = folder.path;
    final limit = maxBytes;
    return Isolate.run(() {
      final root = Directory(path);
      if (!root.existsSync()) return;
      final files = [
        for (final f in root.listSync(recursive: true).whereType<File>()) (f, f.statSync()),
      ]..sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
      var total = files.fold<int>(0, (sum, f) => sum + f.$2.size);
      for (final (file, stat) in files) {
        if (total <= limit) break;
        file.deleteSync();
        total -= stat.size;
      }
    }).catchError((Object _) {});
  }
}

/// Runs a few at a time, the last one asked for first: that is what is on
/// screen now.
class _NewestFirst {
  _NewestFirst(this.atOnce);

  final int atOnce;
  final List<Completer<void>> _waiting = [];
  int _running = 0;

  Future<T> run<T>(Future<T> Function() work) async {
    if (_running >= atOnce) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    } else {
      _running++;
    }
    try {
      return await work();
    } finally {
      if (_waiting.isEmpty) {
        _running--;
      } else {
        _waiting.removeLast().complete();
      }
    }
  }
}

/// A picture of the library in one size, for [Image].
@immutable
class PictureImage extends ImageProvider<PictureImage> {
  const PictureImage(this.library, this.id, this.version, this.size);

  final PhotoLibrary library;
  final String id;
  final String version;
  final PictureSize size;

  /// The best size that can be drawn at once, up to [size].
  static PictureImage? ready(PhotoLibrary library, String id, String version, PictureSize size) {
    for (var n = size.index; n >= 0; n--) {
      final image = PictureImage(library, id, version, PictureSize.values[n]);
      if (PaintingBinding.instance.imageCache.statusForKey(image).keepAlive) return image;
    }
    return null;
  }

  @override
  Future<PictureImage> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(PictureImage key, ImageDecoderCallback decode) =>
      MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1, debugLabel: '$id $size');

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    try {
      final bytes = await library.image(id, version, size);
      return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } catch (_) {
      // So it is tried again the next time it is shown.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is PictureImage && other.id == id && other.version == version && other.size == size;

  @override
  int get hashCode => Object.hash(id, version, size);
}
