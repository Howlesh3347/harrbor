import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:harrbor_app/services/gigapixel.dart';

/// Gigapixel 1.5.2 as it describes itself to Windows (seen 27 Dec 2026).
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

    if (list.isEmpty) return parts;
    add('window', nameOf(list.last.file), const Rect.fromLTWH(0, 0, 2560, 1528));
    add('other', '', const Rect.fromLTWH(0, 0, 2560, 1528));
    for (final (i, f) in const [2, 4, 6].indexed) {
      button('${f}x', Rect.fromLTWH(2205.0 + 67 * i, 415, 64, 42), does: () {
        list.last.scale[0] = '$f.00x';
        _calculating = 2;
      });
    }
    add('text', 'Cloud queue', const Rect.fromLTWH(133, 1288, 109, 22));
    if (cloud > 0) add('text', '$cloud', const Rect.fromLTWH(262, 1288, 9, 22));
    add('text', 'Scale factor', const Rect.fromLTWH(2148, 487, 90, 19));
    add('field', '', const Rect.fromLTWH(2244, 472, 268, 48));
    add('field', '', const Rect.fromLTWH(2169, 573, 108, 48));
    final busy = _calculating-- > 0;
    // Beside the list and as high as its first line: never to be mistaken.
    button(busy ? 'Calculating...' : 'Cloud render', const Rect.fromLTWH(2112, 1384, 448, 72),
        named: false, on: !busy && signedIn && !plugIn, does: asks ? () => _asking = true : _send);
    button(plugIn ? 'Export to Harrbor' : 'Export 1 image', const Rect.fromLTWH(2112, 1456, 448, 72));
    for (final (i, item) in list.indexed) {
      final top = 1398.0 + 64 * i;
      // The last one tells no place for its box.
      add('other', '', i == list.length - 1 ? Rect.zero : Rect.fromLTWH(12, top, 2098, 60));
      add('text', nameOf(item.file), Rect.fromLTWH(135, top + 18, 745, 22));
      add('text', item.scale.first, Rect.fromLTWH(1111, top + 18, 48, 22));
      add('text', model, Rect.fromLTWH(1431, top + 18, 93, 22));
      button('bin ${nameOf(item.file)}', Rect.fromLTWH(2020, top + 9, 48, 42),
          named: false, does: () => list.remove(item));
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
  }

  /// Only takes text after its window was up once.
  bool shy = false;

  bool raised = false;

  /// Took itself for a plug-in of the program that opened the picture.
  bool plugIn = false;

  @override
  Future<bool> behind(bool up) async {
    if (up) shy = false;
    raised = up;
    return true;
  }

  @override
  Future<bool> write(GigapixelPart field, String text) async {
    if (field.place.top == 472 && writable && !shy) {
      list.last.scale[0] = '${text}x';
      _calculating = 2;
    }
    return true;
  }

  @override
  Future<bool> press(GigapixelPart part) async {
    _actions[part.index]();
    return true;
  }
}
