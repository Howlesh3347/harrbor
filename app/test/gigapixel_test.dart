import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_app/services/gigapixel.dart';
import 'package:harrbor_core/harrbor_core.dart';

import 'support/fake_gigapixel.dart';

/// Foto Scale's queue.
class _Queue extends HarrborApiClient {
  _Queue() : super(config: const HarrborServerConfig(baseUrl: 'https://example.com'));

  final List<int> waiting = [];
  final List<int> taken = [];
  final Map<int, String> results = {};
  final List<String> said = [];
  int asked = 0;
  String type = 'jpg';
  bool refuses = false;

  Map<String, dynamic> _job(int id) =>
      {'id': id, 'fmt': type, 'factor': 6, 'model': 'Wonder 4', 'cloud': true};

  @override
  Future<Map<String, dynamic>> upscale(String method, String path, {Map<String, Object?>? body}) async {
    if (method == 'GET') {
      asked++;
      return {'waiting': waiting.length, 'taken': [for (final id in taken) _job(id)]};
    }
    if (path == '/next') {
      if (waiting.isEmpty) return {'job': null};
      taken.add(waiting.removeAt(0));
      return {'job': _job(taken.last)};
    }
    said.add('$path $body');
    final id = int.tryParse(path.replaceFirst('/', ''));
    if (body!.containsKey('back')) {
      taken.remove(id);
      waiting.add(id!);
    }
    if (body.containsKey('failed')) taken.remove(id);
    return {};
  }

  @override
  Future<void> upscalePicture(int job, File destination) async =>
      destination.writeAsString('small');

  @override
  Future<void> upscaleResult(int job, File file, {int pieceSize = 0, int maxRetries = 0}) async {
    if (refuses) throw const HttpException('HTTP 400: this is not the finished picture');
    results[job] = await file.readAsString();
    taken.remove(job);
  }
}

void main() {
  late Directory folder;
  late _Queue queue;
  late FakeGigapixel gigapixel;
  late DateTime time;
  var on = true;

  UpscaleWorker worker() => UpscaleWorker(
        client: () => queue,
        folder: folder,
        gigapixel: gigapixel,
        isOn: () => on,
        pause: const Duration(milliseconds: 1),
        now: () => time,
      );

  setUp(() {
    folder = Directory.systemTemp.createTempSync('harrbor_gigapixel');
    queue = _Queue();
    gigapixel = FakeGigapixel();
    time = DateTime(2026, 12, 27, 17);
    on = true;
  });
  tearDown(() => folder.deleteSync(recursive: true));

  test('pictures go to cloud render at 6x, come back, and leave nothing behind', () async {
    queue.waiting.addAll([1, 2, 3]);
    final w = worker();
    await w.check();
    expect(gigapixel.sent.keys, ['harrbor-1.jpg', 'harrbor-2.jpg', 'harrbor-3.jpg'],
        reason: 'Gigapixel queues them itself');
    expect(gigapixel.list.map((i) => i.scale.first).toSet(), {'6.00x'});
    expect(gigapixel.pressed, isNot(contains('Export 1 image')));
    expect(w.rendering, 3);

    await w.check();
    expect(queue.results, isEmpty, reason: 'an empty file is not a result');
    await gigapixel.finish('harrbor-2.jpg');
    await w.check();
    expect(queue.results, {2: 'large'});
    expect(gigapixel.list.map((i) => gigapixel.nameOf(i.file)), ['harrbor-1.jpg', 'harrbor-3.jpg']);
    await gigapixel.finish('harrbor-1.jpg');
    await gigapixel.finish('harrbor-3.jpg');
    await w.check();
    expect(queue.results.keys.toSet(), {1, 2, 3});
    expect(gigapixel.list, isEmpty);
    expect(folder.listSync(), isEmpty);
    expect(gigapixel.pressed, isNot(contains('Export 1 image')));
    w.dispose();
  });

  test('goes on after Harrbor was closed', () async {
    queue.waiting.add(1);
    final before = worker();
    await before.check();
    before.dispose();
    await gigapixel.finish('harrbor-1.jpg');
    final after = worker();
    await after.check();
    expect(queue.results, {1: 'large'});
    // One that was taken but never got here goes back.
    queue.taken.add(9);
    await after.check();
    expect(queue.said, contains('/9 {back: true}'));
    after.dispose();
  });

  test('waits while you use Gigapixel yourself, and does nothing when turned off', () async {
    queue.waiting.add(1);
    final w = worker();
    on = false;
    await w.check();
    expect(queue.asked, 0);
    on = true;
    gigapixel.front = true;
    await w.check();
    expect(queue.waiting, [1]);
    expect(gigapixel.list, isEmpty);
    gigapixel.front = false;
    await w.check();
    expect(gigapixel.sent, hasLength(1));
    w.dispose();
  });

  test('clears its list later when you are using Gigapixel', () async {
    queue.waiting.add(1);
    final w = worker();
    await w.check();
    await gigapixel.finish('harrbor-1.jpg');
    gigapixel.front = true;
    await w.check();
    expect(queue.results, {1: 'large'}, reason: 'the result does not wait');
    expect(gigapixel.list, hasLength(1));
    gigapixel.front = false;
    await w.check();
    expect(gigapixel.list, isEmpty);
    w.dispose();
  });

  test('answers when Gigapixel asks before a cloud render', () async {
    gigapixel.asks = true;
    queue.waiting.add(1);
    final w = worker();
    await w.check();
    expect(gigapixel.pressed.last, 'Continue');
    expect(w.rendering, 1);
    w.dispose();
  });

  test('says what is wrong with Gigapixel itself, and gives the picture back', () async {
    queue.waiting.addAll([1, 2]);
    gigapixel.model = 'Recover v3';
    final w = worker();
    await w.check();
    expect(queue.said.last, contains('Choose Wonder 4'));
    expect(queue.waiting.toSet(), {1, 2});
    expect(gigapixel.list, isEmpty, reason: 'nothing stays in its list');
    gigapixel.model = 'Wonder v4';
    await w.check();
    expect(w.problem, isEmpty);
    expect(gigapixel.sent, hasLength(2));
    w.dispose();
  });

  test('one bad picture does not hold up the others', () async {
    queue
      ..waiting.add(1)
      ..type = 'gif';
    gigapixel.unknown = {'gif'};
    final w = worker();
    await w.check();
    expect(queue.said.single, contains('did not open this picture (gif)'));
    queue
      ..type = 'png'
      ..waiting.add(2);
    await w.check();
    await gigapixel.finish('harrbor-2.png');
    queue.refuses = true;
    await w.check();
    expect(queue.said.last, contains('not the expected picture'));
    // One that never finishes is told after a while.
    queue.waiting.add(3);
    await w.check();
    time = time.add(const Duration(hours: 1));
    await w.check();
    expect(queue.said.last, contains('did not finish'));
    expect(folder.listSync(), isEmpty);
    w.dispose();
  });

  test('not installed', () async {
    queue.waiting.add(1);
    gigapixel.installed = false;
    final w = worker();
    await w.check();
    await w.check();
    expect(queue.said, [' {problem: Topaz Gigapixel is not on this PC.}'], reason: 'said once');
    w.dispose();
  });
}
