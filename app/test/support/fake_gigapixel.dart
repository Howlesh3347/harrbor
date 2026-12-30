import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:harrbor_app/services/gigapixel.dart';

/// Gigapixel 1.5.2 as it describes itself to Windows (seen 27 and 30 Dec 2026).
class FakeGigapixel extends Gigapixel {
  FakeGigapixel();

  bool installed = true;
  bool front = false;
  bool signedIn = true;
  bool asks = false;

  /// Whether the scale factor field takes what is written into it.
  bool writable = true;
  String model = 'Wonder v4';

  /// Kinds of file it cannot open.
  Set<String> unknown = {};
  final List<({File file, List<String> scale})> list = [];
  final List<String> pressed = [];
  bool _asking = false;
  int _calculating = 0;

  String nameOf(File f) => f.path.split(Platform.pathSeparator).last;

  /// What Topaz's computers do in the end.
  Future<void> finish(String name, [String content = 'large']) async {
    final f = sent[name]!;
    await f.writeAsString('${content}IEND');
    cloud--;
  }

  final Map<String, File> sent = {};

  /// How often each was sent.
  final List<String> order = [];

  /// Closed and, once a picture is opened, started again: its queue is gone.
  int _run = 1;
  bool closed = false;
  void close() {
    closed = true;
    cloud = 0;
    list.clear();
    sent.clear();
  }

  @override
  Future<String> run() async => closed ? '' : '$_run';

  /// You are away from the PC.
  int away = 600;

  @override
  Future<int> idle() async => away;

  /// Opened a picture while it was minimised: its parts lie on each other.
  bool arranged = true;

  /// Whether that helps.
  bool canArrange = true;
  int arranges = 0;

  /// Minimised: a number that shows up beside Cloud queue has no place yet.
  bool minimised = false;
  bool _counted = false;

  /// Works out the time once more after it was ready.
  bool restless = false;

  /// "Cannot open file", over everything.
  bool missing = false;

  @override
  Future<bool> arrange() async {
    arranges++;
    if (canArrange) _counted = cloud > 0;
    return arranged = canArrange;
  }

  File? _closing;
  bool _queueOpen = false;

  /// How many are in the cloud, as it says beside "Cloud queue".
  int cloud = 0;

  /// It does not take what is sent.
  bool broke = false;

  @override
  Future<bool> isInstalled() async => installed;

  @override
  Future<bool> inFront() async => front;

  @override
  Future<bool> open(File file) async {
    if (closed) {
      closed = false;
      _run++;
    }
    // The question about the last one stays in the way.
    if (_closing != null || missing) return true;
    if (!unknown.contains(file.path.split('.').last)) {
      // It starts with the scale used last.
      list.add((file: file, scale: ['4.00x']));
      _calculating = 2;
    }
    return true;
  }

  final List<void Function()> _actions = [];

  @override
  Future<List<GigapixelPart>> look() async {
    _actions.clear();
    final parts = <GigapixelPart>[];
    void add(String kind, String name, Rect at, {bool on = true, void Function()? does}) {
      parts.add(GigapixelPart(parts.length, kind, name, on, at));
      _actions.add(does ?? () {});
    }

    void button(String label, Rect at, {bool named = true, bool on = true, void Function()? does}) {
      add('button', named ? label : '', at, on: on, does: () {
        pressed.add(label);
        does?.call();
      });
      add('text', label, at.deflate(10), on: on);
    }

    if (list.isEmpty && cloud == 0 && !missing) return parts;
    add('window', list.isEmpty ? '' : nameOf(list.last.file), const Rect.fromLTWH(0, 0, 2560, 1528));
    add('other', '', const Rect.fromLTWH(0, 0, 2560, 1528));
    for (final (i, f) in const [2, 4, 6].indexed) {
      button('${f}x', Rect.fromLTWH(2205.0 + 67 * i, 415, 64, 42), does: () {
        list.last.scale[0] = '$f.00x';
        _calculating = 2;
      });
    }
    add('text', 'Cloud queue', const Rect.fromLTWH(133, 1288, 109, 22), does: () => _queueOpen = true);
    if (cloud == 0) _counted = !minimised;
    if (cloud > 0) add('text', '$cloud', _counted ? const Rect.fromLTWH(262, 1288, 9, 22) : const Rect.fromLTWH(0, 1200, 9, 22));
    add('text', 'Scale factor', const Rect.fromLTWH(2148, 487, 90, 19));
    add('field', '', const Rect.fromLTWH(2244, 472, 268, 48));
    add('field', '', const Rect.fromLTWH(2169, 573, 108, 48));
    final busy = _calculating-- > 0;
    if (!busy && restless) {
      restless = false;
      _calculating = 4;
    }
    // Beside the list and as high as its first line: never to be mistaken.
    button(busy ? 'Calculating...' : 'Cloud render', Rect.fromLTWH(2112, arranged ? 1384 : 1456, 448, 72),
        named: false, on: !busy && signedIn && !plugIn, does: asks ? () => _asking = true : _send);
    button(plugIn ? 'Export to Harrbor' : 'Export 1 image', const Rect.fromLTWH(2112, 1456, 448, 72));
    for (final (i, item) in list.indexed) {
      final top = 1398.0 + 64 * i;
      // The last one tells no place for its box.
      add('other', '', i == list.length - 1 ? Rect.zero : Rect.fromLTWH(12, top, 2098, 60));
      add('text', nameOf(item.file), Rect.fromLTWH(135, top + 18, 745, 22));
      add('text', item.scale.first, Rect.fromLTWH(arranged ? 1111 : 135, top + 18, 48, 22));
      add('text', model, Rect.fromLTWH(arranged ? 1431 : 135, top + 18, 93, 22));
      button('bin ${nameOf(item.file)}', Rect.fromLTWH(2020, top + 9, 48, 42),
          named: false, does: () => _closing = item.file);
    }
    if (_closing case final file?) {
      add('text', 'Are you sure you want to close this image? Any unsaved changes will be lost.',
          const Rect.fromLTWH(48, 61, 601, 21));
      button('Close', const Rect.fromLTWH(615, 1, 52, 44), does: () => _closing = null);
      button('Close', const Rect.fromLTWH(397, 114, 121, 36), does: () {
        list.removeWhere((i) => i.file == file);
        _closing = null;
      });
      button('Cancel', const Rect.fromLTWH(528, 114, 121, 36), does: () => _closing = null);
    }
    if (missing) {
      add('text', 'Cannot open file: C:/harrbor-1.jpg', const Rect.fromLTWH(48, 61, 601, 21));
      button('Close', const Rect.fromLTWH(397, 114, 121, 36), does: () => missing = false);
    }
    if (_queueOpen) {
      add('text', 'Cloud render queue', const Rect.fromLTWH(655, 396, 171, 22));
      button('shut', const Rect.fromLTWH(1871, 376, 60, 62), named: false, does: () => _queueOpen = false);
      for (final (i, MapEntry(:value)) in sent.entries.toList().reversed.indexed) {
        final top = 633.0 + 84 * i;
        add('text', nameOf(value), Rect.fromLTWH(804, top, 352, 13));
        if (value.existsSync()) continue;
        add('text', '36%', Rect.fromLTWH(1480, top, 40, 20));
      }
    }
    if (_asking) {
      button('Continue', const Rect.fromLTWH(1200, 700, 160, 50), does: () {
        _asking = false;
        _send();
      });
    }
    return parts;
  }

  void _send() {
    if (broke) return;
    cloud++;
    final f = list.last.file;
    final name = nameOf(f);
    final result = File('${f.path.substring(0, f.path.lastIndexOf('.'))}-cloud-wonder 4-6x.png');
    sent[name] = result;
    order.add(name);
  }

  /// Took itself for a plug-in of the program that opened the picture.
  bool plugIn = false;

  @override
  Future<bool> write(GigapixelPart field, String text) async {
    if (field.place.top == 472 && writable) {
      list.last.scale[0] = '${text}x';
      _calculating = 2;
    }
    return writable;
  }

  @override
  Future<bool> press(GigapixelPart part) async {
    _actions[part.index]();
    return true;
  }
}
