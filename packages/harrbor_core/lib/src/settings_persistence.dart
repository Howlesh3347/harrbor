import 'dart:convert';
import 'dart:io';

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

  @override
  Future<void> save(SettingsStore store) async {
    final file = File(filePath);
    await file.parent.create(recursive: true);
    await file.writeAsString(store.toJsonString(), flush: true);
  }

  @override
  Future<bool> loadInto(SettingsStore store) async {
    final file = File(filePath);
    if (!await file.exists()) return false;
    final raw = await file.readAsString();
    if (raw.trim().isEmpty) return false;
    final decoded = jsonDecode(raw);
    if (decoded is! Map<String, dynamic>) return false;
    store.importSnapshot(decoded);
    return true;
  }
}
