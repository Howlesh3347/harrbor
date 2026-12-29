import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';

/// A picture or file another app on the phone shared with Harrbor. A copy of
/// it waits in Harrbor's own temporary folder, see `ShareSheetActivity.kt`.
class SharedFile {
  const SharedFile({required this.file, required this.name, this.type = ''});

  final File file;
  final String name;

  /// Such as `image/jpeg`.
  final String type;

  bool get isPicture => type.startsWith('image/');
}

/// The Android side of the share sheet.
class ShareInbox {
  const ShareInbox();

  static const MethodChannel _channel =
      MethodChannel('com.harrbor.harrbor_app/share');

  Future<T?> _ask<T>(String method, [Map<String, Object?>? with_]) async {
    try {
      return await _channel.invokeMethod<T>(method, with_);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// What was shared, once it is copied.
  Future<List<SharedFile>> take() async => [
        for (final m in (await _ask<List<Object?>>('take') ?? const []).whereType<Map>())
          SharedFile(
            file: File('${m['path']}'),
            name: '${m['name']}',
            type: '${m['type'] ?? ''}',
          ),
      ];

  /// The choice already made in the top row of Android's share menu.
  Future<String?> choice() => _ask<String>('choice');

  /// Helps Android to put the choices you use first.
  Future<void> used(String choice) => _ask<void>('used', {'choice': choice});

  /// Numbers of pictures that Foto Scale took: their notifications begin.
  Future<void> sent(List<int> jobs) => _ask<void>('sent', {'jobs': jobs});

  Future<void> openHarrbor() => _ask<void>('openHarrbor');

  /// Takes the sheet away, with a short message at the bottom of the screen.
  Future<void> close([String? say]) => _ask<void>('close', {'say': say});

  Future<SafeFile?> _kept([String name = 'share.json']) async {
    if (!Platform.isAndroid) return null;
    try {
      final base = await const MethodChannel('com.harrbor.harrbor_app/updater')
          .invokeMethod<String>('getPrivateDir');
      return base == null ? null : SafeFile('$base/$name');
    } on PlatformException {
      return null;
    }
  }

  /// The server's last answer, so the sheet opens filled in.
  Future<Map<String, dynamic>?> known() async {
    try {
      final raw = await (await _kept())?.read();
      return raw == null ? null : jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  Future<void> keep(Map<String, dynamic> answer) async {
    try {
      await (await _kept())?.write(jsonEncode(answer));
    } on FileSystemException {
      // Asked again next time.
    }
  }

  static const _albumFile = 'share_album';

  /// The Immich album pictures went to last time. Empty for none.
  Future<String> album() async {
    try {
      return (await (await _kept(_albumFile))?.read())?.trim() ?? '';
    } catch (_) {
      return '';
    }
  }

  Future<void> keepAlbum(String id) async {
    try {
      await (await _kept(_albumFile))?.write(id);
    } on FileSystemException {
      // Chosen again next time.
    }
  }

  Future<void> forget() async {
    await (await _kept())?.delete();
    await (await _kept(_albumFile))?.delete();
  }
}
