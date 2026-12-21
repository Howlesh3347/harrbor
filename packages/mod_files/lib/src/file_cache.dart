import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' show sha1;
import 'package:file_picker/file_picker.dart';
import 'package:open_filex/open_filex.dart';

/// Size-limited local cache of recently opened files, so they open again
/// instantly and without a connection. Oldest files are removed first.
class FileCache {
  FileCache({Directory? root, this.maxBytes = 2 * 1024 * 1024 * 1024})
      : root = root ??
            Directory('${Directory.systemTemp.path}${Platform.pathSeparator}harrbor-file-cache');

  final Directory root;
  final int maxBytes;

  String _key(String logicalPath, String version) =>
      sha1.convert(utf8.encode('$logicalPath|$version')).toString().substring(0, 16);

  /// Where a file for this path and version is (or will be) stored.
  File fileFor(String logicalPath, String version, String name) {
    final safeName = name.replaceAll(RegExp(r'[<>:"/\\|?*]'), '_');
    return File(
      '${root.path}${Platform.pathSeparator}${_key(logicalPath, version)}'
      '${Platform.pathSeparator}$safeName',
    );
  }

  /// The cached copy, if this exact version was opened before.
  File? lookup(String logicalPath, String version) {
    final dir = Directory('${root.path}${Platform.pathSeparator}${_key(logicalPath, version)}');
    if (!dir.existsSync()) return null;
    for (final f in dir.listSync().whereType<File>()) {
      if (!f.path.endsWith('.part')) {
        f.setLastModifiedSync(DateTime.now());
        return f;
      }
    }
    return null;
  }

  /// Marks [file] as just used and trims the cache to [maxBytes].
  void record(File file) {
    try {
      file.setLastModifiedSync(DateTime.now());
      trim();
    } catch (_) {
      // Cache bookkeeping is best-effort.
    }
  }

  int get sizeBytes {
    if (!root.existsSync()) return 0;
    var total = 0;
    for (final f in root.listSync(recursive: true).whereType<File>()) {
      total += f.lengthSync();
    }
    return total;
  }

  void trim() {
    if (!root.existsSync()) return;
    final files = root.listSync(recursive: true).whereType<File>().toList()
      ..sort((a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()));
    var total = files.fold<int>(0, (sum, f) => sum + f.lengthSync());
    for (final f in files) {
      if (total <= maxBytes) break;
      total -= f.lengthSync();
      f.deleteSync();
      final parent = f.parent;
      if (parent.listSync().isEmpty) parent.deleteSync();
    }
  }

  void clear() {
    if (root.existsSync()) root.deleteSync(recursive: true);
  }
}

/// Hands a local file to the app the system uses for its type.
/// Returns null on success, or a short reason on failure.
Future<String?> openWithSystem(File file) async {
  if (Platform.isWindows) {
    // `start` uses the user's default app for the file type.
    final result = await Process.run('cmd', ['/c', 'start', '', file.path]);
    return result.exitCode == 0 ? null : 'No app is set up to open this type of file.';
  }
  final result = await OpenFilex.open(file.path);
  return result.type == ResultType.done ? null : result.message;
}

/// Copies a cached file into the user's Downloads folder.
/// Returns the saved path, or null if it could not be saved.
Future<String?> saveToDownloads(File file, String name) async {
  final Directory downloads;
  if (Platform.isWindows) {
    downloads = Directory('${Platform.environment['USERPROFILE']}\\Downloads');
  } else if (Platform.isAndroid) {
    downloads = Directory('/storage/emulated/0/Download');
  } else {
    downloads = Directory('${Platform.environment['HOME']}/Downloads');
  }
  try {
    if (!downloads.existsSync()) {
      return Platform.isAndroid ? await _saveWithSystemDialog(file, name) : null;
    }
    var target = File('${downloads.path}${Platform.pathSeparator}$name');
    var n = 2;
    while (target.existsSync()) {
      final dot = name.lastIndexOf('.');
      final stem = dot > 0 ? name.substring(0, dot) : name;
      final ext = dot > 0 ? name.substring(dot) : '';
      target = File('${downloads.path}${Platform.pathSeparator}$stem ($n)$ext');
      n++;
    }
    await file.copy(target.path);
    return target.path;
  } catch (_) {
    // Android without direct access to Download/ (older scoped storage):
    // let the user pick where to save through the system dialog.
    if (Platform.isAndroid) return _saveWithSystemDialog(file, name);
    return null;
  }
}

Future<String?> _saveWithSystemDialog(File file, String name) async {
  try {
    final uri = await FilePicker.saveFile(fileName: name, bytes: await file.readAsBytes());
    return uri?.toString();
  } catch (_) {
    return null;
  }
}
