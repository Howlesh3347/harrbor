import 'package:flutter/widgets.dart';

import 'api_client.dart';
import 'settings_store.dart';
import 'storage_provider.dart';

/// Target device form factor for platform gating and device-specific overrides.
enum DeviceKind {
  desktop,
  android;

  String get label => switch (this) {
        DeviceKind.desktop => 'Desktop',
        DeviceKind.android => 'Android',
      };
}

/// Functional grouping used in the Hub and App & Module Manager.
enum ModuleCategory {
  system,
  files,
  media,
  utility,
  finance;

  String get label => switch (this) {
        ModuleCategory.system => 'System',
        ModuleCategory.files => 'Files',
        ModuleCategory.media => 'Media',
        ModuleCategory.utility => 'Utilities',
        ModuleCategory.finance => 'Finance',
      };
}

/// Health state reported by a module's self-check.
enum ModuleHealthStatus {
  healthy,
  degraded,
  unavailable;

  String get label => switch (this) {
        ModuleHealthStatus.healthy => 'Healthy',
        ModuleHealthStatus.degraded => 'Degraded',
        ModuleHealthStatus.unavailable => 'Unavailable',
      };
}

/// Result returned from [HarrborModule.runHealthCheck].
class ModuleHealthReport {
  const ModuleHealthReport({
    required this.moduleId,
    required this.status,
    required this.summary,
    this.details = const [],
  });

  final String moduleId;
  final ModuleHealthStatus status;
  final String summary;
  final List<String> details;
}

/// Host capabilities passed to Layer 1 modules by Layer 0.
class ModuleHost {
  ModuleHost({
    required this.deviceKind,
    required this.settings,
    required this.storage,
    required this.openModule,
    HarrborConnectionController? connection,
  }) : connection = connection ?? HarrborConnectionController();

  final DeviceKind deviceKind;
  final SettingsStore settings;
  final StorageProvider storage;
  final void Function(String moduleId) openModule;
  final HarrborConnectionController connection;
}

/// Contract implemented by every swappable Layer 1 module in Harrbor Native.
abstract class HarrborModule {
  const HarrborModule();

  /// Stable unique identifier (for example, `mod_files`).
  String get id;

  /// Concise name shown in the Hub and App & Module Manager.
  String get displayName;

  /// Short neutral description of what the module provides.
  String get description;

  /// Functional grouping in the Hub and App & Module Manager.
  ModuleCategory get category;

  /// Icon representing this module.
  IconData get icon;

  /// Devices on which this module can run inline inside Harrbor.
  Set<DeviceKind> get supportedDevices;

  /// Whether the module is enabled before user overrides.
  bool get enabledByDefault => true;

  /// When true, [ModuleRegistry.uninstall] refuses removal.
  bool get isCoreProtected => false;

  /// Main screen rendered inside the Harrbor window.
  Widget buildHome(BuildContext context, ModuleHost host);

  /// Optional settings section shown inside Settings.
  Widget? buildSettings(BuildContext context, ModuleHost host) => null;

  /// Lightweight health diagnostic surfaced in App & Module Manager.
  Future<ModuleHealthReport> runHealthCheck() async {
    return ModuleHealthReport(
      moduleId: id,
      status: ModuleHealthStatus.healthy,
      summary: 'Ready',
    );
  }
}
