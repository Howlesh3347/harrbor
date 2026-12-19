import 'package:material_ui/material_ui.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';

/// Core-protected system module covering server health, logs, backups, and release checks.
class SystemModule extends HarrborModule {
  const SystemModule();

  @override
  String get id => 'mod_system';

  @override
  String get displayName => 'System';

  @override
  String get description => 'Live server usage, backup status, diagnostics, and release checks.';

  @override
  ModuleCategory get category => ModuleCategory.system;

  @override
  IconData get icon => Icons.monitor_heart_outlined;

  @override
  Set<DeviceKind> get supportedDevices => const {DeviceKind.desktop, DeviceKind.android};

  @override
  bool get isCoreProtected => true;

  @override
  Widget buildHome(BuildContext context, ModuleHost host) {
    final t = HarrborTheme.tokensOf(context);
    return ListView(
      padding: EdgeInsets.all(t.spaceLg),
      children: [
        HarrborWindowFrame(
          title: 'System overview',
          subtitle: 'No-KVM server architecture ready for connection.',
          leading: Icon(icon, color: t.accent),
          trailing: const HarrborStatusBadge(
            label: 'Scaffold ready',
            tone: HarrborBadgeTone.healthy,
          ),
          child: Column(
            children: [
              HarrborSettingsRow(
                title: 'Server telemetry',
                subtitle: 'Connects to harrbor-api in Phase 2 for CPU, memory, and storage.',
                trailing: const HarrborStatusBadge(label: 'Phase 2'),
              ),
              HarrborSettingsRow(
                title: 'Storage fallback',
                subtitle: 'Active handler: ${host.storage.name}.',
                trailing: const HarrborStatusBadge(
                  label: 'Protected',
                  tone: HarrborBadgeTone.healthy,
                ),
              ),
              const HarrborSettingsRow(
                title: 'Umbrel release watcher',
                subtitle: 'Tracks upstream release notes for reference without running UmbrelOS.',
                trailing: HarrborStatusBadge(label: 'Phase 2'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
