import 'package:flutter/services.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../bootstrap.dart';

/// Provider-neutral Backups sub-view opened from Settings → System.
class BackupsSheet extends StatefulWidget {
  const BackupsSheet({
    super.key,
    required this.runtime,
    this.onClose,
  });

  final HarrborRuntime runtime;
  final VoidCallback? onClose;

  @override
  State<BackupsSheet> createState() => _BackupsSheetState();
}

class _BackupsSheetState extends State<BackupsSheet> {
  static const List<(String id, String label)> _providers = [
    ('sftp', 'SFTP / Storage Box'),
    ('s3', 'S3 Compatible (AWS / R2 / MinIO)'),
    ('b2', 'Backblaze B2'),
    ('local', 'Local / NAS directory'),
    ('rest', 'Restic REST Server'),
  ];

  Map<String, dynamic>? _status;
  bool _loading = false;
  bool _saving = false;
  bool _triggering = false;
  String? _error;

  late final TextEditingController _targetNameController;
  late final TextEditingController _scheduleController;
  String _providerType = 'sftp';
  int _keepDaily = 7;
  int _keepWeekly = 4;
  int _keepMonthly = 6;

  @override
  void initState() {
    super.initState();
    _targetNameController = TextEditingController(text: 'Hetzner Storage Box');
    _scheduleController = TextEditingController(text: 'Daily 03:00 UTC');
    _loadStatus();
  }

  @override
  void dispose() {
    _targetNameController.dispose();
    _scheduleController.dispose();
    super.dispose();
  }

  Future<void> _loadStatus() async {
    final client = widget.runtime.connection.client;
    if (client == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final data = await client.fetchBackupStatus();
      if (!mounted) return;
      final retention = data['retention'] is Map
          ? Map<String, dynamic>.from(data['retention'] as Map)
          : const <String, dynamic>{};
      final rawProv = '${data['provider_type'] ?? 'sftp'}'.toLowerCase();
      setState(() {
        _status = data;
        _targetNameController.text =
            '${data['target_name'] ?? 'Hetzner Storage Box'}';
        _scheduleController.text = '${data['schedule'] ?? 'Daily 03:00 UTC'}';
        _providerType = _providers.any((p) => p.$1 == rawProv) ? rawProv : 'sftp';
        _keepDaily = (retention['daily'] as num?)?.toInt() ?? 7;
        _keepWeekly = (retention['weekly'] as num?)?.toInt() ?? 4;
        _keepMonthly = (retention['monthly'] as num?)?.toInt() ?? 6;
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = '$err';
        _loading = false;
      });
    }
  }

  Future<void> _savePolicy() async {
    final client = widget.runtime.connection.client;
    if (client == null) return;
    final name = _targetNameController.text.trim();
    if (name.isEmpty) {
      widget.runtime.notifications.show(
        title: 'Target name required',
        message: 'Enter a display name for your backup destination.',
        icon: Icons.warning_amber_outlined,
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await client.updateBackupConfig(
        targetName: name,
        providerType: _providerType,
        schedule: _scheduleController.text.trim().isEmpty
            ? 'Daily 03:00 UTC'
            : _scheduleController.text.trim(),
        keepDaily: _keepDaily,
        keepWeekly: _keepWeekly,
        keepMonthly: _keepMonthly,
      );
      await _loadStatus();
      if (!mounted) return;
      widget.runtime.notifications.show(
        title: 'Backup options saved',
        message: 'Updated $name (${_providerType.toUpperCase()}) policy.',
        icon: Icons.check_circle_outline,
      );
    } catch (err) {
      if (!mounted) return;
      widget.runtime.notifications.show(
        title: 'Could not save options',
        message: '$err',
        icon: Icons.error_outline,
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _triggerBackupNow() async {
    final client = widget.runtime.connection.client;
    if (client == null) return;
    setState(() => _triggering = true);
    try {
      await client.triggerBackupNow();
      await _loadStatus();
      if (!mounted) return;
      widget.runtime.notifications.show(
        title: 'Backup queued',
        message: 'The server will start the encrypted snapshot within a minute.',
        icon: Icons.backup_outlined,
      );
    } catch (err) {
      if (!mounted) return;
      widget.runtime.notifications.show(
        title: 'Backup request failed',
        message: '$err',
        icon: Icons.error_outline,
      );
    } finally {
      if (mounted) setState(() => _triggering = false);
    }
  }

  Future<void> _copyRestoreCommand(String shortId) async {
    final cmd = '/opt/harrbor/backups/restore-backup.sh $shortId';
    await Clipboard.setData(ClipboardData(text: cmd));
    widget.runtime.notifications.show(
      title: 'Restore command copied',
      message:
          'Restores safely to /tmp/harrbor-restore-$shortId without overwriting live databases.',
      icon: Icons.copy_outlined,
    );
  }

  String _formatDate(String iso) {
    if (iso.isEmpty) return 'Never';
    final clean = iso.replaceFirst('T', ' ');
    return clean.length >= 16 ? '${clean.substring(0, 16)} UTC' : clean;
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final isConnected = widget.runtime.connection.isConnected;
    final st = _status;
    final lastStatus = '${st?['last_status'] ?? 'never'}';
    final pendingRun = st?['pending_run'] == true;
    final configured = st?['configured'] == true;
    final snapshots = (st?['snapshots'] is List)
        ? (st!['snapshots'] as List).whereType<Map>().toList(growable: false)
        : const <Map>[];
    final included = (st?['included_items'] is List)
        ? (st!['included_items'] as List).map((e) => '$e').toList(growable: false)
        : const [
            'harrbor.db (SQLite)',
            'nextcloud.sql (MariaDB)',
            'service .env configs',
          ];

    final badgeLabel = !isConnected
        ? 'Offline'
        : (pendingRun
            ? 'Queued'
            : (!configured
                ? 'Not configured'
                : (lastStatus == 'ok'
                    ? 'Healthy'
                    : (lastStatus == 'error' ? 'Error' : 'Pending'))));
    final badgeTone = !isConnected
        ? HarrborBadgeTone.neutral
        : (pendingRun
            ? HarrborBadgeTone.warning
            : (lastStatus == 'ok'
                ? HarrborBadgeTone.healthy
                : (lastStatus == 'error'
                    ? HarrborBadgeTone.error
                    : HarrborBadgeTone.warning)));

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 26, 28, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 44),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Backups',
                  style: TextStyle(
                    color: t.textHeading,
                    fontSize: 30,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.9,
                    height: 1.0,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Provider-neutral encrypted snapshots using restic.',
                  style: TextStyle(color: t.textMuted, fontSize: 13),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 36),
              children: [
                if (!isConnected)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: HarrborEmptyState(
                      icon: Icons.cloud_off_outlined,
                      title: 'Server offline',
                      message:
                          'Sign in to view live backup status, manage target options, or queue a snapshot.',
                    ),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(color: t.statusError, fontSize: 12.5),
                    ),
                  ),

                // Status card
                HarrborGroupedCard(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            spacing: 10,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            alignment: WrapAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${st?['target_name'] ?? _targetNameController.text}',
                                    style: TextStyle(
                                      color: t.textTitle,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${_providerType.toUpperCase()} · ${st?['encryption'] ?? 'restic AES-256'}',
                                    style: TextStyle(
                                      color: t.textMuted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                              HarrborStatusBadge(
                                label: badgeLabel,
                                tone: badgeTone,
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if ('${st?['repository_masked'] ?? ''}'.isNotEmpty)
                            Text(
                              'Destination: ${st!['repository_masked']}',
                              style: TextStyle(
                                color: t.textLabel,
                                fontSize: 12,
                                fontFamily: 'monospace',
                              ),
                            ),
                          const SizedBox(height: 4),
                          Text(
                            'Last backup: ${_formatDate('${st?['last_run_at'] ?? ''}')}',
                            style: TextStyle(color: t.textLabel, fontSize: 12),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Includes: ${included.join(' · ')}',
                            style: TextStyle(color: t.textMuted, fontSize: 12),
                          ),
                          if (st?['last_error'] != null &&
                              '${st!['last_error']}'.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              '${st['last_error']}',
                              style: TextStyle(
                                color: t.statusError,
                                fontSize: 12,
                              ),
                            ),
                          ],
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                key: const ValueKey('backup_run_now_btn'),
                                onPressed: (!isConnected ||
                                        _triggering ||
                                        pendingRun)
                                    ? null
                                    : _triggerBackupNow,
                                icon: const Icon(Icons.backup_outlined, size: 17),
                                label: Text(
                                  pendingRun
                                      ? 'Queued'
                                      : (_triggering
                                          ? 'Queuing...'
                                          : 'Back up now'),
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: (!isConnected || _loading)
                                    ? null
                                    : _loadStatus,
                                icon: const Icon(Icons.refresh, size: 17),
                                label: Text(_loading ? 'Refreshing...' : 'Refresh'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Generic provider & retention options
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                  child: Text(
                    'TARGET & RETENTION',
                    style: TextStyle(
                      color: t.textLabel,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                HarrborGroupedCard(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextField(
                            key: const ValueKey('backup_target_name_field'),
                            controller: _targetNameController,
                            decoration: const InputDecoration(
                              labelText: 'Target display name',
                              hintText: 'e.g. Hetzner Storage Box, Home NAS',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          DropdownButtonFormField<String>(
                            key: const ValueKey('backup_provider_dropdown'),
                            initialValue: _providerType,
                            decoration: const InputDecoration(
                              labelText: 'Storage provider',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                            items: [
                              for (final (id, label) in _providers)
                                DropdownMenuItem(value: id, child: Text(label)),
                            ],
                            onChanged: (v) {
                              if (v != null) setState(() => _providerType = v);
                            },
                          ),
                          const SizedBox(height: 12),
                          TextField(
                            controller: _scheduleController,
                            decoration: const InputDecoration(
                              labelText: 'Schedule label',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 12,
                            runSpacing: 10,
                            children: [
                              _RetentionStepper(
                                label: 'Daily',
                                value: _keepDaily,
                                onChanged: (v) => setState(() => _keepDaily = v),
                              ),
                              _RetentionStepper(
                                label: 'Weekly',
                                value: _keepWeekly,
                                onChanged: (v) => setState(() => _keepWeekly = v),
                              ),
                              _RetentionStepper(
                                label: 'Monthly',
                                value: _keepMonthly,
                                onChanged: (v) => setState(() => _keepMonthly = v),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Repository credentials and encryption passphrase stay strictly in /opt/harrbor/backups/.env on your server — never stored in the app.',
                            style: TextStyle(color: t.textMuted, fontSize: 11.5),
                          ),
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: FilledButton(
                              key: const ValueKey('backup_save_options_btn'),
                              onPressed: (!isConnected || _saving)
                                  ? null
                                  : _savePolicy,
                              child: Text(_saving ? 'Saving...' : 'Save options'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Snapshots & Restore
                Padding(
                  padding: const EdgeInsets.fromLTRB(6, 0, 6, 8),
                  child: Text(
                    'SNAPSHOTS & RESTORE',
                    style: TextStyle(
                      color: t.textLabel,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                HarrborGroupedCard(
                  children: [
                    if (snapshots.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          isConnected
                              ? 'No snapshots found yet.'
                              : 'Connect to the server to list snapshots.',
                          style: TextStyle(color: t.textMuted, fontSize: 13),
                        ),
                      )
                    else
                      for (final snap in snapshots)
                        HarrborSettingsRow(
                          title: '${snap['short_id'] ?? 'snapshot'}',
                          subtitle:
                              '${_formatDate('${snap['time'] ?? ''}')} · ${snap['hostname'] ?? 'server'}',
                          trailing: OutlinedButton.icon(
                            onPressed: () =>
                                _copyRestoreCommand('${snap['short_id'] ?? 'latest'}'),
                            icon: const Icon(Icons.restore, size: 16),
                            label: const Text('Restore command'),
                          ),
                        ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RetentionStepper extends StatelessWidget {
  const _RetentionStepper({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0x0DFFFFFF),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(color: t.textLabel, fontSize: 12),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: value > 1 ? () => onChanged(value - 1) : null,
            icon: const Icon(Icons.remove, size: 15),
          ),
          Text(
            '$value',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: value < 365 ? () => onChanged(value + 1) : null,
            icon: const Icon(Icons.add, size: 15),
          ),
        ],
      ),
    );
  }
}
