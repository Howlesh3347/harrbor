import 'dart:convert';

import 'safe_file.dart';
import 'settings_store.dart';

/// Persistence boundary for lightweight [SettingsStore] preference snapshots.
abstract class SettingsPersistence {
  Future<void> save(SettingsStore store);

  Future<bool> loadInto(SettingsStore store);
}

/// File-backed JSON persistence suitable for Windows and Android app storage.
class JsonFileSettingsPersistence implements SettingsPersistence {
  JsonFileSettingsPersistence(this.filePath);

  final String filePath;
  late final SafeFile _file = SafeFile(filePath);

  @override
  Future<void> save(SettingsStore store) => _file.write(store.toJsonString());

  @override
  Future<bool> loadInto(SettingsStore store) async {
    final raw = await _file.read();
    if (raw == null || raw.trim().isEmpty) return false;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return false;
    store.importSnapshot(decoded);
    return true;
  }
}
