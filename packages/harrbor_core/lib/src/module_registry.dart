import 'package:flutter/foundation.dart';

import 'module_contract.dart';
import 'settings_store.dart';

/// Registry managing Layer 1 modules, per-device enablement, uninstall guards,
/// and health diagnostics.
class ModuleRegistry extends ChangeNotifier {
  ModuleRegistry({required this.settings}) {
    settings.addListener(notifyListeners);
  }

  final SettingsStore settings;
  final Map<String, HarrborModule> _modules = {};

  static String _enabledKey(String id) => 'module.$id.enabled';

  /// All registered modules in registration order.
  List<HarrborModule> get modules => List.unmodifiable(_modules.values);

  /// Registers a module instance.
  void register(HarrborModule module) {
    _modules[module.id] = module;
    notifyListeners();
  }

  /// Looks up a module by ID.
  HarrborModule? byId(String id) => _modules[id];

  /// Returns true if [id] is enabled on [device].
  bool isEnabled(String id, DeviceKind device) {
    final module = _modules[id];
    if (module == null) return false;
    if (!module.supportedDevices.contains(device)) return false;
    if (module.isCoreProtected) return true;
    return settings.resolve<bool>(
      _enabledKey(id),
      device: device,
      fallback: module.enabledByDefault,
    );
  }

  /// Returns whether [id] has a device-specific enabled override on [device].
  bool hasEnabledOverride(String id, DeviceKind device) {
    return settings.hasDeviceOverride(_enabledKey(id), device);
  }

  /// Sets module enablement globally (when [device] is null) or for one device.
  ///
  /// Core-protected modules remain enabled.
  void setEnabled(String id, bool enabled, {DeviceKind? device}) {
    final module = _modules[id];
    if (module == null) return;
    if (module.isCoreProtected && !enabled) return;
    final key = _enabledKey(id);
    if (device == null) {
      settings.setShared<bool>(key, enabled);
    } else {
      settings.setDeviceOverride<bool>(key, device, enabled);
    }
  }

  /// Clears a per-device enablement override so [device] inherits the shared state.
  void clearEnabledOverride(String id, DeviceKind device) {
    settings.clearDeviceOverride(_enabledKey(id), device);
  }

  /// Removes a removable module from the registry.
  ///
  /// Returns false when the module is missing or marked [HarrborModule.isCoreProtected].
  bool uninstall(String id) {
    final module = _modules[id];
    if (module == null || module.isCoreProtected) return false;
    _modules.remove(id);
    notifyListeners();
    return true;
  }

  /// Returns modules enabled for [device].
  List<HarrborModule> enabledModulesFor(DeviceKind device) {
    return _modules.values
        .where((module) => isEnabled(module.id, device))
        .toList(growable: false);
  }

  /// Runs health checks for all registered modules.
  Future<List<ModuleHealthReport>> runAllHealthChecks() async {
    final reports = <ModuleHealthReport>[];
    for (final module in _modules.values) {
      reports.add(await module.runHealthCheck());
    }
    return reports;
  }

  @override
  void dispose() {
    settings.removeListener(notifyListeners);
    super.dispose();
  }
}
