import 'package:material_ui/material_ui.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';

/// Swappable photos client backed by Immich server and Google Drive storage.
class PhotosModule extends HarrborModule {
  const PhotosModule();

  @override
  String get id => 'mod_photos';

  @override
  String get displayName => 'Photos';

  @override
  String get description => 'Immich timeline, variable zoom grid, swipe viewer, and compare slider.';

  @override
  ModuleCategory get category => ModuleCategory.media;

  @override
  IconData get icon => Icons.photo_library_outlined;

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
          title: 'Photos',
          subtitle: 'Connects to Immich server with Google Drive originals.',
          leading: Icon(icon, color: t.textPrimary),
          trailing: const HarrborStatusBadge(label: 'Swappable'),
          child: const Column(
            children: [
              HarrborSettingsRow(
                title: 'Backend',
                subtitle: 'Immich database and thumbnails on VPS SSD; originals on Google Drive.',
                trailing: HarrborStatusBadge(label: 'Phase 3'),
              ),
              HarrborSettingsRow(
                title: 'Client choice',
                subtitle: 'Disable this module anytime if you prefer the standalone Immich app.',
                trailing: HarrborStatusBadge(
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
