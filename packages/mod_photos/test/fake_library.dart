import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:mod_photos/mod_photos.dart';

/// Made-up pictures: coloured, with their number in the middle.
class FakeLibrary implements PhotoLibrary {
  FakeLibrary({int count = 60, this.waits}) {
    const shapes = [0.75, 1.5, 0.66, 1.0, 0.75, 1.78, 0.8];
    all = [
      for (var n = 0; n < count; n++)
        Picture(
          id: 'p$n',
          ratio: shapes[n % shapes.length],
          when: DateTime.utc(2026, 12, 30, 20).subtract(Duration(hours: 9 * n)),
          stack: n == 1 ? 2 : (n == 3 ? 3 : 1),
          isVideo: n == 5,
          version: 'v',
        ),
    ];
  }

  late List<Picture> all;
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
    return album == null ? all : all.take(4).toList();
  }

  @override
  Future<List<Album>> albums() async => [
        Album.fromJson(const {'id': 'a1', 'name': 'A Scene to Remember', 'count': 4, 'cover': 'p1'}),
        Album.fromJson(const {'id': 'a2', 'name': 'Empty', 'count': 0, 'cover': ''}),
      ];

  @override
  Future<PictureDetails> details(String id) async {
    final picture = all.firstWhere((p) => p.id == id);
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
  Future<Uint8List> image(String id, String version, PictureSize size) async {
    if (size != PictureSize.tile || !_drawn.containsKey(id)) asked.add('$id ${size.name}');
    return _drawn[id] ??= await _draw(id);
  }

  Future<Uint8List> _draw(String id) async {
    final n = int.parse(id.substring(1).split('.').first);
    final ratio = all[n].ratio;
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
