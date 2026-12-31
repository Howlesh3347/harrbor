import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:mod_photos/mod_photos.dart';

/// Made-up pictures: coloured, with their number in the middle.
class FakeLibrary implements PhotoLibrary {
  FakeLibrary({int count = 60, this.waits}) {
    all = [
      for (var n = 0; n < count; n++)
        Picture(
          id: 'p$n',
          ratio: shapes[n % shapes.length],
          when: DateTime.utc(2026, 12, 30, 20).subtract(Duration(hours: 9 * n)),
          stack: n == 1 ? 2 : (n == 3 ? 3 : 1),
          isVideo: n == 5,
          seconds: n == 5 ? 72 : 0,
          version: 'v',
        ),
    ];
  }

  late List<Picture> all;
  List<Picture> trashed = [];

  /// Every change that was asked for.
  final List<String> done = [];
  final Future<void>? waits;
  PhotosException? fails;
  final List<String> asked = [];
  static final Map<String, Uint8List> _drawn = {};

  /// Draws what a test will show, as drawing needs real time.
  Future<void> draw() async {
    for (var n = 0; n < 12; n++) {
      await image('p$n', 'v', PictureSize.tile);
      for (var k = 1; k < 3; k++) {
        await image('p$n.$k', 'v', PictureSize.tile);
      }
    }
  }

  Map<String, Object?> _file(String id, double ratio, {bool big = false}) => {
        'id': id,
        'name': '$id.png',
        'width': ((big ? 9000 : 3000) * ratio).round(),
        'height': big ? 9000 : 3000,
        'bytes': big ? 14200000 : 3100000,
        'version': 'v',
      };

  @override
  Future<List<Picture>?> keptPictures({String? album}) async => null;

  @override
  Future<List<Album>?> keptAlbums() async => null;

  @override
  Future<List<Picture>> pictures({String? album}) async {
    asked.add('pictures $album');
    await waits;
    if (fails case final error?) throw error;
    return switch (album) {
      null => all,
      'trash' => trashed,
      'favourites' => [for (final p in all) if (p.favourite) p],
      _ => all.take(4).toList(),
    };
  }

  @override
  Future<List<Album>> albums() async => [
        Album.fromJson(const {'id': 'a1', 'name': 'A Scene to Remember', 'count': 4, 'cover': 'p1'}),
        Album.fromJson(const {'id': 'a2', 'name': 'Empty', 'count': 0, 'cover': ''}),
      ];

  @override
  Future<PictureDetails> details(String id) async {
    final picture = [...all, ...trashed].firstWhere((p) => p.id == id.split('.').first);
    return PictureDetails.fromJson({
      ..._file(id, picture.ratio, big: picture.stack > 1),
      'when': picture.when.millisecondsSinceEpoch ~/ 1000,
      'albums': ['A Scene to Remember'],
      'camera': 'Sony',
      'stack': picture.stack == 1
          ? <Object>[]
          : [
              _file(id, picture.ratio, big: true),
              for (var k = 1; k < picture.stack; k++) _file('$id.$k', picture.ratio),
            ],
    });
  }

  @override
  Future<Uint8List> image(String id, String version, PictureSize size, {(int, int)? part}) async {
    if (size != PictureSize.tile || !_drawn.containsKey(id)) {
      asked.add('$id ${size.name}${part == null ? '' : ' ${part.$1} ${part.$2}'}');
    }
    return _drawn[id] ??= await _draw(id);
  }

  @override
  Future<void> download(String id, String version, File to, {bool jpeg = false}) async {
    done.add('download $id${jpeg ? ' jpeg' : ''}');
    to.writeAsBytesSync([1]);
  }

  @override
  ({String url, Map<String, String> headers}) video(String id, {bool original = false}) => (url: id, headers: const {});

  @override
  Future<Trashed> trash(List<String> pictures, {bool whole = true}) async {
    done.add('trash $pictures ${whole ? 'whole' : 'only'}');
    if (fails case final error?) throw error;
    final before = all;
    if (whole) {
      trashed = [for (final p in all) if (pictures.contains(p.id)) p];
      all = [for (final p in all) if (!pictures.contains(p.id)) p];
    }
    _undo = before;
    return Trashed(pictures, const [
      ['p1', 'p1.1'],
    ]);
  }

  List<Picture>? _undo;

  @override
  Future<void> restore(Trashed trashed) async {
    done.add('restore ${trashed.pictures} ${trashed.stacks}');
    all = _undo ?? [...this.trashed, ...all];
    this.trashed = [];
  }

  @override
  Future<void> delete(List<String> pictures) async {
    done.add('delete $pictures');
    trashed = [for (final p in trashed) if (!pictures.contains(p.id)) p];
  }

  @override
  Future<void> favourite(List<String> pictures, {required bool on}) async {
    done.add('favourite $pictures $on');
    all = [for (final p in all) pictures.contains(p.id) ? p.withFavourite(on) : p];
  }

  @override
  Future<void> addAlbum(String name, List<String> pictures) async => done.add('album $name $pictures');

  @override
  Future<void> renameAlbum(String album, String name) async => done.add('rename $album $name');

  @override
  Future<void> deleteAlbum(String album) async => done.add('delete album $album');

  @override
  Future<void> putInAlbum(String album, List<String> pictures, {bool inside = true}) async =>
      done.add('${inside ? 'into' : 'out of'} $album $pictures');

  @override
  Future<void> stack(List<String> pictures) async => done.add('stack $pictures');

  @override
  Future<void> unstack(String picture, {bool only = false}) async =>
      done.add('unstack $picture ${only ? 'only' : 'all'}');

  @override
  Future<void> putOnTop(String picture) async => done.add('top $picture');

  @override
  Future<Map<String, String>> work() async => {
        'upscale_reduce': 'Upscale and reduce size',
        'reduce': 'Reduce size',
      };

  @override
  Future<void> sendToWork(
    List<String> pictures, {
    required String mode,
    String album = '',
    bool whole = true,
    bool dropOriginal = false,
  }) async =>
      done.add('work $pictures $mode "$album" ${whole ? 'whole' : 'only'}${dropOriginal ? ' drop' : ''}');

  @override
  Future<List<Picture>> search(String words) async {
    asked.add('search $words');
    return words == 'red' ? all.take(2).toList() : [];
  }

  /// What an upload waits for, and the names that do not work.
  Completer<void>? holds;
  Set<String> refused = {};

  @override
  Future<bool> upload(
    File file, {
    String mode = '',
    String album = '',
    void Function(double part)? onProgress,
    bool Function()? isStopped,
  }) async {
    final name = file.uri.pathSegments.last;
    onProgress?.call(0.5);
    await holds?.future;
    if (isStopped?.call() ?? false) throw const PhotosException('Stopped.');
    if (refused.contains(name)) throw const PhotosException('This kind of file is not a picture or video.');
    done.add('upload $name "$mode" "$album"');
    return !name.startsWith('known');
  }

  static const shapes = [0.75, 1.5, 0.66, 1.0, 0.75, 1.78, 0.8];

  Future<Uint8List> _draw(String id) async {
    final n = int.parse(id.substring(1).split('.').first);
    final ratio = shapes[n % shapes.length];
    final size = Size(240 * ratio, 240);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final hue = (n * 47.0 + (id.contains('.') ? 180 : 0)) % 360;
    canvas.drawRect(Offset.zero & size, Paint()..color = HSLColor.fromAHSL(1, hue, 0.45, 0.4).toColor());
    canvas.drawCircle(
      size.center(Offset.zero),
      70,
      Paint()..color = HSLColor.fromAHSL(1, hue, 0.5, 0.65).toColor(),
    );
    final image = await recorder.endRecording().toImage(size.width.round(), 240);
    return (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  }
}

/// Says what was sent out instead of doing it.
class FakeOutlet extends SendOut {
  FakeOutlet(this.canShare);

  @override
  final bool canShare;
  final List<String> sent = [];

  List<String> _names(List<File> files) => [for (final f in files) f.uri.pathSegments.last];

  @override
  Future<Directory> folder() async => Directory.systemTemp.createTempSync('photos-out');

  @override
  Future<void> share(List<File> files) async => sent.add('share ${_names(files)}');

  @override
  Future<String> save(List<File> files) async {
    sent.add('save ${_names(files)}');
    return 'Downloads';
  }
}

/// A queue with one of everything.
class FakeAutomation implements Automation {
  final List<String> done = [];
  final Map<String, Object?> values = {
    'upscale_model': 'Wonder 4',
    'upscale_factor': 2,
    'max_megapixels': 100,
    'output_format': 'webp',
    'webp_quality': 90,
    'jpegli_distance': 1.2,
    'stack_original': true,
    'share_ask': false,
    'share_mode': 'save',
    'share_album': 'last',
    'paused': false,
    'remind_hours': 3,
  };
  List<WorkRule> _rules = [];
  PhotosException? fails;

  static Map<String, Object?> job(int id, String state, {String mode = 'upscale_reduce', Map<String, Object?> more = const {}}) => {
        'id': id,
        'name': 'picture $id.png',
        'state': state,
        'mode': mode,
        'label': mode == 'reduce' ? 'Reduce size' : 'Upscale and reduce size',
        'album': id.isEven ? 'A Scene to Remember' : '',
        'note': '',
        'error': '',
        'thumb': true,
        'read': true,
        'picture': 'p$id',
        ...more,
      };

  late final Map<WorkView, List<Map<String, Object?>>> jobs = {
    WorkView.todo: [
      job(2, 'upscaling', more: {'queued_there': true}),
      job(3, 'waiting'),
      job(4, 'queued', mode: 'reduce'),
    ],
    WorkView.finished: [
      job(1, 'finished', more: {'from_mb': 88.9, 'to_mb': 3.0}),
    ],
    WorkView.failed: [
      job(6, 'failed', more: {'error': 'Gigapixel did not take this picture.'}),
    ],
  };

  @override
  Future<WorkStatus> status(WorkView view, int page) async {
    if (fails case final error?) throw error;
    return WorkStatus.fromJson({
      'view': view.name,
      'page': page,
      'pages': view == WorkView.finished ? 3 : 1,
      'paused': values['paused'],
      'counts': {for (final v in WorkView.values) v.name: jobs[v]!.length, 'waiting': 1},
      'pc': {'here': false, 'seen': 0, 'problem': ''},
      'jobs': jobs[view],
    });
  }

  @override
  Future<List<({DateTime at, String text})>> events(int job) async =>
      [(at: DateTime(2026, 12, 30, 20, 5), text: 'Saved the original')];

  @override
  ImageProvider thumb(int job) => MemoryImage(FakeLibrary._drawn['p$job']!);

  @override
  Future<void> retry(int job) async => done.add('retry $job');

  @override
  Future<void> remove(int job) async {
    done.add('remove $job');
    for (final list in jobs.values) {
      list.removeWhere((j) => j['id'] == job);
    }
  }

  @override
  Future<void> addLink(String url, {String mode = '', String album = ''}) async =>
      done.add('link $url "$mode" "$album"');

  @override
  Future<WorkSettings> settings() async =>
      (values: values, models: ['Wonder 4', 'Wonder 3'], factors: [2, 4, 6]);

  @override
  Future<WorkSettings> change(Map<String, Object?> values) async {
    done.add('change $values');
    this.values.addAll(values);
    return settings();
  }

  @override
  Future<List<WorkRule>> rules() async => _rules;

  @override
  Future<List<WorkRule>> addRule(String album, String mode) async {
    done.add('rule $album $mode');
    return _rules = [(id: 'r1', albumName: 'A Scene to Remember', label: 'Reduce size')];
  }

  @override
  Future<List<WorkRule>> removeRule(String rule) async => _rules = [];

  @override
  Future<void> extension(String kind, File to) async => done.add('extension $kind');

  @override
  Future<String> connection() async => 'https://api.example.com#hp_1';
}
