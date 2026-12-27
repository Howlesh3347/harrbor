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

  bool taken = false;
  ({int width, int height})? result;
  final List<String> said = [];

  static const _job = {'id': 5, 'fmt': 'png', 'factor': 6, 'model': 'Wonder 4', 'cloud': true};

  @override
  Future<Map<String, dynamic>> upscale(String method, String path, {Map<String, Object?>? body}) async {
    if (method == 'GET') {
      return {'waiting': taken ? 0 : 1, 'taken': taken && result == null ? [_job] : []};
    }
    if (path == '/next') {
      final first = !taken;
      taken = true;
      return {'job': first ? _job : null};
    }
    said.add('$path $body');
    return {};
  }

  @override
  Future<Map<int, String>> pictureNews(Iterable<int> ids) async =>
      {for (final id in ids) id: result == null ? 'upscaled' : 'finished'};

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
    result = (width: image.width, height: image.height);
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a picture goes through another program and comes back', (tester) async {
    final queue = _Queue();
    final folder = Directory.systemTemp.createTempSync('harrbor_gigapixel');
    final worker = UpscaleWorker(client: () => queue, folder: folder);
    expect(await const Gigapixel().isInstalled(), isTrue);
    for (var i = 0; i < 30 && queue.result == null; i++) {
      await worker.check();
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    expect(queue.result, (width: 240, height: 180), reason: '${queue.said}');
    expect(queue.said, ['/5 {note: Cloud render}']);
    // Out of its list, and only that was pressed.
    await worker.check();
    final temp = Directory.systemTemp.path;
    for (var i = 0; i < 20 && !File('$temp\\fake-gigapixel-removed').existsSync(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
      await worker.check();
    }
    expect(
      File('$temp\\fake-gigapixel-removed').existsSync(),
      isTrue,
      reason: 'in front: ${await const Gigapixel().inFront()}, '
          'there: ${[for (final p in await const Gigapixel().look()) '${p.kind} ${p.name} ${p.place}']}',
    );
    expect(File('$temp\\fake-gigapixel-wrong').existsSync(), isFalse);
    expect(await const Gigapixel().inFront(), isFalse, reason: 'your window stays in front');
    // Deleted once Immich has it, which is asked at the next look.
    await worker.check();
    expect(folder.listSync(), isEmpty);
    worker.dispose();
  });
}
