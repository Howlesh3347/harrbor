import 'package:material_ui/material_ui.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';

/// Cross-platform Foto Scale intake, WebP q90 compressor, and Gigapixel queue sub-app.
class FotoSuperModule extends HarrborModule {
  const FotoSuperModule();

  @override
  String get id => 'mod_fotosuper';

  @override
  String get displayName => 'Foto Scale';

  @override
  String get description => 'Send media to Immich, compress to WebP q90, and queue Gigapixel jobs.';

  @override
  ModuleCategory get category => ModuleCategory.media;

  @override
  IconData get icon => Icons.auto_awesome_outlined;

  @override
  Set<DeviceKind> get supportedDevices => const {DeviceKind.desktop, DeviceKind.android};

  @override
  bool get isCoreProtected => false;

  @override
  Widget buildHome(BuildContext context, ModuleHost host) {
    final t = HarrborTheme.tokensOf(context);
    final isDesktop = host.deviceKind == DeviceKind.desktop;

    return ListView(
      padding: EdgeInsets.all(t.spaceLg),
      children: [
        HarrborWindowFrame(
          title: 'Foto Scale queue',
          subtitle: 'Available on both desktop and Android.',
          leading: Icon(icon, color: t.accent),
          trailing: HarrborStatusBadge(
            label: isDesktop ? 'Runner host' : 'Queue client',
          ),
          child: Column(
            children: [
              const HarrborSettingsRow(
                title: 'Output format',
                subtitle: 'Converted outputs save as WebP q90 and remove temporary staging files.',
                trailing: HarrborStatusBadge(label: 'WebP q90'),
              ),
              HarrborSettingsRow(
                title: 'Gigapixel execution',
                subtitle: isDesktop
                    ? 'Targets Harrbor\\apps\\topaz or existing desktop install when jobs are pending.'
                    : 'Queues jobs for desktop execution when your PC is online.',
                trailing: const HarrborStatusBadge(label: 'Phase 3'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
