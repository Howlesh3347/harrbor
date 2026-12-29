import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/services/gigapixel.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:integration_test/integration_test.dart';

/// Runs on Windows with `tests/fake_gigapixel` open: the real buttons of a real
/// window of another program, pressed the way Harrbor does it.
class _Queue extends HarrborApiClient {
  _Queue() : super(config: const HarrborServerConfig(baseUrl: 'https://example.com'));

  static const _scales = {5: 6, 6: 2.62};
  final List<int> waiting = [5, 6];
  final List<int> taken = [];
  final Map<int, ({int width, int height})> results = {};
  final List<String> said = [];

  Map<String, dynamic> _job(int id) =>
      {'id': id, 'fmt': 'png', 'factor': _scales[id], 'model': 'Wonder 4', 'cloud': true};

  @override
  Future<Map<String, dynamic>> upscale(String method, String path, {Map<String, Object?>? body}) async {
    if (method == 'GET') {
      return {'waiting': waiting.length, 'taken': [for (final id in taken) _job(id)]};
    }
    if (path == '/next') {
      if (waiting.isEmpty) return {'job': null};
      taken.add(waiting.removeAt(0));
      return {'job': _job(taken.last)};
    }
    said.add('$path $body');
    return {};
  }

  @override
  Future<Map<int, String>> pictureNews(Iterable<int> ids) async =>
      {for (final id in ids) id: results.containsKey(id) ? 'finished' : 'upscaled'};

  @override
  Future<void> upscalePicture(int job, File destination) async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xFF2E8B57), ui.BlendMode.src);
    final image = await recorder.endRecording().toImage(40, 30);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await destination.writeAsBytes(bytes!.buffer.asUint8List());
  }

  @override
  Future<void> upscaleResult(int job, File file, {int pieceSize = 0, int maxRetries = 0}) async {
    final codec = await ui.instantiateImageCodec(await file.readAsBytes());
    final image = (await codec.getNextFrame()).image;
    results[job] = (width: image.width, height: image.height);
    taken.remove(job);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a picture goes through another program and comes back', (tester) async {
    final queue = _Queue();
    Future<String> there() async =>
        'there: ${[for (final p in await const Gigapixel().look()) '${p.kind} ${p.name} ${p.on} ${p.place}']}';
    final folder = Directory.systemTemp.createTempSync('harrbor_gigapixel');
    final worker = UpscaleWorker(client: () => queue, folder: folder);
    expect(await const Gigapixel().isInstalled(), isTrue);
    for (var i = 0; i < 60 && queue.results.length < 2 && !queue.said.any((s) => s.contains('failed')); i++) {
      await worker.check();
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    final log = File('${Platform.environment['PUBLIC']}\\fake-gigapixel-log');
    expect(
      queue.results,
      {5: (width: 240, height: 180), 6: (width: 105, height: 79)},
      reason: '${queue.said} ${log.existsSync() ? log.readAsLinesSync() : 'nothing written'} ${await there()}',
    );
    expect(queue.said, ['/5 {note: Cloud render, 6.00x}', '/6 {note: Cloud render, 2.62x}']);
    // Out of its list, and only that was pressed.
    await worker.check();
    final temp = Platform.environment['PUBLIC']!;
    for (var i = 0; i < 20 && !File('$temp\\fake-gigapixel-removed').existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await worker.check();
    }
    expect(
      File('$temp\\fake-gigapixel-removed').existsSync(),
      isTrue,
      reason: 'in front: ${await const Gigapixel().inFront()}, '
          '${await there()}',
    );
    expect(File('$temp\\fake-gigapixel-wrong').existsSync(), isFalse);
    expect(await const Gigapixel().inFront(), isFalse, reason: 'your window stays in front');
    // Deleted once Immich has it, which is asked at the next look.
    await worker.check();
    expect(folder.listSync(), isEmpty);
    worker.dispose();
  });
}
