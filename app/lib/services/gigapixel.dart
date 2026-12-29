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

  /// Its minimised window, up behind all others or down again.
  Future<bool> behind(bool up) async => await _ask<bool>('behind', up) ?? false;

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
/// With [UpscaleWhen.ask] it says once that pictures wait, and starts when you
/// call [process]. That counts until the queue is empty.
///
/// Each picture gets a folder of its own. Gigapixel puts the result beside it,
/// empty at first and whole once it has come from Topaz's computers. Gigapixel
/// itself decides how many are worked on at once. The folder is deleted when
/// Foto Scale says that the result is in Immich, not before.
class UpscaleWorker extends ChangeNotifier {
  UpscaleWorker({
    required this.client,
    required this.folder,
    this.gigapixel = const Gigapixel(),
    this.when = _always,
    this.onWaiting,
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
  final void Function(int count)? onWaiting;

  /// All of them are in Immich.
  final void Function(int count)? onDone;
  final Duration every;
  final Duration whileBusy;

  /// Between two looks at Gigapixel.
  final Duration pause;
  final DateTime Function() now;

  /// More wait in Foto Scale, so a break in the middle loses little, and the
  /// connection stays usable: each is some 50 MB up and 100 MB down.
  static const int most = 4;
  static const Duration _patience = Duration(hours: 3);

  /// What one look counts for. The same as [pause], except in tests.
  static const Duration _look = Duration(milliseconds: 500);

  /// Sent to Gigapixel, by job, and since when.
  final Map<int, DateTime> _rendering = {};

  /// Pictures still in Gigapixel's list that can go.
  final Set<String> _toRemove = {};

  int get rendering => _rendering.length;

  /// Waiting in Foto Scale.
  int get waiting => _waiting;
  int _waiting = 0;
  int _toldAbout = 0;
  int _finished = 0;

  bool get isApproved => when() == UpscaleWhen.always || _approved;
  bool _approved = false;

  /// Your word to start with what waits.
  Future<void> process() async {
    _approved = true;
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
      await _clear(api, {for (final j in taken) (j['id'] as num).toInt()});
      if (_waiting == 0 && taken.isEmpty) {
        _rendering.clear();
        _toldAbout = 0;
        if (!_handing) {
          _approved = false;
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
      for (final job in taken) {
        await _follow(api, job);
      }
      _rendering.removeWhere((id, _) => !taken.any((j) => j['id'] == id));
      await _tidyList();
      if (!isApproved) {
        if (_waiting > _toldAbout) onWaiting?.call(_waiting);
        _toldAbout = _waiting;
        return;
      }
      if (isResting) return;
      // Opening one would change the picture you are looking at.
      while (!_ended && _rendering.length < most && !await gigapixel.inFront()) {
        final next = (await api.upscale('POST', '/next'))['job'];
        if (next is! Map) break;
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

  /// One that was sent before: brings the result back when it is there.
  Future<void> _follow(HarrborApiClient api, Map<String, dynamic> job) async {
    final id = (job['id'] as num).toInt();
    final place = _place(id);
    final result = await _result(place);
    if (result == null) {
      // Harrbor was closed before it was sent, or it never came.
      // Harrbor may have been started again since. Without the note it was never
      // sent, with it it must not be sent, and paid, again.
      final note = _note(place);
      final since = _rendering[id] ?? (await note.exists() ? await note.lastModified() : null);
      if (since != null) _rendering[id] = since;
      if (since == null) {
        await _giveUp(api, id, 'back', true);
      } else if (now().difference(since) > _patience) {
        await _giveUp(api, id, 'failed', 'Cloud render did not finish.');
      }
      return;
    }
    final size = await result.length();
    if (size == 0) {
      _rendering.putIfAbsent(id, now);
      if (now().difference(_rendering[id]!) > _patience) {
        await _giveUp(api, id, 'failed', 'Cloud render did not finish.');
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
    _rendering.remove(id);
    _handing = true;
    _toRemove.addAll(await _originals(_place(id)));
  }

  /// Written once Gigapixel has taken the picture.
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
  Future<void> _clear(HarrborApiClient api, Set<int> taken) async {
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
        // Given back, or removed there.
        case 'waiting' || 'gone':
          await _forget(id);
        case 'failed':
          break; // Kept: you can try again in Foto Scale.
        default:
          _handing = true;
      }
    }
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
      final scale = await _render(
        file,
        factor: (job['factor'] as num).toDouble(),
        model: '${job['model']}',
      );
      _rendering[id] = now();
      await _note(place).writeAsString(scale.toStringAsFixed(2));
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
      await _tidyList();
    } on Exception {
      await _giveUp(api, id, 'back', true);
      rethrow;
    } finally {
      await gigapixel.behind(false);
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
  /// for it, otherwise in the field, in hundredths. If the field does not take
  /// it, the next smaller button does.
  ///
  /// Answers with the scale that it has then.
  Future<double?> _scale(String name, double factor) async {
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

    if (await has(factor, Duration.zero)) return factor;
    if (factor == factor.roundToDouble() && await press(factor.round())) return factor;
    Future<bool> write() async {
      final field = (await gigapixel.look()).field('Scale factor');
      return field != null &&
          await gigapixel.write(field, factor.toStringAsFixed(2)) &&
          await has(factor, const Duration(seconds: 8));
    }

    if (await write()) return factor;
    await gigapixel.behind(true);
    if (await write()) return factor;
    for (final by in const [6, 4, 2]) {
      if (by < factor && await press(by)) return by.toDouble();
    }
    return null;
  }

  Future<double> _render(File file, {required double factor, required String model}) async {
    final name = file.path.split(_slash).last;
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
    final scale = await _scale(name, factor);
    if (scale == null) {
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
    final button = last.button(_cloud);
    if (button == null || !await gigapixel.press(button)) {
      throw const GigapixelProblem('Cloud render could not be pressed.', forAll: true);
    }
    // Gigapixel counts what it has taken. The file comes minutes later.
    for (var left = const Duration(seconds: 60); left > Duration.zero; left -= _look) {
      await Future<void>.delayed(pause);
      if (await _result(file.parent) != null) return scale;
      final all = await gigapixel.look();
      if (all.inCloud > inCloud) return scale;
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
  Future<void> _tidyList() async {
    if (_toRemove.isEmpty || await gigapixel.inFront()) return;
    for (final name in _toRemove.toList()) {
      final bin = (await gigapixel.look()).row(name).where((p) => p.kind == 'button').lastOrNull;
      // Not in the list any more, or scrolled out of it.
      if (bin == null || await gigapixel.press(bin)) _toRemove.remove(name);
    }
  }
}

/// Where pictures for Gigapixel wait. Null when this is not a PC.
Directory? gigapixelFolder() {
  final local = Platform.environment['LOCALAPPDATA'];
  if (!Platform.isWindows || local == null || local.isEmpty) return null;
  return Directory('$local\\Harrbor\\gigapixel');
}
