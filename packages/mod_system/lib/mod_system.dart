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
  Map<String, dynamic>? _liveBackup;
  Map<String, dynamic>? _liveMcp;
  final List<double> _cpuHistory = [];
  bool _loading = false;
  bool _triggeringBackup = false;
  bool _togglingMcp = false;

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
        client.fetchBackupStatus().catchError((_) => <String, dynamic>{}),
        client.fetchMcpStatus().catchError((_) => <String, dynamic>{}),
      ]);
      final tJson = results[0] as Map<String, dynamic>;
      final rList = results[1] as List<Map<String, dynamic>>;
      final lList = results[2] as List<Map<String, dynamic>>;
      final bJson = results[3] as Map<String, dynamic>;
      final mJson = results[4] as Map<String, dynamic>;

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
        _cpuHistory.add(liveStats.cpuPercent);
        if (_cpuHistory.length > 24) _cpuHistory.removeAt(0);
        _liveReleases = liveReleases;
        _liveLogs = liveLogs;
        if (bJson.isNotEmpty) {
          _liveBackup = bJson;
        }
        if (mJson.isNotEmpty) {
          _liveMcp = mJson;
        }
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _triggerBackup() async {
    final client = widget.connection.client;
    if (client == null || _triggeringBackup) return;
    setState(() => _triggeringBackup = true);
    try {
      await client.triggerBackupNow();
      await _refreshIfConnected();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Backup queued. It will start within a minute.'),
        ),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not queue backup: $err')),
      );
    } finally {
      if (mounted) setState(() => _triggeringBackup = false);
    }
  }

  Future<void> _toggleMcp({required bool start}) async {
    final client = widget.connection.client;
    if (client == null || _togglingMcp) return;
    setState(() => _togglingMcp = true);
    try {
      final updated =
          start ? await client.startMcpServer() : await client.stopMcpServer();
      if (!mounted) return;
      setState(() => _liveMcp = updated);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            start ? 'harrbor-mcp started.' : 'harrbor-mcp stopped.',
          ),
        ),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('MCP action failed: $err')),
      );
    } finally {
      if (mounted) setState(() => _togglingMcp = false);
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
                  'Live Usage',
                  style: TextStyle(
                    color: t.textHeading,
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.9,
                    height: 1.0,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'System overview · ${stats.hostName} · Uptime ${stats.uptimeLabel}',
                  style: TextStyle(color: t.textMuted, fontSize: 12.5),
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
              _LiveUsageCard(
                title: 'CPU',
                value: '${stats.cpuPercent.toStringAsFixed(0)}%',
                subtitle: 'Load average (1m)',
                progress: (stats.cpuPercent / 100.0).clamp(0.0, 1.0),
                sparkline: _cpuHistory.length >= 2 ? _cpuHistory : null,
              ),
              _LiveUsageCard(
                title: 'Memory',
                value: '${stats.memoryUsedGb.toStringAsFixed(1)} GB',
                subtitle: 'of ${stats.memoryTotalGb.toStringAsFixed(1)} GB RAM',
                progress: stats.memoryTotalGb == 0
                    ? 0
                    : (stats.memoryUsedGb / stats.memoryTotalGb).clamp(0.0, 1.0),
              ),
              _LiveUsageCard(
                title: 'VPS SSD',
                value: '${stats.vpsDiskUsedGb.toStringAsFixed(0)} GB',
                subtitle: 'of ${stats.vpsDiskTotalGb.toStringAsFixed(0)} GB',
                progress: stats.vpsDiskTotalGb == 0
                    ? 0
                    : (stats.vpsDiskUsedGb / stats.vpsDiskTotalGb).clamp(0.0, 1.0),
              ),
              _LiveUsageCard(
                title: 'Google Drive',
                value: '${stats.driveUsedTb.toStringAsFixed(2)} TB',
                subtitle: 'of ${stats.driveTotalTb.toStringAsFixed(1)} TB',
                progress: stats.driveTotalTb == 0
                    ? 0
                    : (stats.driveUsedTb / stats.driveTotalTb).clamp(0.0, 1.0),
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
            final liveB = _liveBackup;
            final backupTitle = liveB != null
                ? '${liveB['target_name'] ?? 'Backup target'} · ${'${liveB['provider_type'] ?? 'sftp'}'.toUpperCase()}'
                : backup.destination;
            final backupLastStatus = '${liveB?['last_status'] ?? 'never'}';
            final backupPending = liveB?['pending_run'] == true;
            final backupBadgeLabel = liveB == null
                ? 'Preview'
                : (backupPending
                    ? 'Queued'
                    : (liveB['configured'] != true
                        ? 'Not configured'
                        : (backupLastStatus == 'ok'
                            ? 'Healthy'
                            : (backupLastStatus == 'error'
                                ? 'Error'
                                : 'Pending'))));
            final backupBadgeTone = liveB == null
                ? HarrborBadgeTone.neutral
                : (backupPending
                    ? HarrborBadgeTone.warning
                    : (backupLastStatus == 'ok'
                        ? HarrborBadgeTone.healthy
                        : (backupLastStatus == 'error'
                            ? HarrborBadgeTone.error
                            : HarrborBadgeTone.warning)));
            final snapshots = (liveB?['snapshots'] is List)
                ? (liveB!['snapshots'] as List).whereType<Map>().toList()
                : const <Map>[];
            final latestSnap = snapshots.isNotEmpty
                ? '${snapshots.first['short_id'] ?? ''}'
                : '';
            final lastRunShort = liveB != null &&
                    '${liveB['last_run_at'] ?? ''}'.isNotEmpty
                ? '${liveB['last_run_at']}'.split('T').first
                : backup.lastRunLabel;
            final scheduleSubtitle = liveB != null
                ? '${liveB['schedule'] ?? 'Daily 03:00 UTC'} · Last: $lastRunShort'
                : '${backup.nextRunLabel} · ${backup.lastRunLabel}';

            final backupCard = HarrborWindowFrame(
              title: 'Backups',
              subtitle: backupTitle,
              trailing: HarrborStatusBadge(
                label: backupBadgeLabel,
                tone: backupBadgeTone,
              ),
              bodyPadding: EdgeInsets.zero,
              child: Column(
                children: [
                  HarrborSettingsRow(
                    title: 'Encryption',
                    subtitle: liveB != null
                        ? '${liveB['encryption'] ?? 'restic AES-256'}'
                        : backup.encryption,
                  ),
                  Divider(height: 1, color: t.borderSubtle),
                  HarrborSettingsRow(
                    title: 'Schedule',
                    subtitle: scheduleSubtitle,
                  ),
                  if (liveB != null) ...[
                    Divider(height: 1, color: t.borderSubtle),
                    HarrborSettingsRow(
                      title: 'Snapshots',
                      subtitle: snapshots.isEmpty
                          ? 'No snapshots recorded yet.'
                          : '${snapshots.length} stored${latestSnap.isNotEmpty ? ' · Latest $latestSnap' : ''}',
                      trailing: widget.connection.isConnected
                          ? OutlinedButton(
                              onPressed: (_triggeringBackup || backupPending)
                                  ? null
                                  : _triggerBackup,
                              child: Text(
                                backupPending
                                    ? 'Queued'
                                    : (_triggeringBackup
                                        ? 'Queuing...'
                                        : 'Back up now'),
                              ),
                            )
                          : null,
                    ),
                  ],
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

            final liveM = _liveMcp;
            final mcpAvailable = liveM?['available'] == true;
            final mcpActive = liveM?['service_active'] == true;
            final mcpBadgeLabel = liveM == null
                ? 'Preview'
                : (!mcpAvailable
                    ? 'Unavailable'
                    : (mcpActive ? 'Running' : 'Stopped'));
            final mcpBadgeTone = liveM == null
                ? HarrborBadgeTone.neutral
                : (!mcpAvailable
                    ? HarrborBadgeTone.neutral
                    : (mcpActive
                        ? HarrborBadgeTone.healthy
                        : HarrborBadgeTone.warning));
            final mcpCard = HarrborWindowFrame(
              title: 'Remote Access (MCP)',
              subtitle:
                  '${liveM?['connector_url'] ?? 'https://mcp.harrbor.com/mcp'}',
              trailing: HarrborStatusBadge(
                label: mcpBadgeLabel,
                tone: mcpBadgeTone,
              ),
              bodyPadding: EdgeInsets.zero,
              child: Column(
                children: [
                  HarrborSettingsRow(
                    title: 'Service',
                    subtitle: liveM == null
                        ? 'Sign in to inspect or control harrbor-mcp.'
                        : (!mcpAvailable
                            ? 'Control bridge unavailable on host.'
                            : '${mcpActive ? 'Accepting connections' : 'Paused (kill switch)'} · ${(liveM['active_access_tokens'] as num?)?.toInt() ?? 0} active tokens'),
                    trailing: (widget.connection.isConnected && mcpAvailable)
                        ? OutlinedButton(
                            onPressed: _togglingMcp
                                ? null
                                : () => _toggleMcp(start: !mcpActive),
                            child: Text(
                              _togglingMcp
                                  ? 'Working...'
                                  : (mcpActive ? 'Stop' : 'Start'),
                            ),
                          )
                        : null,
                  ),
                ],
              ),
            );

            if (sideBySide) {
              return Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: backupCard),
                      SizedBox(width: t.spaceMd),
                      Expanded(child: releaseCard),
                    ],
                  ),
                  SizedBox(height: t.spaceMd),
                  mcpCard,
                ],
              );
            }
            return Column(
              children: [
                backupCard,
                SizedBox(height: t.spaceMd),
                mcpCard,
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

class _LiveUsageCard extends StatelessWidget {
  const _LiveUsageCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.progress,
    this.sparkline,
  });

  final String title;
  final String value;
  final String subtitle;
  final double progress;
  final List<double>? sparkline;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return HarrborEdgeCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              color: t.textLabel,
              fontSize: 12,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.1,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                    fontFeatures: [FontFeature.tabularFigures()],
                    letterSpacing: -0.5,
                  ),
                ),
              ),
              if (sparkline != null && sparkline!.length >= 2)
                SizedBox(
                  width: 64,
                  height: 24,
                  child: CustomPaint(
                    painter: _SparklinePainter(
                      values: sparkline!,
                      color: t.brandLightest,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: t.textMuted, fontSize: 11.5),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: progress.clamp(0.0, 1.0),
              minHeight: 4,
              backgroundColor: const Color(0x14FFFFFF),
              valueColor: AlwaysStoppedAnimation<Color>(t.brandLightest),
            ),
          ),
        ],
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  const _SparklinePainter({required this.values, required this.color});

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final maxVal = values.reduce((a, b) => a > b ? a : b).clamp(10.0, 100.0);
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = (i / (values.length - 1)) * size.width;
      final y = size.height - ((values[i] / maxVal).clamp(0.0, 1.0) * size.height);
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter old) =>
      old.values != values || old.color != color;
}
