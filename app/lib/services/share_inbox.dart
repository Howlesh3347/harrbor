import 'dart:io';

import 'package:flutter/services.dart';

/// A picture or file another app on the phone shared with Harrbor. A copy of
/// it waits in Harrbor's own temporary folder, see `ShareActivity.kt`.
class SharedFile {
  const SharedFile({required this.file, required this.name, this.type = ''});

  final File file;
  final String name;

  /// Such as `image/jpeg`.
  final String type;

  bool get isPicture => type.startsWith('image/');
}

/// What was shared from Android's share menu.
class ShareInbox {
  const ShareInbox();

  static const MethodChannel _channel =
      MethodChannel('com.harrbor.harrbor_app/share');

  /// Called when something is shared while Harrbor is open.
  void onShared(void Function() call) =>
      _channel.setMethodCallHandler((message) async {
        if (message.method == 'shared') call();
      });

  /// Everything shared since the last time. Each file is handed over once.
  Future<List<SharedFile>> take() async {
    try {
      final list = await _channel.invokeListMethod<Map<Object?, Object?>>('take');
      return [
        for (final m in list ?? const <Map<Object?, Object?>>[])
          SharedFile(
            file: File('${m['path']}'),
            name: '${m['name']}',
            type: '${m['type'] ?? ''}',
          ),
      ];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }
}
