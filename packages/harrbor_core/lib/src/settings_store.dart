import 'dart:convert';

import 'package:flutter/foundation.dart';

import 'module_contract.dart';

/// Indicates whether a resolved setting comes from a shared value or an override.
enum SettingScope {
  shared,
  deviceOverride;

  String get label => switch (this) {
        SettingScope.shared => 'Shared',
        SettingScope.deviceOverride => 'Device override',
      };
}

/// Resolved setting entry including its active value and scope.
class SettingEntry<T> {
  const SettingEntry({
    required this.key,
    required this.value,
    required this.scope,
  });

  final String key;
  final T value;
  final SettingScope scope;
}

/// Lightweight settings store supporting Shared values and per-device overrides.
///
/// Only lightweight preferences and decisions belong here; working files and
/// media stay directly on Google Drive or the Immich backend.
class SettingsStore extends ChangeNotifier {
  final Map<String, Object?> _shared = {};
  final Map<DeviceKind, Map<String, Object?>> _overrides = {
    DeviceKind.desktop: {},
    DeviceKind.android: {},
  };

  int _batchDepth = 0;
  bool _changedInBatch = false;

  /// Runs several changes and tells listeners once at the end.
  void batch(void Function() changes) {
    _batchDepth++;
    try {
      changes();
    } finally {
      _batchDepth--;
      if (_batchDepth == 0 && _changedInBatch) {
        _changedInBatch = false;
        notifyListeners();
      }
    }
  }

  @override
  void notifyListeners() {
    if (_batchDepth > 0) {
      _changedInBatch = true;
      return;
    }
    super.notifyListeners();
  }

  /// Removes a shared value so the built-in default applies again.
  void removeShared(String key) {
    if (!_shared.containsKey(key)) return;
    _shared.remove(key);
    notifyListeners();
  }

  /// Sets a value synced across all devices unless a device override exists.
  void setShared<T>(String key, T value) {
    if (_shared[key] == value) return;
    _shared[key] = value;
    notifyListeners();
  }

  /// Sets a value that applies only to [device].
  void setDeviceOverride<T>(String key, DeviceKind device, T value) {
    final map = _overrides[device]!;
    if (map[key] == value) return;
    map[key] = value;
    notifyListeners();
  }

  /// Removes a device-specific override so [device] inherits the shared value again.
  void clearDeviceOverride(String key, DeviceKind device) {
    final map = _overrides[device]!;
    if (!map.containsKey(key)) return;
    map.remove(key);
    notifyListeners();
  }

  /// Clears all overrides defined for [device].
  void clearAllOverridesFor(DeviceKind device) {
    final map = _overrides[device]!;
    if (map.isEmpty) return;
    map.clear();
    notifyListeners();
  }

  /// Number of overrides currently set for [device].
  int overrideCountFor(DeviceKind device) => _overrides[device]!.length;

  /// Whether [device] currently defines its own override for [key].
  bool hasDeviceOverride(String key, DeviceKind device) {
    return _overrides[device]!.containsKey(key);
  }

  /// Resolves [key] for [device]: device override -> shared -> [fallback].
  T resolve<T>(
    String key, {
    required DeviceKind device,
    required T fallback,
  }) {
    final deviceMap = _overrides[device]!;
    if (deviceMap.containsKey(key)) {
      final candidate = deviceMap[key];
      if (candidate is T) return candidate;
    }
    if (_shared.containsKey(key)) {
      final candidate = _shared[key];
      if (candidate is T) return candidate;
    }
    return fallback;
  }

  /// Resolves both the active value and its scope label.
  SettingEntry<T> entry<T>(
    String key, {
    required DeviceKind device,
    required T fallback,
  }) {
    final hasOverride = hasDeviceOverride(key, device);
    return SettingEntry<T>(
      key: key,
      value: resolve<T>(key, device: device, fallback: fallback),
      scope: hasOverride ? SettingScope.deviceOverride : SettingScope.shared,
    );
  }

  /// Exports a serializable snapshot for local persistence or server sync.
  Map<String, Object?> exportSnapshot() {
    return {
      'shared': Map<String, Object?>.from(_shared),
      'overrides': {
        for (final entry in _overrides.entries)
          entry.key.name: Map<String, Object?>.from(entry.value),
      },
    };
  }

  /// Replaces in-memory settings from a snapshot created by [exportSnapshot].
  void importSnapshot(Map<String, Object?> snapshot) {
    _shared.clear();
    final shared = snapshot['shared'];
    if (shared is Map) {
      shared.forEach((key, value) {
        if (key is String) _shared[key] = value;
      });
    }

    for (final kind in DeviceKind.values) {
      _overrides[kind]!.clear();
    }
    final overrides = snapshot['overrides'];
    if (overrides is Map) {
      for (final kind in DeviceKind.values) {
        final raw = overrides[kind.name];
        if (raw is Map) {
          raw.forEach((key, value) {
            if (key is String) _overrides[kind]![key] = value;
          });
        }
      }
    }
    notifyListeners();
  }

  /// Encodes the current snapshot as pretty JSON.
  String toJsonString() {
    return const JsonEncoder.withIndent('  ').convert(exportSnapshot());
  }

  /// Parses and loads a JSON snapshot produced by [toJsonString].
  void loadJsonString(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is Map<String, dynamic>) {
      importSnapshot(decoded);
    }
  }
}
