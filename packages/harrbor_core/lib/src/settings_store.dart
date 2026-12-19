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

/// Lightweight in-memory settings store supporting Shared values and per-device overrides.
///
/// Only lightweight preferences and decisions belong here; working files and
/// media stay directly on Google Drive or the Immich backend.
class SettingsStore extends ChangeNotifier {
  final Map<String, Object?> _shared = {};
  final Map<DeviceKind, Map<String, Object?>> _overrides = {
    DeviceKind.desktop: {},
    DeviceKind.android: {},
  };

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

  /// Exports a serializable snapshot for syncing preferences with the server.
  Map<String, Object?> exportSnapshot() {
    return {
      'shared': Map<String, Object?>.from(_shared),
      'overrides': {
        for (final entry in _overrides.entries)
          entry.key.name: Map<String, Object?>.from(entry.value),
      },
    };
  }
}
