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
      connection: host.connection,
    );
  }
}

class _SystemDashboardView extends StatefulWidget {
  const _SystemDashboardView({
    required this.dataSource,
    required this.storage,
    required this.connection,
  });

  final SystemDataSource dataSource;
  final StorageProvider storage;
  final HarrborConnectionController connection;

  @override
  State<_SystemDashboardView> createState() => _SystemDashboardViewState();
}

class _SystemDashboardViewState extends State<_SystemDashboardView> {
  SystemTelemetrySnapshot? _liveStats;
  List<UmbrelReleaseEntry>? _liveReleases;
  List<HarrborConsoleLogEntry>? _liveLogs;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    widget.connection.addListener(_onConnectionChanged);
    _refreshIfConnected();
  }

  @override
  void dispose() {
    widget.connection.removeListener(_onConnectionChanged);
    super.dispose();
  }

  void _onConnectionChanged() {
    _refreshIfConnected();
  }

  String _formatUptime(int seconds) {
    final days = seconds ~/ 86400;
    final hours = (seconds % 86400) ~/ 3600;
    final mins = (seconds % 3600) ~/ 60;
    if (days > 0) return '${days}d ${hours}h';
    if (hours > 0) return '${hours}h ${mins}m';
    return '${mins}m';
  }

  Future<void> _refreshIfConnected() async {
    final client = widget.connection.client;
    if (client == null) return;
    if (mounted) setState(() => _loading = true);
    try {
      final results = await Future.wait([
        client.fetchTelemetry(),
        client.fetchUmbrelReleases(),
        client.fetchLogs(),
      ]);
      final tJson = results[0] as Map<String, dynamic>;
      final rList = results[1] as List<Map<String, dynamic>>;
      final lList = results[2] as List<Map<String, dynamic>>;

      final uptime = (tJson['uptime_seconds'] as num?)?.toInt() ?? 0;
      final liveStats = SystemTelemetrySnapshot(
        hostName: '${tJson['host'] ?? 'harrbor-oci'}',
        uptimeLabel: _formatUptime(uptime),
        cpuPercent: (tJson['cpu_percent'] as num?)?.toDouble() ?? 0,
        memoryUsedGb: (tJson['memory_used_gb'] as num?)?.toDouble() ?? 0,
        memoryTotalGb: (tJson['memory_total_gb'] as num?)?.toDouble() ?? 12,
        vpsDiskUsedGb: (tJson['disk_used_gb'] as num?)?.toDouble() ?? 0,
        vpsDiskTotalGb: (tJson['disk_total_gb'] as num?)?.toDouble() ?? 145,
        driveUsedTb: (tJson['drive_used_tb'] as num?)?.toDouble() ?? 0,
        driveTotalTb: (tJson['drive_total_tb'] as num?)?.toDouble() ?? 5.0,
        kvmRequired: tJson['kvm_required'] == true,
        dataModeLabel: 'Live',
      );

      final liveReleases = rList
          .map(
            (item) => UmbrelReleaseEntry(
              repo: '${item['repo'] ?? ''}',
              version: '${item['tag'] ?? ''}'.isEmpty
                  ? 'Unavailable'
                  : '${item['tag']}',
              publishedDate: '${item['published_at'] ?? ''}'.split('T').first,
              summary: '${item['name'] ?? item['error'] ?? ''}',
            ),
          )
          .toList(growable: false);

      final liveLogs = lList.map((row) {
        final sev = switch ('${row['severity']}'.toUpperCase()) {
          'WARN' => HarrborLogSeverity.warn,
          'ERROR' => HarrborLogSeverity.error,
          _ => HarrborLogSeverity.info,
        };
        final ts = '${row['timestamp'] ?? ''}';
        final shortTs = ts.length >= 19 ? ts.substring(11, 19) : ts;
        return HarrborConsoleLogEntry(
          timestamp: shortTs,
          source: '${row['source'] ?? 'api'}',
          severity: sev,
          message: '${row['message'] ?? ''}',
        );
      }).toList(growable: false);

      if (!mounted) return;
      setState(() {
        _liveStats = liveStats;
        _liveReleases = liveReleases;
        _liveLogs = liveLogs;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final stats = _liveStats ?? widget.dataSource.telemetry();
    final backup = widget.dataSource.backupStatus();
    final releases = _liveReleases ?? widget.dataSource.umbrelReleases();
    final logs = _liveLogs ?? widget.dataSource.recentLogs();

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
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                HarrborStatusBadge(
                  label: stats.kvmRequired ? 'KVM required' : 'No KVM required',
                  tone: HarrborBadgeTone.healthy,
                ),
                HarrborStatusBadge(
                  label: stats.dataModeLabel,
                  tone: stats.dataModeLabel == 'Live'
                      ? HarrborBadgeTone.healthy
                      : HarrborBadgeTone.neutral,
                ),
                if (widget.connection.isConnected)
                  IconButton(
                    tooltip: 'Refresh telemetry',
                    onPressed: _loading ? null : _refreshIfConnected,
                    icon: const Icon(Icons.refresh, size: 19),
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
                secondaryLine: 'Databases, Redis, and VFS cache',
              ),
              HarrborMetricGaugeCard(
                title: 'Google Drive',
                value: '${stats.driveUsedTb.toStringAsFixed(2)} TB',
                subtitle: 'of ${stats.driveTotalTb.toStringAsFixed(1)} TB',
                progress: stats.driveTotalTb == 0
                    ? 0
                    : stats.driveUsedTb / stats.driveTotalTb,
                icon: Icons.cloud_outlined,
                secondaryLine: 'Encrypted vault originals & docs',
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
                    subtitle: widget.storage.name,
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
