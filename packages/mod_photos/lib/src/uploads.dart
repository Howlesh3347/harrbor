import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'library.dart';
import 'server_calls.dart';

/// A file on its way into the library.
class Upload {
  Upload(this.file, {this.mode = '', this.album = ''});

  final File file;

  /// What Automation does with it afterwards. Empty: nothing.
  final String mode;
  final String album;
  double part = 0;

  String get name => file.uri.pathSegments.last;
}

/// What came of a round of uploads.
typedef UploadResult = ({int added, int known, List<Upload> failed, String problem});

/// Sends files one after the other. Goes on while other things are looked at.
class Uploads extends ChangeNotifier {
  Uploads(this.library);

  final PhotoLibrary library;

  /// Hears of it once nothing is left.
  final StreamController<UploadResult> _results = StreamController.broadcast();
  Stream<UploadResult> get results => _results.stream;

  final List<Upload> _waiting = [];
  Upload? now;
  int done = 0;
  bool _stop = false;

  int get total => done + _waiting.length + (now == null ? 0 : 1);
  double get part => total == 0 ? 0 : (done + (now?.part ?? 0)) / total;
  bool get isRunning => now != null;

  void add(Iterable<Upload> uploads) {
    _waiting.addAll(uploads);
    if (now == null && _waiting.isNotEmpty) unawaited(_run());
    notifyListeners();
  }

  void stop() {
    _stop = true;
    _waiting.clear();
    notifyListeners();
  }

  Future<void> _run() async {
    _stop = false;
    var added = 0, known = 0, problem = '';
    final failed = <Upload>[];
    while (_waiting.isNotEmpty) {
      final upload = now = _waiting.removeAt(0)..part = 0;
      notifyListeners();
      var shown = 0.0;
      try {
        final isNew = await library.upload(
          upload.file,
          mode: upload.mode,
          album: upload.album,
          isStopped: () => _stop,
          onProgress: (part) {
            upload.part = part;
            if (part - shown < 0.01 && part < 1) return;
            shown = part;
            notifyListeners();
          },
        );
        isNew ? added++ : known++;
      } catch (error) {
        if (_stop) break;
        failed.add(upload);
        problem = error is PhotosException ? error.message : 'The file could not be read.';
      }
      done++;
    }
    now = null;
    done = 0;
    notifyListeners();
    _results.add((added: added, known: known, failed: failed, problem: problem));
  }

  @override
  void dispose() {
    _stop = true;
    unawaited(_results.close());
    super.dispose();
  }
}
