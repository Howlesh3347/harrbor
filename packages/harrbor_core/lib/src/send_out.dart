import 'dart:io';

import 'package:flutter/services.dart';

/// Copies [file] into [folder] as [name], or "name (2)" when that is taken.
Future<File> copyUnderFreeName(File file, Directory folder, String name) async {
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  final end = dot > 0 ? name.substring(dot) : '';
  var target = File('${folder.path}${Platform.pathSeparator}$name');
  for (var n = 2; target.existsSync(); n++) {
    target = File('${folder.path}${Platform.pathSeparator}$stem ($n)$end');
  }
  return file.copy(target.path);
}

/// Hands pictures to the rest of the device: to other apps, or to keep.
class SendOut {
  const SendOut();

  static const MethodChannel _channel = MethodChannel('com.harrbor.harrbor_app/send');

  /// Whether there is a list of apps to share with.
  bool get canShare => Platform.isAndroid;

  /// Where files lie while they are handed over. What is older than a day goes.
  Future<Directory> folder() async {
    final path = Platform.isAndroid
        ? await _channel.invokeMethod<String>('folder')
        : '${Directory.systemTemp.path}${Platform.pathSeparator}harrbor-shared';
    final folder = await Directory(path!).create(recursive: true);
    final old = DateTime.now().subtract(const Duration(days: 1));
    for (final part in folder.listSync()) {
      if (part.statSync().modified.isBefore(old)) part.deleteSync(recursive: true);
    }
    return folder.createTemp('to');
  }

  /// Opens the list of apps. The files must be in [folder].
  Future<void> share(List<File> files) =>
      _channel.invokeMethod<void>('share', {'paths': [for (final f in files) f.path]});

  /// Keeps pictures on the device: in the gallery of a phone, in Downloads on a
  /// PC. The place, in words.
  Future<String> save(List<File> files) async {
    if (Platform.isAndroid) {
      await _channel.invokeMethod<void>('save', {'paths': [for (final f in files) f.path]});
      return 'Pictures/Harrbor';
    }
    final home = Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'];
    final downloads = Directory('$home${Platform.pathSeparator}Downloads');
    for (final file in files) {
      await copyUnderFreeName(file, downloads, file.uri.pathSegments.last);
    }
    return 'Downloads';
  }
}
