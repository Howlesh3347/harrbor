import 'dart:async';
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

  /// What Foto Scale has, but Immich does not yet.
  final Set<int> onTheirWay = {};
  bool slowImmich = false;

  @override
  Future<Map<int, String>> pictureNews(Iterable<int> ids) async => {
        for (final id in ids)
          id: onTheirWay.contains(id)
              ? 'upscaled'
              : results.containsKey(id)
                  ? 'finished'
                  : waiting.contains(id)
                      ? 'waiting'
                      : 'gone',
      };

  num factor = 6;
  Map<String, dynamic> _job(int id) =>
      {'id': id, 'fmt': type, 'factor': factor, 'model': 'Wonder 4', 'cloud': true};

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
    if (slowImmich) onTheirWay.add(job);
    taken.remove(job);
  }
}

void main() {
  late Directory folder;
  late _Queue queue;
  late FakeGigapixel gigapixel;
  late DateTime time;
  var when = UpscaleWhen.always;
  final told = <String>[];

  UpscaleWorker worker() => UpscaleWorker(
        client: () => queue,
        folder: folder,
        gigapixel: gigapixel,
        when: () => when,
        onWaiting: (n) => told.add('$n wait'),
        onDone: (n) => told.add('$n done'),
        pause: const Duration(milliseconds: 1),
        now: () => time,
      );

  setUp(() {
    folder = Directory.systemTemp.createTempSync('harrbor_gigapixel');
    queue = _Queue();
    gigapixel = FakeGigapixel();
    time = DateTime(2026, 12, 27, 17);
    when = UpscaleWhen.always;
    told.clear();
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
    expect(queue.results, isEmpty, reason: 'nothing there yet');
    await gigapixel.sent['harrbor-2.jpg']!.writeAsString('half');
    await w.check();
    expect(queue.results, isEmpty, reason: 'half a file is not a result');
    await gigapixel.finish('harrbor-2.jpg');
    await w.check();
    expect(queue.results, {2: 'largeIEND'});
    expect(gigapixel.list.map((i) => gigapixel.nameOf(i.file)), ['harrbor-1.jpg', 'harrbor-3.jpg']);
    await gigapixel.finish('harrbor-1.jpg');
    await gigapixel.finish('harrbor-3.jpg');
    await w.check();
    expect(queue.results.keys.toSet(), {1, 2, 3});
    expect(gigapixel.list, isEmpty);
    await w.check();
    expect(folder.listSync(), isEmpty);
    expect(told, ['3 done']);
    expect(gigapixel.pressed, isNot(contains('Export 1 image')));
    w.dispose();
  });

  test('asks once, again when there are more, and starts at your word', () async {
    when = UpscaleWhen.ask;
    queue.waiting.addAll([1, 2]);
    final w = worker();
    await w.check();
    await w.check();
    expect(told, ['2 wait']);
    queue.waiting.add(3);
    await w.check();
    expect(told, ['2 wait', '3 wait']);
    expect(gigapixel.list, isEmpty, reason: 'nothing starts before you say so');
    expect(queue.taken, isEmpty);
    unawaited(w.process());
    // One more comes in meanwhile: it goes along.
    queue.waiting.add(4);
    await w.check();
    await w.check();
    expect(gigapixel.sent, hasLength(4));
    for (final name in gigapixel.sent.keys.toList()) {
      await gigapixel.finish(name);
    }
    for (var i = 0; i < 3; i++) {
      await w.check();
    }
    expect(told.last, '4 done');
    // The next ones are asked about again.
    queue.waiting.add(5);
    await w.check();
    expect(told.last, '1 wait');
    expect(gigapixel.sent, hasLength(4));
    w.dispose();
  });

  test('the files stay on the PC until the result is in Immich', () async {
    queue
      ..waiting.add(1)
      ..slowImmich = true;
    final w = worker();
    await w.check();
    await gigapixel.finish('harrbor-1.jpg');
    await w.check();
    await w.check();
    expect(queue.results, {1: 'largeIEND'});
    expect(folder.listSync(), hasLength(1));
    expect(told, isEmpty);
    queue.onTheirWay.clear();
    // Also when Harrbor was closed in between.
    w.dispose();
    final after = worker();
    await after.check();
    expect(folder.listSync(), isEmpty);
    after.dispose();
  });

  test('goes on after Harrbor was closed', () async {
    queue.waiting.add(1);
    final before = worker();
    await before.check();
    before.dispose();
    await gigapixel.finish('harrbor-1.jpg');
    final after = worker();
    await after.check();
    expect(queue.results, {1: 'largeIEND'});
    // One that was taken but never got here goes back.
    queue.taken.add(9);
    await after.check();
    expect(queue.said, contains('/9 {back: true}'));
    after.dispose();
  });

  test('waits while you use Gigapixel yourself, and does nothing when turned off', () async {
    queue.waiting.add(1);
    final w = worker();
    when = UpscaleWhen.off;
    await w.check();
    expect(queue.asked, 0);
    when = UpscaleWhen.always;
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
    expect(queue.results, {1: 'largeIEND'}, reason: 'the result does not wait');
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
    expect(gigapixel.sent, isEmpty, reason: 'not again right away');
    time = time.add(const Duration(minutes: 6));
    await w.check();
    expect(w.problem, isEmpty);
    expect(gigapixel.sent, hasLength(2));
    w.dispose();
  });

  test('writes a scale in hundredths, or takes the next smaller button', () async {
    queue
      ..waiting.add(1)
      ..factor = 4.94;
    final w = worker();
    await w.check();
    expect(gigapixel.list.single.scale.single, '4.94x');
    expect(gigapixel.sent, hasLength(1));
    expect(queue.said.last, contains('4.94x'), reason: 'the scale is said in Foto Scale');
    gigapixel.shy = true;
    queue
      ..waiting.add(3)
      ..factor = 3.62;
    await w.check();
    expect(gigapixel.list.last.scale.single, '3.62x');
    expect(gigapixel.raised, isFalse, reason: 'down again');
    gigapixel.writable = false;
    queue
      ..waiting.add(2)
      ..factor = 2.62;
    await w.check();
    expect(gigapixel.list.last.scale.single, '2.00x');
    expect(gigapixel.sent, hasLength(3));
    expect(queue.said.last, contains('2.00x'));
    w.dispose();
  });

  test('says when Gigapixel is a plug-in, and that nothing was sent', () async {
    queue.waiting.addAll([1, 2]);
    gigapixel.plugIn = true;
    final w = worker();
    await w.check();
    expect(w.problem, contains('plug-in'));
    expect(w.isResting, isTrue);
    expect(queue.waiting.toSet(), {1, 2}, reason: 'none has failed');
    gigapixel.plugIn = false;
    await w.process();
    await w.check();
    expect(gigapixel.sent, hasLength(2));
    w.dispose();
  });

  test('one that was never sent goes back at once', () async {
    queue.taken.add(1);
    Directory('${folder.path}${Platform.pathSeparator}1').createSync(recursive: true);
    final w = worker();
    await w.check();
    expect(gigapixel.sent, hasLength(1));
    w.dispose();
  });

  test('one that was sent is not sent again, also after a restart', () async {
    queue.waiting.add(1);
    final w = worker();
    await w.check();
    expect(gigapixel.sent, hasLength(1));
    expect(queue.said.last, contains('Cloud render'), reason: 'taken before there is a file');
    w.dispose();
    final again = worker();
    await again.check();
    await again.check();
    expect(gigapixel.cloud, 1);
    expect(queue.taken, [1]);
    await gigapixel.finish('harrbor-1.jpg');
    await again.check();
    expect(queue.results.keys, [1]);
    again.dispose();
  });

  test('says when Gigapixel did not take one', () async {
    queue.waiting.add(1);
    gigapixel.broke = true;
    final w = worker();
    await w.check();
    expect(queue.said.single, contains('did not send'));
    w.dispose();
  });

  test('without Cloud render one picture fails, and then it rests', () async {
    queue.waiting.addAll([1, 2, 3]);
    gigapixel.signedIn = false;
    final w = worker();
    await w.check();
    expect(queue.said.first, contains('does not offer Cloud render for this picture'));
    expect(w.problem, contains('Is it signed in?'));
    expect(queue.waiting.toSet(), {2, 3});
    final said = queue.said.length;
    await w.check();
    expect(queue.said, hasLength(said));
    // Your word counts at once.
    gigapixel.signedIn = true;
    await w.process();
    await w.check();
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
    time = time.add(const Duration(hours: 4));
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
    expect(queue.said, [contains('cannot find Topaz Gigapixel')], reason: 'said once');
    gigapixel.installed = true;
    await w.check();
    expect(queue.said[1], ' {problem: }', reason: 'found, so the message goes');
    w.dispose();
  });
}
