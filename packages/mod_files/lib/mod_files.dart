import 'package:material_ui/material_ui.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';

/// Swappable file explorer module layered on top of Layer 0 [StorageProvider].
class FilesModule extends HarrborModule {
  const FilesModule();

  @override
  String get id => 'mod_files';

  @override
  String get displayName => 'Files';

  @override
  String get description => 'Unified browser for personal Google Drive files and work reference view.';

  @override
  ModuleCategory get category => ModuleCategory.files;

  @override
  IconData get icon => Icons.folder_outlined;

  @override
  Set<DeviceKind> get supportedDevices => const {DeviceKind.desktop, DeviceKind.android};

  @override
  bool get isCoreProtected => false;

  @override
  Widget buildHome(BuildContext context, ModuleHost host) {
    final t = HarrborTheme.tokensOf(context);
    return ListView(
      padding: EdgeInsets.all(t.spaceLg),
      children: [
        HarrborWindowFrame(
          title: 'Files',
          subtitle: 'Removable module using the Layer 0 storage interface.',
          leading: Icon(icon, color: t.textPrimary),
          trailing: const HarrborStatusBadge(label: 'Swappable'),
          child: Column(
            children: [
              const HarrborSettingsRow(
                title: '/Personal-Harrbor',
                subtitle: 'Read and write personal documents and media.',
                trailing: HarrborStatusBadge(label: 'Phase 2'),
              ),
              const HarrborSettingsRow(
                title: '/Work-Nextcloud',
                subtitle: 'Browse-only reference view. Team apps stay separate.',
                trailing: HarrborStatusBadge(label: 'Isolated'),
              ),
              HarrborSettingsRow(
                title: 'Fallback protection',
                subtitle: 'Removing this module falls back to ${host.storage.name}.',
                trailing: const HarrborStatusBadge(
                  label: 'Safe to remove',
                  tone: HarrborBadgeTone.healthy,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
