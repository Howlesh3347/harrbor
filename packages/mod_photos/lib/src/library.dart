import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:harrbor_core/harrbor_core.dart';

import 'server_calls.dart';

export 'server_calls.dart' show PhotosException;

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
    this.seconds = 0,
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
        seconds: row.length > 7 ? (row[7]! as num).toInt() : 0,
      );

  Picture withFavourite(bool on) => Picture(
        id: id,
        ratio: ratio,
        when: when,
        isVideo: isVideo,
        stack: stack,
        favourite: on,
        version: version,
        seconds: seconds,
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

  /// How long a video is.
  final int seconds;

  /// "0:07", "12:30" or "1:02:03".
  String get length {
    String two(int n) => '$n'.padLeft(2, '0');
    final minutes = seconds ~/ 60;
    return minutes < 60
        ? '$minutes:${two(seconds % 60)}'
        : '${minutes ~/ 60}:${two(minutes % 60)}:${two(seconds % 60)}';
  }
}

@immutable
class Album {
  Album.fromJson(Map<String, Object?> j)
      : id = '${j['id']}',
        name = '${j['name']}',
        count = j['count'] as int? ?? 0,
        cover = '${j['cover'] ?? ''}';

  const Album._(this.id, this.name)
      : count = -1,
        cover = '';

  /// Not made by you, but opened in the same way.
  static const Album favourites = Album._('favourites', 'Favourites');
  static const Album trash = Album._('trash', 'Trash');

  bool get isYours => count >= 0;

  final String id;
  final String name;
  /// -1 when it is not counted.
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
        favourite = j['favourite'] == true,
        work = '${j['work'] ?? ''}',
        tags = [for (final t in j['tags'] as List? ?? const []) '$t'],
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
  final bool favourite;

  /// How far Automation is with it: "Waiting", "Finished", "Failed" or empty.
  final String work;
  final List<String> tags;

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

  /// Every pixel, in squares of [partPixels].
  part,
}

const int partPixels = 1024;

/// The longest edge of [PictureSize.large].
const int largePixels = 4096;

/// What went to the trash, for taking it back.
@immutable
class Trashed {
  const Trashed(this.pictures, [this.stacks = const []]);

  final List<String> pictures;

  /// Stacks that were taken apart, the one on top first.
  final List<List<String>> stacks;
}

/// Where the pictures come from. The only thing Photos knows about it.
abstract class PhotoLibrary {
  /// What was shown last time, at once and without the server.
  Future<List<Picture>?> keptPictures({String? album});
  Future<List<Album>?> keptAlbums();

  /// Newest first.
  Future<List<Picture>> pictures({String? album});
  Future<List<Album>> albums();

  /// Pictures with every word of [words] in their name, albums, tags, date and so on.
  Future<List<Picture>> search(String words);
  Future<PictureDetails> details(String id);
  /// [part] is the column and row of a [PictureSize.part].
  Future<Uint8List> image(String id, String version, PictureSize size, {(int, int)? part});

  /// The file itself, or a JPEG of up to [largePixels] that every app can show.
  Future<void> download(String id, String version, File to, {bool jpeg = false});

  /// Where a video can be played from: a copy every device can play if there is
  /// one, or the [original].
  ({String url, Map<String, String> headers}) video(String id, {bool original = false});

  /// Whether it was not there before. [mode] is what Automation does with it.
  Future<bool> upload(
    File file, {
    String mode = '',
    String album = '',
    void Function(double part)? onProgress,
    bool Function()? isStopped,
  });

  // Changes. A picture stands for all of its versions, unless [whole] is false.

  Future<Trashed> trash(List<String> pictures, {bool whole = true});
  Future<void> restore(Trashed trashed);

  /// For good, and only what is in the trash.
  Future<void> delete(List<String> pictures);
  Future<void> favourite(List<String> pictures, {required bool on});
  Future<void> addAlbum(String name, List<String> pictures);
  Future<void> renameAlbum(String album, String name);

  /// The pictures stay.
  Future<void> deleteAlbum(String album);
  Future<void> putInAlbum(String album, List<String> pictures, {bool inside = true});

  /// Makes one stack of them, the largest on top.
  Future<void> stack(List<String> pictures);

  /// Takes the whole stack of [picture] apart, or only takes it out.
  Future<void> unstack(String picture, {bool only = false});
  Future<void> putOnTop(String picture);

  /// What Automation can do with a picture, by its name for it.
  Future<Map<String, String>> work();
  Future<void> sendToWork(
    List<String> pictures, {
    required String mode,
    String album = '',
    bool whole = true,
    bool dropOriginal = false,
  });
}

/// The library on the server, with everything seen kept on this device.
class ServerPhotoLibrary implements PhotoLibrary {
  ServerPhotoLibrary(this.server, {Directory? folder, this.maxBytes = 2 * 1024 * 1024 * 1024})
      : folder = folder ??
            Directory('${Directory.systemTemp.path}${Platform.pathSeparator}harrbor-photos') {
    unawaited(_trim());
  }

  final ServerCalls server;
  final Directory folder;
  final int maxBytes;

  final Map<String, List<Picture>> _pictures = {};
  final Map<String, PictureDetails> _details = {};
  List<Album>? _albums;

  final _tiles = _NewestFirst(10);

  File _file(String name) => File('${folder.path}${Platform.pathSeparator}$name');

  Future<HttpClientResponse> _get(String path, {String? etag}) =>
      server.open('library/$path', etag: etag);

  static Future<Uint8List> _bytes(HttpClientResponse response) => ServerCalls.bytes(response);

  /// The last answer to [path], from this device.
  Future<Map<String, Object?>?> _kept(String name) async {
    try {
      return jsonDecode(await _file('$name.json').readAsString()) as Map<String, Object?>;
    } catch (_) {
      return null;
    }
  }

  /// Null when it is still what [has] says.
  Future<Map<String, Object?>?> _ask(String name, String path, {required bool has}) async {
    final kept = await _kept(name);
    final response = await _get(path, etag: kept?['etag'] as String?);
    if (response.statusCode == HttpStatus.notModified && kept != null) {
      await response.drain<void>();
      return has ? null : kept;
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
    final before = _pictures[name];
    final now = await _ask(name, 'pictures${album == null ? '' : '?album=$album'}', has: before != null);
    // The same list again, so nothing is drawn anew.
    if (now == null) return before!;
    _details.clear();
    return _pictures[name] = _read(now);
  }

  @override
  Future<List<Album>?> keptAlbums() async {
    if (_albums != null) return _albums;
    final kept = await _kept('albums');
    return kept == null ? null : _albums = _readAlbums(kept);
  }

  @override
  Future<List<Album>> albums() async {
    final before = _albums;
    final now = await _ask('albums', 'albums', has: before != null);
    return now == null ? before! : _albums = _readAlbums(now);
  }

  @override
  Future<PictureDetails> details(String id) async => _details[id] ??= PictureDetails.fromJson(
        jsonDecode(utf8.decode(await _bytes(await _get('pictures/$id')))) as Map<String, Object?>,
      );

  @override
  Future<Uint8List> image(String id, String version, PictureSize size, {(int, int)? part}) async {
    final square = part == null ? '' : '/${part.$1}/${part.$2}';
    final file = _file(
      '${size.name}${Platform.pathSeparator}$id-$version${square.replaceAll('/', '-')}',
    );
    try {
      return await file.readAsBytes();
    } on FileSystemException {
      // Not seen on this device before.
    }
    Future<Uint8List> fetch() async => _bytes(await _get('pictures/$id/${size.name}$square?v=$version'));
    final small = size == PictureSize.small || size == PictureSize.tile;
    final bytes = await (small ? _tiles.run(fetch) : fetch());
    if (bytes.isEmpty) throw const PhotosException('This picture is empty.');
    unawaited(_keep(file, bytes));
    return bytes;
  }

  @override
  Future<void> download(String id, String version, File to, {bool jpeg = false}) async {
    final response = await _get('pictures/$id/file/${jpeg ? 'jpeg' : 'original'}?v=$version');
    try {
      await response.pipe(to.openWrite());
    } catch (_) {
      throw const PhotosException('The picture did not arrive completely. Try again.');
    }
  }

  @override
  ({String url, Map<String, String> headers}) video(String id, {bool original = false}) => (
        url: '${server.connection.config.normalizedBaseUrl}/api/v1/library/pictures/$id/file/'
            '${original ? 'original' : 'playback'}',
        headers: server.connection.authHeaders,
      );

  @override
  Future<List<Picture>> search(String words) async {
    final name = 'search $words';
    final before = _pictures[name];
    final response = await _get('search?q=${Uri.encodeQueryComponent(words)}', etag: _found?.$2 == name ? _found!.$1 : null);
    if (response.statusCode == HttpStatus.notModified && before != null) {
      await response.drain<void>();
      return before;
    }
    final answer = jsonDecode(utf8.decode(await _bytes(response))) as Map<String, Object?>;
    // Only the last one is kept.
    _pictures.removeWhere((key, _) => key.startsWith('search '));
    _found = (response.headers.value(HttpHeaders.etagHeader) ?? '', name);
    return _pictures[name] = _read(answer);
  }

  (String, String)? _found;

  @override
  Future<bool> upload(
    File file, {
    String mode = '',
    String album = '',
    void Function(double part)? onProgress,
    bool Function()? isStopped,
  }) async {
    final about = await file.stat();
    final started = await _do('uploads', {
      'name': file.uri.pathSegments.last,
      'size': about.size,
      'modified': about.modified.millisecondsSinceEpoch / 1000,
    });
    final path = 'uploads/${started['id']}';
    final piece = started['piece']! as int;
    var at = 0, failed = 0;
    while (at < about.size) {
      if (isStopped?.call() ?? false) throw const PhotosException('Stopped.');
      try {
        final answer = await server.json(
          'library/$path?offset=$at',
          method: 'PUT',
          piece: (file: file, from: at, to: math.min(at + piece, about.size)),
          patience: const Duration(minutes: 5),
        );
        at = answer['at']! as int;
        failed = 0;
      } on PhotosException {
        if (++failed > 5) rethrow;
        // Goes on where it stopped, once the connection is back.
        await Future<void>.delayed(Duration(seconds: 2 * failed));
        try {
          at = (await server.json('library/$path'))['at']! as int;
        } on PhotosException {
          // The next round says so.
        }
      }
      onProgress?.call(at / about.size);
    }
    final done = await _do(
      '$path/done',
      {'mode': mode, 'album': album},
      patience: const Duration(minutes: 15),
    );
    return done['new'] == true;
  }

  Future<Map<String, Object?>> _do(
    String path,
    Map<String, Object?> body, {
    String method = 'POST',
    Duration patience = const Duration(seconds: 40),
  }) async {
    final answer =
        await server.json('library/$path', method: method, body: body, patience: patience);
    _details.clear();
    return answer;
  }

  @override
  Future<Trashed> trash(List<String> pictures, {bool whole = true}) async {
    final gone = await _do('trash', {'pictures': pictures, 'whole': whole});
    return Trashed(
      [for (final p in gone['pictures']! as List) '$p'],
      [for (final s in gone['stacks']! as List) [for (final p in s as List) '$p']],
    );
  }

  @override
  Future<void> restore(Trashed trashed) =>
      _do('restore', {'pictures': trashed.pictures, 'stacks': trashed.stacks});

  @override
  Future<void> delete(List<String> pictures) => _do('delete', {'pictures': pictures});

  @override
  Future<void> favourite(List<String> pictures, {required bool on}) =>
      _do('favourite', {'pictures': pictures, 'on': on});

  @override
  Future<void> addAlbum(String name, List<String> pictures) =>
      _do('albums', {'name': name, 'pictures': pictures});

  @override
  Future<void> renameAlbum(String album, String name) => _do('albums/$album', {'name': name}, method: 'PUT');

  @override
  Future<void> deleteAlbum(String album) => _do('albums/$album', const {}, method: 'DELETE');

  @override
  Future<void> putInAlbum(String album, List<String> pictures, {bool inside = true}) =>
      _do('albums/$album/pictures', {'pictures': pictures, 'on': inside});

  @override
  Future<void> stack(List<String> pictures) => _do('stacks', {'pictures': pictures});

  @override
  Future<void> unstack(String picture, {bool only = false}) =>
      _do('pictures/$picture/unstack', {'whole': !only});

  @override
  Future<void> putOnTop(String picture) => _do('pictures/$picture/top', const {});

  @override
  Future<Map<String, String>> work() async => {
        for (final c in ((await server.json('library/work'))['choices']! as List).cast<Map>())
          '${c['id']}': '${c['label']}',
      };

  @override
  Future<void> sendToWork(
    List<String> pictures, {
    required String mode,
    String album = '',
    bool whole = true,
    bool dropOriginal = false,
  }) =>
      _do('work', {
        'pictures': pictures,
        'mode': mode,
        'name': album,
        'whole': whole,
        'drop_original': dropOriginal,
      });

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
  const PictureImage(this.library, this.id, this.version, this.size, {this.part});

  final PhotoLibrary library;
  final String id;
  final String version;
  final PictureSize size;
  final (int, int)? part;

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
      final bytes = await library.image(id, version, size, part: part);
      return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } catch (_) {
      // So it is tried again the next time it is shown.
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is PictureImage && other.id == id && other.version == version && other.size == size &&
      other.part == part;

  @override
  int get hashCode => Object.hash(id, version, size, part);
}
