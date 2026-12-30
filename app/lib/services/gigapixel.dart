import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';

/// One thing in Gigapixel's window, as Windows describes it to screen readers.
class GigapixelPart {
  const GigapixelPart(this.index, this.kind, this.name, this.on, this.place);

  /// Its number in the look it came from, to press it by.
  final int index;

  /// `button`, `text`, `field`, `window` or `other`.
  final String kind;
  final String name;
  final bool on;
  final Rect place;
}

/// Topaz Gigapixel on this PC, see `gigapixel.cpp`.
class Gigapixel {
  const Gigapixel();

  static const MethodChannel _channel =
      MethodChannel('com.harrbor.harrbor_app/gigapixel');

  Future<T?> _ask<T>(String method, [Object? argument]) async {
    try {
      return await _channel.invokeMethod<T>(method, argument);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<bool> isInstalled() async =>
      (await _ask<String>('program') ?? '').isNotEmpty;

  /// You are using it right now.
  Future<bool> inFront() async => await _ask<bool>('inFront') ?? false;

  /// Everything in its windows. Works while it is minimised.
  Future<List<GigapixelPart>> look() async => [
        for (final (i, p) in (await _ask<List<Object?>>('look') ?? const [])
            .cast<List<Object?>>()
            .indexed)
          GigapixelPart(
            i,
            '${p[0]}',
            '${p[1]}',
            p[2] == true,
            Rect.fromLTRB(
              (p[3]! as int).toDouble(),
              (p[4]! as int).toDouble(),
              (p[5]! as int).toDouble(),
              (p[6]! as int).toDouble(),
            ),
          ),
      ];

  Future<bool> press(GigapixelPart part) async =>
      await _ask<bool>('press', part.index) ?? false;

  /// Replaces what is in a field, and confirms it with Enter.
  Future<bool> write(GigapixelPart field, String text) async =>
      await _ask<bool>('write', [field.index, text]) ?? false;

  /// Holds the mouse over a part, for buttons that only show then. Your own
  /// mouse stays where it is.
  Future<bool> hover(GigapixelPart part) async =>
      await _ask<bool>('hover', part.index) ?? false;

  /// Lets a minimised window give everything its place, unseen. False when it was
  /// not minimised, and so has done that already.
  Future<bool> arrange() async => await _ask<bool>('arrange') ?? false;

  /// A different text for every time it was started, empty while it is closed.
  Future<String> run() async => await _ask<String>('run') ?? '';

  /// Seconds since you last touched the mouse or keyboard.
  Future<int> idle() async => await _ask<int>('idle') ?? 0;

  /// Adds a picture to the open Gigapixel, or starts it.
  Future<bool> open(File file) async =>
      await _ask<bool>('open', file.path) ?? false;
}

/// Gigapixel did not do what was expected. Said to Foto Scale as it is.
class GigapixelProblem implements Exception {
  const GigapixelProblem(this.message, {this.forAll = false});

  final String message;

  /// It would happen with every picture, so the others wait too.
  final bool forAll;

  @override
  String toString() => message;
}

/// Finds things by name and by where they are.
extension GigapixelLook on List<GigapixelPart> {
  GigapixelPart? text(String name) =>
      where((p) => p.kind == 'text' && p.name == name).firstOrNull;

  /// The button with this name, or the one this text is written on.
  GigapixelPart? button(String name) {
    final named = where((p) => p.kind == 'button' && p.name == name).firstOrNull;
    if (named != null) return named;
    final label = text(name);
    if (label == null) return null;
    return where(
      (p) => p.kind == 'button' && p.place.contains(label.place.center),
    ).firstOrNull;
  }

  /// Whether its buttons have their places. A picture that is opened while the
  /// window is minimised can leave Cloud render on the same spot as Export.
  bool get isArranged {
    final export = where((p) => p.kind == 'button' && p.name.startsWith('Export ')).firstOrNull;
    return export == null ||
        !any((p) => p.kind == 'button' && p.index != export.index && p.place.topLeft == export.place.topLeft);
  }

  /// "Are you sure you want to close this image?", a window of its own.
  GigapixelPart? get closeQuestion =>
      where((p) => p.kind == 'text' && p.name.startsWith('Are you sure you want to close')).firstOrNull;

  /// The button below a question, not the one in its title bar.
  GigapixelPart? answer(GigapixelPart question, String name) => where(
        (p) => p.kind == 'button' && p.name == name && p.place.top > question.place.bottom,
      ).firstOrNull;

  /// How many pictures are on their way through the cloud: the number beside
  /// "Cloud queue", which is only there when there are any.
  int get inCloud {
    final queue = text('Cloud queue')?.place;
    if (queue == null || queue.isEmpty) return 0;
    for (final p in this) {
      if (p.kind != 'text' || (p.place.center.dy - queue.center.dy).abs() > queue.height) continue;
      if (p.place.left > queue.right + 100 || p.place.right < queue.left - 100) continue;
      if (int.tryParse(p.name) case final count?) return count;
    }
    return 0;
  }

  /// The field in the same line as this text, right of it.
  GigapixelPart? field(String name) {
    final label = text(name)?.place;
    if (label == null) return null;
    final line = where((p) =>
        p.kind == 'field' &&
        p.place.top <= label.center.dy &&
        p.place.bottom >= label.center.dy &&
        p.place.right > label.right).toList()
      ..sort((a, b) => a.place.left.compareTo(b.place.left));
    return line.firstOrNull;
  }

  /// Everything in the line of the picture list that [file] is on, left to
  /// right. The box around the last line has no size in Gigapixel, so only the
  /// height counts. The panel beside the list, with buttons at the same height,
  /// starts where its Export button does.
  List<GigapixelPart> row(String file) {
    final name = text(file)?.place;
    final panel = where((p) => p.kind == 'button' && p.name.startsWith('Export '))
        .firstOrNull
        ?.place
        .left;
    if (name == null || name.isEmpty || panel == null) return const [];
    return where((p) =>
            (p.kind == 'text' || p.kind == 'button') &&
            p.place.left > name.left &&
            p.place.right <= panel &&
            (p.place.center.dy - name.center.dy).abs() < name.height)
        .toList()
      ..sort((a, b) => a.place.left.compareTo(b.place.left));
  }
}

/// What Harrbor asks before it goes on with pictures for Gigapixel.
class UpscaleQuestion {
  const UpscaleQuestion({required this.waiting, this.lost = 0, this.interrupted = false});

  /// Still to be queued.
  final int waiting;

  /// Were in Gigapixel's queue when it, or the PC, was closed.
  final int lost;

  /// The queueing itself was cut off.
  final bool interrupted;

  static String _pictures(int n) => n == 1 ? '1 picture' : '$n pictures';

  String get title => switch ((lost, waiting)) {
        (> 0, 0) => '${_pictures(lost)} in Gigapixel did not finish',
        (> 0, _) => '${_pictures(lost + waiting)} for Gigapixel did not finish',
        _ when interrupted => '${_pictures(waiting)} still to be queued',
        _ => '${_pictures(waiting)} ${waiting == 1 ? 'waits' : 'wait'} for Gigapixel',
      };

  String get message => switch ((lost, waiting)) {
        (> 0, 0) => "Gigapixel closed while ${lost == 1 ? 'it was' : 'they were'} in its queue.",
        (> 0, _) => "Gigapixel closed with $lost in its queue and $waiting still to be queued.",
        _ when interrupted => 'Harrbor closed while they were being queued.',
        _ => 'Gigapixel upscales them in the background.',
      };

  String get action => lost > 0
      ? 'Open Gigapixel'
      : interrupted
          ? 'Resume'
          : 'Upscale';
}

/// When pictures go to Gigapixel.
enum UpscaleWhen {
  ask('Ask first'),
  always('By itself'),
  off('Off');

  const UpscaleWhen(this.label);

  final String label;

  static UpscaleWhen of(String name) => values.asNameMap()[name] ?? ask;
}

/// Lets Gigapixel upscale what waits in Foto Scale, in the background.
///
/// With [UpscaleWhen.ask] it asks once, see [UpscaleQuestion], and starts when
/// you call [process]. That counts until the queue is empty.
///
/// All of them go into Gigapixel's own queue one after another, in the order of
/// Foto Scale. Each picture gets a folder of its own. Gigapixel puts the result
/// beside it once it has come from Topaz's computers. The folder is deleted when
/// Foto Scale says that the result is in Immich, not before.
///
/// When Gigapixel closes, what it had not finished is lost. Those pictures wait
/// for your word again, and are then sent once more.
class UpscaleWorker extends ChangeNotifier {
  UpscaleWorker({
    required this.client,
    required this.folder,
    this.gigapixel = const Gigapixel(),
    this.when = _always,
    this.onAsk,
    this.onDone,
    this.every = const Duration(seconds: 20),
    this.whileBusy = const Duration(seconds: 4),
    this.pause = const Duration(milliseconds: 500),
    this.now = DateTime.now,
  });

  static UpscaleWhen _always() => UpscaleWhen.always;

  final HarrborApiClient? Function() client;
  final Directory folder;
  final Gigapixel gigapixel;
  final UpscaleWhen Function() when;

  /// Pictures wait for your word. Called again only when there are more.
  final void Function(UpscaleQuestion question)? onAsk;

  /// All of them are in Immich.
  final void Function(int count)? onDone;
  final Duration every;
  final Duration whileBusy;

  /// Between two looks at Gigapixel.
  final Duration pause;
  final DateTime Function() now;

  /// Sent in one turn. In between, results are brought back.
  static const int most = 5;

  /// Without any result.
  static const Duration _patience = Duration(hours: 2);

  /// Gigapixel works on two at once, in order. One that this many later ones
  /// have passed does not come any more.
  static const int _passed = 6;

  /// What one look counts for. The same as [pause], except in tests.
  static const Duration _look = Duration(milliseconds: 500);

  /// Sent to Gigapixel, by job, and since when.
  final Map<int, DateTime> _rendering = {};

  /// How many that were sent later are back already.
  final Map<int, int> _passedBy = {};
  DateTime? _lastResult;

  /// Sent to a Gigapixel that has been closed since.
  final Set<int> _lost = {};

  /// Removed in Foto Scale while Gigapixel has them.
  final Set<int> _unwanted = {};

  /// Pictures still in Gigapixel's list that can go.
  final Set<String> _toRemove = {};

  int get rendering => _rendering.length;

  /// Waiting in Foto Scale.
  int get waiting => _waiting;
  int _waiting = 0;
  int _toldAbout = 0;
  int _finished = 0;

  /// What to ask you now. Null when there is nothing to ask.
  UpscaleQuestion? get question {
    if (_lost.isEmpty && (_waiting == 0 || isApproved)) return null;
    return UpscaleQuestion(waiting: _waiting, lost: _lost.length, interrupted: _interrupted);
  }

  /// Exists while a queue is being worked on, also when Harrbor closes.
  File get _going => File('${folder.path}${_slash}going');
  bool _interrupted = false;

  bool get isApproved => when() == UpscaleWhen.always || _approved;
  bool _approved = false;
  bool _resume = false;

  /// Your word to start with what waits.
  Future<void> process() async {
    _approved = true;
    _resume = true;
    _restUntil = null;
    notifyListeners();
    while (_busy && !_ended) {
      await Future<void>.delayed(pause);
    }
    _plan(Duration.zero);
  }

  /// After a problem with Gigapixel itself: not the same again right away.
  static const Duration _rest = Duration(minutes: 5);
  DateTime? _restUntil;

  /// It stopped at a problem with Gigapixel and tries again later.
  bool get isResting => _restUntil?.isAfter(now()) ?? false;

  String get problem => _problem;
  String _problem = '';

  Timer? _timer;
  bool _busy = false;
  bool _ended = false;

  void start() => _plan(Duration.zero);

  void _plan(Duration wait) {
    if (_ended) return;
    _timer?.cancel();
    _timer = Timer(wait, () async {
      await check();
      _plan(_rendering.isEmpty && !_handing ? every : whileBusy);
    });
  }

  @override
  void dispose() {
    _ended = true;
    _timer?.cancel();
    super.dispose();
  }

  String get _slash => Platform.pathSeparator;
  Directory _place(int job) => Directory('${folder.path}$_slash$job');
  static String _name(int job, String type) => 'harrbor-$job.$type';

  Future<void> check() async {
    final api = client();
    if (_busy || api == null || when() == UpscaleWhen.off) return;
    _busy = true;
    try {
      final state = await api.upscale('GET', '');
      final taken = [
        for (final j in (state['taken'] as List? ?? const []).whereType<Map>())
          Map<String, dynamic>.from(j),
      ];
      _waiting = (state['waiting'] as num? ?? 0).toInt();
      // From before Harrbor was started again.
      if (_problem.isEmpty && '${state['problem'] ?? ''}'.isNotEmpty) {
        await api.upscale('POST', '', body: {'problem': ''});
      }
      final run = await gigapixel.run();
      await _clear(api, {for (final j in taken) (j['id'] as num).toInt()}, run);
      if (_waiting == 0 && taken.isEmpty) {
        _rendering.clear();
        _lost.clear();
        _toldAbout = 0;
        if (!_handing) {
          _approved = _interrupted = false;
          if (await _going.exists()) await _going.delete();
          if (_finished > 0) onDone?.call(_finished);
          _finished = 0;
        }
        // You were using Gigapixel when the last one was done.
        return await _tidyList();
      }
      if (!await gigapixel.isInstalled()) {
        return await _say(api, _missing);
      }
      if (_problem == _missing) await _say(api, '');
      final resume = _resume;
      _resume = false;
      _lost.clear();
      for (final job in taken) {
        await _follow(api, job, run, again: resume || when() == UpscaleWhen.always);
      }
      _rendering.removeWhere((id, _) => !taken.any((j) => j['id'] == id));
      await _tidyList();
      // Closed in the middle: not opened again without your word.
      if (_lost.isNotEmpty) _approved = false;
      if (!isApproved || _lost.isNotEmpty) {
        _interrupted = _interrupted || await _going.exists();
        final count = _waiting + _lost.length;
        if (count > _toldAbout) onAsk?.call(question!);
        _toldAbout = count;
        return;
      }
      _interrupted = false;
      _toldAbout = 0;
      if (!await _going.exists()) await _going.create(recursive: true);
      if (isResting) return;
      // Opening one would change the picture you are looking at.
      for (var i = 0; i < most && !_ended && !await gigapixel.inFront(); i++) {
        final next = (await api.upscale('POST', '/next'))['job'];
        if (next is! Map) break;
        _waiting = _waiting > 0 ? _waiting - 1 : 0;
        await _begin(api, Map<String, dynamic>.from(next));
        if (_problem.isNotEmpty) break;
      }
    } on Exception {
      // No connection, or no Foto Scale. The next turn tries again.
    } finally {
      _busy = false;
      if (!_ended) notifyListeners();
    }
  }

  static const _missing =
      'Harrbor cannot find Topaz Gigapixel on this PC. Open Gigapixel once, then it knows the place.';

  Future<void> _say(HarrborApiClient api, String problem) async {
    if (problem == _problem) return;
    _problem = problem;
    await api.upscale('POST', '', body: {'problem': problem});
  }

  /// One that was sent before: brings the result back when it is there. One that
  /// went down with an earlier [run] is sent [again], or waits for your word.
  Future<void> _follow(HarrborApiClient api, Map<String, dynamic> job, String run, {required bool again}) async {
    final id = (job['id'] as num).toInt();
    final place = _place(id);
    final result = await _result(place);
    if (result == null) {
      // Harrbor may have been started again since. Without the note it was never
      // sent.
      final note = _note(place);
      if (!await note.exists()) return _giveUp(api, id, 'back', true);
      if (await note.readAsString() != run) {
        if (again) return _giveUp(api, id, 'back', true);
        _rendering.remove(id);
        _lost.add(id);
        return;
      }
      final since = _rendering[id] ??= await note.lastModified();
      final last = _lastResult;
      final still = now().difference(last != null && last.isAfter(since) ? last : since);
      if (still > _patience || (_passedBy[id] ?? 0) >= _passed) {
        await _giveUp(api, id, 'failed', 'Gigapixel did not bring this picture back.');
      }
      return;
    }
    final size = await result.length();
    if (size == 0) {
      _rendering.putIfAbsent(id, now);
      if (now().difference(_rendering[id]!) > _patience) {
        await _giveUp(api, id, 'failed', 'Gigapixel did not bring this picture back.');
      }
      return;
    }
    // Still being written? A large one comes slowly, with breaks.
    await Future<void>.delayed(pause);
    if (await result.length() != size || !await _isWhole(result, size)) return;
    try {
      await api.upscaleResult(id, result);
    } on HttpException catch (err) {
      if (!err.message.startsWith('HTTP 4')) rethrow;
      return _giveUp(api, id, 'failed', 'The result was not the expected picture.');
    }
    // Its folder stays until it is in Immich, see [_clear].
    final sent = _rendering.remove(id);
    _passedBy.remove(id);
    _lastResult = now();
    if (sent != null) {
      for (final MapEntry(:key, :value) in _rendering.entries) {
        if (value.isBefore(sent) || (value == sent && key < id)) _passedBy[key] = (_passedBy[key] ?? 0) + 1;
      }
    }
    _handing = true;
    _toRemove.addAll(await _originals(_place(id)));
  }

  /// Written once Gigapixel has taken the picture, with the run it was.
  File _note(Directory place) => File('${place.path}${_slash}sent');

  /// Whether a PNG or JPEG has its end.
  static Future<bool> _isWhole(File file, int size) async {
    final end = await file.openRead(size > 16 ? size - 16 : 0).fold<List<int>>([], (all, b) => all..addAll(b));
    final name = file.path.toLowerCase();
    if (name.endsWith('.png')) return String.fromCharCodes(end).contains('IEND');
    if (name.endsWith('.jpg') || name.endsWith('.jpeg')) {
      return end.length > 1 && end[end.length - 2] == 0xFF && end.last == 0xD9;
    }
    return true;
  }

  /// Results that Foto Scale has but Immich does not have yet.
  bool _handing = false;

  /// Deletes the folders of pictures that are in Immich, and anything left over
  /// from before.
  Future<void> _clear(HarrborApiClient api, Set<int> taken, String run) async {
    _handing = false;
    if (!await folder.exists()) return;
    final here = <int>{};
    await for (final f in folder.list()) {
      final id = int.tryParse(f.path.split(_slash).last);
      if (id != null && !taken.contains(id)) here.add(id);
    }
    if (here.isEmpty) return;
    final states = await api.pictureNews(here);
    for (final id in here) {
      switch (states[id]) {
        case 'finished':
          if (await _forget(id)) _finished++;
        case 'waiting':
          await _forget(id);
        // Removed there.
        case 'gone':
          await _drop(id, run);
        case 'failed':
          break; // Kept: you can try again in Foto Scale.
        default:
          _handing = true;
      }
    }
  }

  /// Not wanted any more. As long as Gigapixel may still write its result, the
  /// folder stays, or that render would never end.
  Future<void> _drop(int id, String run) async {
    final note = _note(_place(id));
    final result = await _result(_place(id));
    final comes = await note.exists() &&
        run.isNotEmpty &&
        await note.readAsString() == run &&
        (result == null || !await _isWhole(result, await result.length())) &&
        now().difference(await note.lastModified()) < const Duration(days: 1);
    if (!comes) {
      _unwanted.remove(id);
      await _forget(id);
      return;
    }
    _handing = true;
    if (_unwanted.add(id) && !await gigapixel.inFront() && await _cancel(id)) {
      _unwanted.remove(id);
      await _forget(id);
    }
  }

  /// Takes a picture out of Gigapixel's cloud queue. False when that did not
  /// work: then its result is thrown away once it is there.
  Future<bool> _cancel(int id) async {
    GigapixelPart? entry(List<GigapixelPart> all) => all
        .where((p) => p.kind == 'text' && p.name.startsWith('harrbor-$id-cloud') && !p.place.isEmpty)
        .firstOrNull;
    final open = (await gigapixel.look()).text(_queue);
    if (open == null || !await gigapixel.press(open)) return false;
    try {
      await gigapixel.arrange();
      final there = await _until(const Duration(seconds: 3), entry);
      if (there == null || !await gigapixel.hover(there)) return false;
      final all = await gigapixel.look();
      final line = entry(all);
      if (line == null) return false;
      // Only one that is not finished has a cross, and only under the mouse. It
      // is left of the button with the dots.
      final buttons = all
          .where((p) =>
              p.kind == 'button' &&
              p.name.isEmpty &&
              p.place.left > line.place.right &&
              (p.place.center.dy - line.place.center.dy).abs() < 40)
          .toList()
        ..sort((a, b) => a.place.left.compareTo(b.place.left));
      final works = all.any((p) =>
          p.kind == 'text' && p.name.endsWith('%') && (p.place.center.dy - line.place.center.dy).abs() < 40);
      if (buttons.length != 2 || !works || !await gigapixel.press(buttons.first)) return false;
      return await _until(const Duration(seconds: 5), (all) => entry(all) == null ? true : null) ?? false;
    } finally {
      await _makeWay();
    }
  }

  static const _queue = 'Cloud queue';

  /// Closes what lies over Gigapixel's window: the cloud queue, and a question
  /// about closing a picture.
  Future<void> _makeWay() async {
    final all = await gigapixel.look();
    if (all.closeQuestion case final box?) {
      if (all.answer(box, 'Cancel') case final no?) await gigapixel.press(no);
    }
    final title = all
        .where((p) => p.kind == 'text' && p.name.startsWith('Cloud render queue') && !p.place.isEmpty)
        .firstOrNull
        ?.place;
    if (title == null) return;
    final cross = all
        .where((p) =>
            p.kind == 'button' &&
            p.place.left > title.right &&
            (p.place.center.dy - title.center.dy).abs() < title.height)
        .toList()
      ..sort((a, b) => a.place.left.compareTo(b.place.left));
    if (cross.isNotEmpty) await gigapixel.press(cross.last);
  }

  Future<List<String>> _originals(Directory place) async => [
        if (await place.exists())
          await for (final f in place.list())
            if (f.path.split(_slash).last case final name
                when name.startsWith('harrbor-') && !name.contains('-cloud-'))
              name,
      ];

  /// What Gigapixel wrote beside the picture.
  Future<File?> _result(Directory place) async {
    if (!await place.exists()) return null;
    await for (final f in place.list()) {
      final name = f.path.split(_slash).last;
      if (f is File && name.startsWith('harrbor-') && name.contains('-cloud-')) {
        return f;
      }
    }
    return null;
  }

  Future<void> _giveUp(HarrborApiClient api, int id, String how, Object why) async {
    await _forget(id);
    await api.upscale('POST', '/$id', body: {how: why});
  }

  /// Deletes a picture's folder. False when Gigapixel still has it open; the
  /// next turn tries again.
  Future<bool> _forget(int id) async {
    _rendering.remove(id);
    _passedBy.remove(id);
    final place = _place(id);
    try {
      _toRemove.addAll(await _originals(place));
      if (await place.exists()) await place.delete(recursive: true);
      return true;
    } on FileSystemException {
      return false;
    }
  }

  Future<void> _begin(HarrborApiClient api, Map<String, dynamic> job) async {
    final id = (job['id'] as num).toInt();
    final place = _place(id);
    try {
      if (await place.exists()) await place.delete(recursive: true);
      await place.create(recursive: true);
      final file = File('${place.path}$_slash${_name(id, '${job['fmt']}')}');
      await api.upscalePicture(id, file);
      final scale = (job['factor'] as num).toDouble();
      await _render(file, factor: scale, model: '${job['model']}');
      _rendering[id] = now();
      final note = _note(place);
      await note.writeAsString(await gigapixel.run());
      await note.setLastModified(now());
      await _say(api, '');
      await api.upscale('POST', '/$id', body: {'note': 'Cloud render, ${scale.toStringAsFixed(2)}x'});
    } on GigapixelProblem catch (err) {
      if (err.forAll) {
        await _giveUp(api, id, 'back', true);
        await _say(api, err.message);
        _restUntil = now().add(_rest);
      } else {
        await _giveUp(api, id, 'failed', err.message);
      }
    } on Exception {
      await _giveUp(api, id, 'back', true);
      rethrow;
    }
  }

  /// Looks at Gigapixel until [seen] finds what it is waiting for.
  Future<T?> _until<T extends Object>(
    Duration patience,
    T? Function(List<GigapixelPart> all) seen,
  ) async {
    for (var left = patience; !_ended; left -= _look) {
      final found = seen(await gigapixel.look());
      if (found != null) return found;
      if (left <= Duration.zero) return null;
      await Future<void>.delayed(pause);
    }
    return null;
  }

  static const _cloud = 'Cloud render';
  int _notOffered = 0;

  /// Sets the scale of the picture that is open: with a button if there is one
  /// for it, otherwise in the field, in hundredths. Never another one: a
  /// smaller picture would cost the same.
  Future<bool> _scale(String name, double factor) async {
    Future<bool> has(double scale, Duration patience) async {
      final text = '${scale.toStringAsFixed(2)}x';
      return await _until(patience, (all) => all.row(name).any((p) => p.name == text) ? true : null) ?? false;
    }

    Future<bool> press(int by) async {
      if (await has(by.toDouble(), Duration.zero)) return true;
      final button = (await gigapixel.look()).button('${by}x');
      return button != null &&
          await gigapixel.press(button) &&
          await has(by.toDouble(), const Duration(seconds: 15));
    }

    if (await has(factor, Duration.zero)) return true;
    if (factor == factor.roundToDouble() && await press(factor.round())) return true;
    Future<bool> write() async {
      final field = (await gigapixel.look()).field('Scale factor');
      return field != null &&
          await gigapixel.write(field, factor.toStringAsFixed(2)) &&
          await has(factor, const Duration(seconds: 5));
    }

    for (var i = 0; i < 4; i++) {
      if (i == 2) await gigapixel.arrange();
      if (await write()) return true;
    }
    return false;
  }

  Future<void> _render(File file, {required double factor, required String model}) async {
    final name = file.path.split(_slash).last;
    await _makeWay();
    if (!await gigapixel.open(file)) {
      throw const GigapixelProblem('Gigapixel did not start.', forAll: true);
    }
    // The first start of Gigapixel takes a while.
    if (await _until(const Duration(seconds: 90), (all) => all.text(name)) == null) {
      throw GigapixelProblem('Gigapixel did not open this picture (${name.split('.').last}).');
    }
    // It keeps what you chose last, also for new pictures.
    final wanted = model.replaceFirst('Wonder ', 'Wonder v');
    bool? isRight(List<GigapixelPart> all) =>
        all.row(name).any((p) => p.name == wanted) ? true : null;
    bool isPlaced(List<GigapixelPart> all) => all.isArranged && all.row(name).isNotEmpty;
    for (var i = 0; i < 3; i++) {
      if (await _until(const Duration(seconds: 3), (all) => isPlaced(all) ? true : null) != null) break;
      await gigapixel.arrange();
    }
    // Anything pressed now could be the button below it.
    if (!isPlaced(await gigapixel.look())) {
      throw const GigapixelProblem('Gigapixel did not arrange its window. Open it once, then try again.', forAll: true);
    }
    final right = await _until(const Duration(seconds: 15), isRight);
    if (right == null) {
      throw GigapixelProblem(
        'Choose $model for one picture in Gigapixel. It then uses it for all.',
        forAll: true,
      );
    }
    // Only one that takes it for a plug-in has this instead of Cloud render.
    if ((await gigapixel.look()).any((p) => p.name.startsWith('Export to '))) {
      throw const GigapixelProblem(
        'Gigapixel opened as a plug-in, without Cloud render. Close it, then try again.',
        forAll: true,
      );
    }
    if (!await _scale(name, factor)) {
      throw GigapixelProblem('Gigapixel did not take the scale $factor for this picture.');
    }
    final send = await _until(const Duration(seconds: 60), (all) {
      final b = all.button(_cloud);
      return b != null && b.on ? b : null;
    });
    if (send == null) {
      // Once can be the picture. Twice in a row is Gigapixel.
      _notOffered++;
      throw GigapixelProblem(
        'Gigapixel does not offer Cloud render${_notOffered > 1 ? '. Is it signed in?' : ' for this picture.'}',
        forAll: _notOffered > 1,
      );
    }
    _notOffered = 0;
    final before = {
      for (final p in await gigapixel.look())
        if (p.kind == 'button') p.name,
    };
    // Looked again, so the button is pressed as it is now.
    final last = await gigapixel.look();
    var inCloud = last.inCloud;
    final button = last.isArranged ? last.button(_cloud) : null;
    if (button == null || !await gigapixel.press(button)) {
      throw const GigapixelProblem('Cloud render could not be pressed.', forAll: true);
    }
    // Gigapixel counts what it has taken. The file comes minutes later.
    for (var left = const Duration(seconds: 60); left > Duration.zero; left -= _look) {
      await Future<void>.delayed(pause);
      if (await _result(file.parent) != null) return;
      final all = await gigapixel.look();
      if (all.inCloud > inCloud) return;
      inCloud = all.inCloud;
      // Gigapixel can ask first. Only what was not there before is an answer.
      for (final yes in const ['Continue', 'Confirm', 'Render', 'Start', 'Yes', 'OK']) {
        final answer = before.contains(yes) ? null : all.button(yes);
        if (answer != null && answer.on) {
          before.add(yes);
          await gigapixel.press(answer);
        }
      }
    }
    throw const GigapixelProblem('Gigapixel did not send this picture to Cloud render.');
  }

  /// Takes finished pictures out of Gigapixel's list, only Harrbor's own.
  /// Gigapixel asks about each in a window of its own, so this waits until all is
  /// done and you are not at the PC.
  Future<void> _tidyList() async {
    if (_toRemove.isEmpty || _rendering.isNotEmpty || _lost.isNotEmpty) return;
    if (await gigapixel.inFront() || await gigapixel.idle() < 60) return;
    // The list only knows the lines in view; others move up as these go.
    for (var some = true; some && !_ended && _toRemove.isNotEmpty;) {
      some = false;
      for (final name in _toRemove.toList()) {
        if (await gigapixel.idle() < 5) return;
        final bin = (await gigapixel.look()).row(name).where((p) => p.kind == 'button').lastOrNull;
        if (bin == null || !await gigapixel.press(bin)) continue;
        _toRemove.remove(name);
        some = true;
        final yes = await _until(const Duration(seconds: 1), (all) {
          final box = all.closeQuestion;
          return box == null ? null : all.answer(box, 'Close');
        });
        if (yes != null) await gigapixel.press(yes);
      }
    }
    _toRemove.clear();
  }
}

/// Where pictures for Gigapixel wait. Null when this is not a PC.
Directory? gigapixelFolder() {
  final local = Platform.environment['LOCALAPPDATA'];
  if (!Platform.isWindows || local == null || local.isEmpty) return null;
  return Directory('$local\\Harrbor\\gigapixel');
}
