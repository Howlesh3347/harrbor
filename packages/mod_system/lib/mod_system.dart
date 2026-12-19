import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'src/models.dart';

export 'src/models.dart';

/// Core-protected system module covering server telemetry, logs, backups, and release checks.
class SystemModule extends HarrborModule {
  const SystemModule({
    this.dataSource = const PreviewSystemDataSource(),
  });

  final SystemDataSource dataSource;

  @override
  String get id => 'mod_system';

  @override
  String get displayName => 'System';

  @override
  String get description =>
      'Live server usage, backup status, logs, and upstream release checks.';

  @override
  ModuleCategory get category => ModuleCategory.system;

  @override
  IconData get icon => Icons.monitor_heart_outlined;

  @override
  Set<DeviceKind> get supportedDevices =>
      const {DeviceKind.desktop, DeviceKind.android};

  @override
  bool get isCoreProtected => true;

  @override
  Widget buildHome(BuildContext context, ModuleHost host) {
    return _SystemDashboardView(
      dataSource: dataSource,
      storage: host.storage,
    );
  }
}

class _SystemDashboardView extends StatelessWidget {
  const _SystemDashboardView({
    required this.dataSource,
    required this.storage,
  });

  final SystemDataSource dataSource;
  final StorageProvider storage;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final stats = dataSource.telemetry();
    final backup = dataSource.backupStatus();
    final releases = dataSource.umbrelReleases();
    final logs = dataSource.recentLogs();

    return ListView(
      padding: EdgeInsets.all(t.spaceLg),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: t.spaceMd,
          runSpacing: t.spaceSm,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'System overview',
                  style: TextStyle(
                    color: t.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${stats.hostName} · Uptime ${stats.uptimeLabel}',
                  style: TextStyle(color: t.textMuted, fontSize: 13),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                HarrborStatusBadge(
                  label: stats.kvmRequired ? 'KVM required' : 'No KVM required',
                  tone: HarrborBadgeTone.healthy,
                ),
                HarrborStatusBadge(
                  label: stats.dataModeLabel,
                  tone: HarrborBadgeTone.neutral,
                ),
              ],
            ),
          ],
        ),
        SizedBox(height: t.spaceLg),
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 960
                ? 4
                : constraints.maxWidth >= 560
                    ? 2
                    : 1;
            const gap = 14.0;
            final width = (constraints.maxWidth - gap * (cols - 1)) / cols;
            final cards = [
              HarrborMetricGaugeCard(
                title: 'CPU',
                value: '${stats.cpuPercent.toStringAsFixed(0)}%',
                subtitle: 'Load average (1m)',
                progress: stats.cpuPercent / 100.0,
                icon: Icons.speed_outlined,
              ),
              HarrborMetricGaugeCard(
                title: 'Memory',
                value: '${stats.memoryUsedGb.toStringAsFixed(1)} GB',
                subtitle: 'of ${stats.memoryTotalGb.toStringAsFixed(1)} GB RAM',
                progress: stats.memoryTotalGb == 0
                    ? 0
                    : stats.memoryUsedGb / stats.memoryTotalGb,
                icon: Icons.memory_outlined,
              ),
              HarrborMetricGaugeCard(
                title: 'VPS SSD',
                value: '${stats.vpsDiskUsedGb.toStringAsFixed(0)} GB',
                subtitle: 'of ${stats.vpsDiskTotalGb.toStringAsFixed(0)} GB',
                progress: stats.vpsDiskTotalGb == 0
                    ? 0
                    : stats.vpsDiskUsedGb / stats.vpsDiskTotalGb,
                icon: Icons.storage_outlined,
                secondaryLine: 'Databases, Redis, and thumbnails',
              ),
              HarrborMetricGaugeCard(
                title: 'Google Drive',
                value: '${stats.driveUsedTb.toStringAsFixed(2)} TB',
                subtitle: 'of ${stats.driveTotalTb.toStringAsFixed(1)} TB',
                progress: stats.driveTotalTb == 0
                    ? 0
                    : stats.driveUsedTb / stats.driveTotalTb,
                icon: Icons.cloud_outlined,
                secondaryLine: 'Originals and documents',
              ),
            ];
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final card in cards) SizedBox(width: width, child: card),
              ],
            );
          },
        ),
        SizedBox(height: t.spaceLg),
        HarrborLogConsole(
          entries: logs,
          onCopyLog: (text) async {
            await Clipboard.setData(ClipboardData(text: text));
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Logs copied to clipboard.')),
            );
          },
        ),
        SizedBox(height: t.spaceLg),
        LayoutBuilder(
          builder: (context, constraints) {
            final sideBySide = constraints.maxWidth >= 820;
            final backupCard = HarrborWindowFrame(
              title: 'Backups',
              subtitle: backup.destination,
              trailing: HarrborStatusBadge(
                label: backup.statusLabel,
                tone: HarrborBadgeTone.healthy,
              ),
              bodyPadding: EdgeInsets.zero,
              child: Column(
                children: [
                  HarrborSettingsRow(
                    title: 'Encryption',
                    subtitle: backup.encryption,
                  ),
                  Divider(height: 1, color: t.borderSubtle),
                  HarrborSettingsRow(
                    title: 'Schedule',
                    subtitle: '${backup.nextRunLabel} · ${backup.lastRunLabel}',
                  ),
                  Divider(height: 1, color: t.borderSubtle),
                  HarrborSettingsRow(
                    title: 'Core storage fallback',
                    subtitle: storage.name,
                    trailing: const HarrborStatusBadge(
                      label: 'Protected',
                      tone: HarrborBadgeTone.healthy,
                    ),
                  ),
                ],
              ),
            );

            final releaseCard = HarrborWindowFrame(
              title: 'Upstream Umbrel watcher',
              subtitle: 'Reference release notes only (no UmbrelOS required).',
              bodyPadding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (int i = 0; i < releases.length; i++) ...[
                    if (i > 0) Divider(height: 1, color: t.borderSubtle),
                    HarrborSettingsRow(
                      title: releases[i].repo,
                      subtitle:
                          '${releases[i].summary} (${releases[i].publishedDate})',
                      trailing: HarrborStatusBadge(label: releases[i].version),
                    ),
                  ],
                ],
              ),
            );

            if (sideBySide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: backupCard),
                  SizedBox(width: t.spaceMd),
                  Expanded(child: releaseCard),
                ],
              );
            }
            return Column(
              children: [
                backupCard,
                SizedBox(height: t.spaceMd),
                releaseCard,
              ],
            );
          },
        ),
      ],
    );
  }
}
