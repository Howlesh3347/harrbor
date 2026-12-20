import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';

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

  Future<HarrborServerConfig?> load() async {
    final file = await _file();
    if (file == null || !await file.exists()) return null;
    try {
      final decoded = jsonDecode(await file.readAsString());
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
    final file = await _file();
    if (file == null) return;
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'base_url': config.normalizedBaseUrl,
        'token': config.apiToken.trim(),
      }),
    );
    if (await file.exists()) await file.delete();
    await tmp.rename(file.path);
  }

  Future<void> clear() async {
    final file = await _file();
    if (file != null && await file.exists()) {
      await file.delete();
    }
  }
}
