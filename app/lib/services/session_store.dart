import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';

import 'share_inbox.dart';

/// Persists only the device's own session token and API URL in private local
/// storage (`%LOCALAPPDATA%\Harrbor\session.json` on Windows, `filesDir` on Android).
///
/// Never stored in `settings.json`, never synced, and never committed to Git.
class SessionPersistence {
  SessionPersistence({String? overridePath}) : _overridePath = overridePath;

  final String? _overridePath;

  Future<File?> _file() async {
    if (_overridePath != null) return File(_overridePath);
    try {
      if (Platform.isWindows) {
        final local = Platform.environment['LOCALAPPDATA'];
        if (local != null && local.isNotEmpty) {
          return File('$local\\Harrbor\\session.json');
        }
      } else if (Platform.isAndroid) {
        const ch = MethodChannel('com.harrbor.harrbor_app/updater');
        final base = await ch.invokeMethod<String>('getPrivateDir');
        if (base != null && base.isNotEmpty) {
          return File('$base/session.json');
        }
      } else if (Platform.isLinux || Platform.isMacOS) {
        final home = Platform.environment['HOME'];
        if (home != null && home.isNotEmpty) {
          return File('$home/.config/harrbor/session.json');
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  }

  SafeFile? _safe;

  Future<SafeFile?> _store() async {
    final file = await _file();
    return file == null ? null : _safe ??= SafeFile(file.path);
  }

  Future<HarrborServerConfig?> load() async {
    try {
      final raw = await (await _store())?.read();
      if (raw == null) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final url = '${decoded['base_url'] ?? ''}'.trim();
      final token = '${decoded['token'] ?? ''}'.trim();
      if (url.isEmpty) return null;
      return HarrborServerConfig(baseUrl: url, apiToken: token);
    } catch (_) {
      return null;
    }
  }

  Future<void> save(HarrborServerConfig config) async {
    await (await _store())?.write(jsonEncode({
      'base_url': config.normalizedBaseUrl,
      'token': config.apiToken.trim(),
    }));
  }

  Future<void> clear() async {
    await (await _store())?.delete();
    await const ShareInbox().forget();
  }
}
