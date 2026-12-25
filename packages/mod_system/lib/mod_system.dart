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
  String get displayName => 'Live Usage';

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
  /// Starts with what it showed last, so it never opens empty.
  late final LastKnown _known = widget.connection.lastKnown;
  late SystemTelemetrySnapshot? _liveStats = _known.get('system_stats');
  late List<UmbrelReleaseEntry>? _liveReleases = _known.get('system_releases');
  late List<HarrborConsoleLogEntry>? _liveLogs = _known.get('system_logs');
  late Map<String, dynamic>? _liveBackup = _known.get('system_backup');
  late Map<String, dynamic>? _liveMcp = _known.get('system_mcp');
  late final List<double> _cpuHistory =
      _known.get('system_cpu') ?? _known.keep('system_cpu', <double>[]);
  bool _loading = false;
  bool _triggeringBackup = false;
  bool _togglingMcp = false;

  @override
  void initState() {
    super.initState();
    widget.connection.addListener(_onConnectionChanged);
    _meters.start();
    _details.start();
  }

  /// Meters move while you watch; logs, releases and backups change slowly.
  late final _meters =
      HarrborPoller(every: const Duration(seconds: 3), run: _loadMeters);
  late final _details =
      HarrborPoller(every: const Duration(seconds: 30), run: _refreshIfConnected);

  @override
  void dispose() {
    widget.connection.removeListener(_onConnectionChanged);
    _meters.dispose();
    _details.dispose();
    super.dispose();
  }

  void _onConnectionChanged() {
    _meters.now();
    _details.now();
  }

  String _formatUptime(int seconds) {
    final days = seconds ~/ 86400;
    final hours = (seconds % 86400) ~/ 3600;
    final mins = (seconds % 3600) ~/ 60;
    if (days > 0) return '${days}d ${hours}h';
    if (hours > 0) return '${hours}h ${mins}m';
    return '${mins}m';
  }

  Future<void> _loadMeters() async {
    final client = widget.connection.client;
    if (client == null) return;
    final tJson = await client.fetchTelemetry();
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
    _known.keep('system_stats', liveStats);
    if (!mounted) return;
    setState(() {
      _liveStats = liveStats;
      _cpuHistory.add(liveStats.cpuPercent);
      if (_cpuHistory.length > 40) _cpuHistory.removeAt(0);
    });
  }

  Future<void> _refreshIfConnected() async {
    final client = widget.connection.client;
    if (client == null) return;
    if (mounted) setState(() => _loading = _liveLogs == null);
    try {
      final results = await Future.wait([
        client.fetchUmbrelReleases(),
        client.fetchLogs(),
        client.fetchBackupStatus().catchError((_) => <String, dynamic>{}),
        client.fetchMcpStatus().catchError((_) => <String, dynamic>{}),
      ]);
      final rList = results[0] as List<Map<String, dynamic>>;
      final lList = results[1] as List<Map<String, dynamic>>;
      final bJson = results[2] as Map<String, dynamic>;
      final mJson = results[3] as Map<String, dynamic>;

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

      _known
        ..keep('system_releases', liveReleases)
        ..keep('system_logs', liveLogs);
      if (bJson.isNotEmpty) _known.keep('system_backup', bJson);
      if (mJson.isNotEmpty) _known.keep('system_mcp', mJson);
      if (!mounted) return;
      setState(() {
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
      showHarrborToast(
        context,
        title: 'Backup queued',
        message: 'It starts within a minute.',
        icon: Icons.backup_outlined,
      );
    } catch (err) {
      if (!mounted) return;
      showHarrborToast(
        context,
        title: 'Could not queue backup',
        message: '$err',
        icon: Icons.error_outline,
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
      setState(() => _liveMcp = _known.keep('system_mcp', updated));
      showHarrborToast(
        context,
        title: start ? 'Remote access is on' : 'Remote access is off',
        icon: Icons.hub_outlined,
      );
    } catch (err) {
      if (!mounted) return;
      showHarrborToast(
        context,
        title: 'Could not change remote access',
        message: '$err',
        icon: Icons.error_outline,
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

    return LayoutBuilder(
      builder: (context, box) => HarrborPage(
      padding: HarrborWindow.contentPadding(box.maxWidth).copyWith(bottom: 36),
      children: [
        HarrborWindowHeader(
          title: 'Live Usage',
          subtitle:
              'System overview · ${stats.hostName} · Uptime ${stats.uptimeLabel}',
          trailing: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              HarrborStatusBadge(
                label: stats.dataModeLabel,
                tone: stats.dataModeLabel == 'Live'
                    ? HarrborBadgeTone.healthy
                    : HarrborBadgeTone.neutral,
              ),
              if (widget.connection.isConnected)
                HarrborIconButton(
                  label: 'Refresh',
                  onPressed: _loading ? null : _onConnectionChanged,
                  icon: Icons.refresh_rounded,
                ),
            ],
          ),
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
                subtitle: 'Last 3 seconds',
                progress: stats.cpuPercent / 100,
                visual: _cpuHistory.length >= 2
                    ? HarrborMeterVisual.trend
                    : HarrborMeterVisual.bar,
                history: List.of(_cpuHistory),
              ),
              HarrborMetricGaugeCard(
                title: 'Memory',
                value: '${stats.memoryUsedGb.toStringAsFixed(1)} GB',
                subtitle: 'of ${stats.memoryTotalGb.toStringAsFixed(1)} GB RAM',
                progress: stats.memoryTotalGb == 0
                    ? 0
                    : (stats.memoryUsedGb / stats.memoryTotalGb).clamp(0.0, 1.0),
              ),
              HarrborMetricGaugeCard(
                title: 'Server disk',
                value: '${stats.vpsDiskUsedGb.toStringAsFixed(0)} GB',
                subtitle: 'of ${stats.vpsDiskTotalGb.toStringAsFixed(0)} GB',
                progress: stats.vpsDiskTotalGb == 0
                    ? 0
                    : (stats.vpsDiskUsedGb / stats.vpsDiskTotalGb).clamp(0.0, 1.0),
                visual: HarrborMeterVisual.ring,
              ),
              HarrborMetricGaugeCard(
                title: 'Google Drive',
                value: '${stats.driveUsedTb.toStringAsFixed(2)} TB',
                subtitle: 'of ${stats.driveTotalTb.toStringAsFixed(1)} TB',
                progress: stats.driveTotalTb == 0
                    ? 0
                    : (stats.driveUsedTb / stats.driveTotalTb).clamp(0.0, 1.0),
                visual: HarrborMeterVisual.ring,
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
            showHarrborToast(
              context,
              title: 'Logs copied',
              icon: Icons.copy_rounded,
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

            final backupCard = HarrborSectionCard(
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
                          ? HarrborButton(
                              label: backupPending ? 'Queued' : 'Back up now',
                              busy: _triggeringBackup,
                              onPressed: backupPending ? null : _triggerBackup,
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

            final releaseCard = HarrborSectionCard(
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
            final mcpCard = HarrborSectionCard(
              title: 'Remote access',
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
                        ? HarrborButton(
                            label: mcpActive ? 'Turn off' : 'Turn on',
                            busy: _togglingMcp,
                            onPressed: () => _toggleMcp(start: !mcpActive),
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
    ),
    );
  }
}
