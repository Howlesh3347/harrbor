import 'dart:io';

/// Replaces a small file in one step, so closing Harrbor half-way leaves either
/// the old content or the new, never nothing.
class SafeFile {
  SafeFile(this.path);

  final String path;

  Future<void> _last = Future<void>.value();

  File get _next => File('$path.tmp');

  /// Saves run one after another, in the order they were asked for.
  Future<void> write(String content) {
    final done = _last.then((_) => _write(content));
    _last = done.catchError((_) {});
    return done;
  }

  Future<void> _write(String content) async {
    await File(path).parent.create(recursive: true);
    await _next.writeAsString(content, flush: true);
    // Virus scanners and backup programs can hold a file for a moment.
    await _patiently(() => _next.rename(path));
  }

  /// The content, or null when there is none. Throws when it cannot be read.
  Future<String?> read() async {
    if (await File(path).exists()) {
      return _patiently(() => File(path).readAsString());
    }
    // Older versions removed the file before putting the new one in place.
    if (await _next.exists()) return _next.readAsString();
    return null;
  }

  Future<void> delete() {
    final done = _last.then((_) async {
      for (final file in [_next, File(path)]) {
        if (await file.exists()) await _patiently(file.delete);
      }
    });
    _last = done.catchError((_) {});
    return done;
  }

  static Future<T> _patiently<T>(Future<T> Function() step) async {
    for (var wait = 40;; wait *= 2) {
      try {
        return await step();
      } on FileSystemException {
        if (wait > 640) rethrow;
        await Future<void>.delayed(Duration(milliseconds: wait));
      }
    }
  }
}
