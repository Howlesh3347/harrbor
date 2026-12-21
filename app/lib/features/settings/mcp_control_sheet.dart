import 'package:flutter/services.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../bootstrap.dart';

/// Remote Access (MCP) control sub-view opened from Settings → System.
class McpControlSheet extends StatefulWidget {
  const McpControlSheet({
    super.key,
    required this.runtime,
    this.onClose,
  });

  final HarrborRuntime runtime;
  final VoidCallback? onClose;

  @override
  State<McpControlSheet> createState() => _McpControlSheetState();
}

class _McpControlSheetState extends State<McpControlSheet> {
  static const List<(int hours, String label)> _ttlOptions = [
    (1, '1 hour'),
    (24, '24 hours'),
    (168, '7 days'),
    (720, '30 days'),
  ];

  Map<String, dynamic>? _status;
  Map<String, dynamic>? _generatedToken;
  bool _loading = false;
  bool _busyService = false;
  bool _generating = false;
  String? _revokingId;
  String? _error;

  late final TextEditingController _labelController;
  int _ttlHours = 24;

  @override
  void initState() {
    super.initState();
    _labelController = TextEditingController();
    _loadStatus();
  }

  @override
  void dispose() {
    _labelController.dispose();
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
      final data = await client.fetchMcpStatus();
      if (!mounted) return;
      setState(() {
        _status = data;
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

  Future<void> _toggleService({required bool start}) async {
    final client = widget.runtime.connection.client;
    if (client == null) return;
    setState(() => _busyService = true);
    try {
      final data =
          start ? await client.startMcpServer() : await client.stopMcpServer();
      if (!mounted) return;
      setState(() {
        _status = data;
        _busyService = false;
      });
      widget.runtime.notifications.show(
        title: start ? 'MCP server started' : 'MCP server stopped',
        message: start
            ? 'harrbor-mcp is accepting connections at mcp.harrbor.com.'
            : 'Kill switch active. Remote MCP connections are paused.',
        icon: start ? Icons.play_arrow_outlined : Icons.stop_circle_outlined,
      );
    } catch (err) {
      if (!mounted) return;
      setState(() => _busyService = false);
      widget.runtime.notifications.show(
        title: start ? 'Could not start MCP' : 'Could not stop MCP',
        message: '$err',
        icon: Icons.error_outline,
      );
    }
  }

  Future<void> _confirmRevokeAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Revoke all MCP tokens?'),
        content: const Text(
          'This immediately invalidates all OAuth sessions, refresh tokens, and generated connection tokens.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Revoke all'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final client = widget.runtime.connection.client;
    if (client == null) return;
    setState(() => _busyService = true);
    try {
      final data = await client.revokeAllMcpTokens();
      if (!mounted) return;
      setState(() {
        _status = data;
        _generatedToken = null;
        _busyService = false;
      });
      widget.runtime.notifications.show(
        title: 'All MCP tokens revoked',
        message: 'Active clients must re-authenticate to reconnect.',
        icon: Icons.lock_reset_outlined,
      );
    } catch (err) {
      if (!mounted) return;
      setState(() => _busyService = false);
      widget.runtime.notifications.show(
        title: 'Revoke failed',
        message: '$err',
        icon: Icons.error_outline,
      );
    }
  }

  Future<void> _generateToken() async {
    final client = widget.runtime.connection.client;
    if (client == null) return;
    final label = _labelController.text.trim().isEmpty
        ? 'Connection token'
        : _labelController.text.trim();
    setState(() => _generating = true);
    try {
      final created = await client.createMcpConnectionToken(
        label: label,
        ttlHours: _ttlHours,
      );
      if (!mounted) return;
      _labelController.clear();
      setState(() {
        _generatedToken = created;
        _generating = false;
      });
      await _loadStatus();
      if (!mounted) return;
      widget.runtime.notifications.show(
        title: 'Connection token created',
        message: 'Copy the token now. It is shown only once.',
        icon: Icons.key_outlined,
      );
    } catch (err) {
      if (!mounted) return;
      setState(() => _generating = false);
      widget.runtime.notifications.show(
        title: 'Could not generate token',
        message: '$err',
        icon: Icons.error_outline,
      );
    }
  }

  Future<void> _revokeToken(String tokenId, String label) async {
    final client = widget.runtime.connection.client;
    if (client == null) return;
    setState(() => _revokingId = tokenId);
    try {
      await client.revokeMcpConnectionToken(tokenId);
      if (!mounted) return;
      setState(() => _revokingId = null);
      await _loadStatus();
      if (!mounted) return;
      widget.runtime.notifications.show(
        title: 'Token revoked',
        message: '"$label" can no longer access /mcp.',
        icon: Icons.block_outlined,
      );
    } catch (err) {
      if (!mounted) return;
      setState(() => _revokingId = null);
      widget.runtime.notifications.show(
        title: 'Could not revoke token',
        message: '$err',
        icon: Icons.error_outline,
      );
    }
  }

  Future<void> _copyText(String text, String title, String message) async {
    await Clipboard.setData(ClipboardData(text: text));
    widget.runtime.notifications.show(
      title: title,
      message: message,
      icon: Icons.copy_outlined,
    );
  }

  String _formatEpoch(dynamic rawEpoch) {
    final sec = (rawEpoch as num?)?.toInt();
    if (sec == null || sec <= 0) return '—';
    final dt = DateTime.fromMillisecondsSinceEpoch(sec * 1000, isUtc: true);
    final iso = dt.toIso8601String().replaceFirst('T', ' ');
    return iso.length >= 16 ? '${iso.substring(0, 16)} UTC' : iso;
  }

  String _formatIsoShort(String iso) {
    if (iso.isEmpty) return '—';
    final clean = iso.replaceFirst('T', ' ');
    if (clean.length >= 19) return clean.substring(11, 19);
    return clean;
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final isConnected = widget.runtime.connection.isConnected;
    final st = _status;
    final available = st?['available'] == true;
    final active = st?['service_active'] == true;
    final connectorUrl = '${st?['connector_url'] ?? 'https://mcp.harrbor.com/mcp'}';
    final authConfigured = st?['auth_configured'] == true;
    final registeredClients = (st?['registered_clients'] as num?)?.toInt() ?? 0;
    final activeAccessTokens = (st?['active_access_tokens'] as num?)?.toInt() ?? 0;
    final startedAt = '${st?['started_at'] ?? ''}';
    final tokens = (st?['connection_tokens'] is List)
        ? (st!['connection_tokens'] as List).whereType<Map>().toList(growable: false)
        : const <Map>[];
    final auditEntries = (st?['recent_audit'] is List)
        ? (st!['recent_audit'] as List).whereType<Map>().toList(growable: false)
        : const <Map>[];

    final badgeLabel = !isConnected
        ? 'Offline'
        : (!available
            ? (st == null && _loading ? 'Loading' : 'Unavailable')
            : (active ? 'Running' : 'Stopped'));
    final badgeTone = !isConnected
        ? HarrborBadgeTone.neutral
        : (!available
            ? HarrborBadgeTone.neutral
            : (active ? HarrborBadgeTone.healthy : HarrborBadgeTone.warning));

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
                  'Remote Access (MCP)',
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
                  'Control harrbor-mcp on harrbor-oci, issue connection tokens, and review activity.',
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
                          'Sign in to manage harrbor-mcp, generate connection tokens, or inspect audit logs.',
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

                // Service & Kill Switch card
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
                                    'harrbor-mcp service',
                                    style: TextStyle(
                                      color: t.textTitle,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Streamable HTTP · OAuth 2.1 + Bearer tokens',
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
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              SelectableText(
                                connectorUrl,
                                style: TextStyle(
                                  color: t.textLabel,
                                  fontSize: 12.5,
                                  fontFamily: 'monospace',
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () => _copyText(
                                  connectorUrl,
                                  'Endpoint copied',
                                  'Paste this URL in claude.ai or any MCP client.',
                                ),
                                icon: const Icon(Icons.copy_outlined, size: 14),
                                label: const Text('Copy URL'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Auth: ${authConfigured ? 'Password + TOTP' : 'Not configured'} · Active tokens: $activeAccessTokens · OAuth clients: $registeredClients',
                            style: TextStyle(color: t.textLabel, fontSize: 12),
                          ),
                          if (startedAt.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Started: $startedAt',
                              style: TextStyle(color: t.textMuted, fontSize: 12),
                            ),
                          ],
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              if (active)
                                FilledButton.icon(
                                  key: const ValueKey('mcp_stop_btn'),
                                  style: FilledButton.styleFrom(
                                    backgroundColor: t.statusError,
                                    foregroundColor: Colors.white,
                                  ),
                                  onPressed: (!isConnected || !available || _busyService)
                                      ? null
                                      : () => _toggleService(start: false),
                                  icon: const Icon(Icons.stop_circle_outlined, size: 17),
                                  label: Text(_busyService ? 'Stopping...' : 'Stop MCP'),
                                )
                              else
                                FilledButton.icon(
                                  key: const ValueKey('mcp_start_btn'),
                                  onPressed: (!isConnected || !available || _busyService)
                                      ? null
                                      : () => _toggleService(start: true),
                                  icon: const Icon(Icons.play_arrow_outlined, size: 17),
                                  label: Text(_busyService ? 'Starting...' : 'Start MCP'),
                                ),
                              OutlinedButton.icon(
                                key: const ValueKey('mcp_revoke_all_btn'),
                                onPressed: (!isConnected || !available || _busyService)
                                    ? null
                                    : _confirmRevokeAll,
                                icon: const Icon(Icons.lock_reset_outlined, size: 17),
                                label: const Text('Revoke all tokens'),
                              ),
                              OutlinedButton.icon(
                                onPressed: (!isConnected || _loading) ? null : _loadStatus,
                                icon: const Icon(Icons.refresh, size: 17),
                                label: const Text('Refresh'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 22),
                Text(
                  'CONNECTION TOKENS',
                  style: TextStyle(
                    color: t.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(height: 8),

                HarrborGroupedCard(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Generate a Bearer token for CLI or custom MCP clients. Claude.ai uses OAuth 2.1 automatically.',
                            style: TextStyle(color: t.textMuted, fontSize: 12.5),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              SizedBox(
                                width: 260,
                                child: TextField(
                                  key: const ValueKey('mcp_token_label_field'),
                                  controller: _labelController,
                                  maxLength: 60,
                                  decoration: const InputDecoration(
                                    labelText: 'Label',
                                    hintText: 'e.g. Claude Code, MCP Inspector',
                                    counterText: '',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              SizedBox(
                                width: 185,
                                child: DropdownButtonFormField<int>(
                                  key: const ValueKey('mcp_token_ttl_dropdown'),
                                  initialValue: _ttlHours,
                                  isDense: true,
                                  isExpanded: true,
                                  decoration: const InputDecoration(
                                    labelText: 'Expiry',
                                    border: OutlineInputBorder(),
                                  ),
                                  items: [
                                    for (final opt in _ttlOptions)
                                      DropdownMenuItem<int>(
                                        value: opt.$1,
                                        child: Text(opt.$2),
                                      ),
                                  ],
                                  onChanged: (val) {
                                    if (val != null) setState(() => _ttlHours = val);
                                  },
                                ),
                              ),
                              FilledButton.icon(
                                key: const ValueKey('mcp_generate_token_btn'),
                                onPressed: (!isConnected || !available || _generating)
                                    ? null
                                    : _generateToken,
                                icon: const Icon(Icons.key_outlined, size: 17),
                                label: Text(_generating ? 'Generating...' : 'Generate token'),
                              ),
                            ],
                          ),
                          if (_generatedToken != null) ...[
                            const SizedBox(height: 16),
                            Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: t.brandLightest.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(color: t.brandLightest.withValues(alpha: 0.45)),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    'Token generated (${_generatedToken!['label']})',
                                    style: TextStyle(
                                      color: t.textTitle,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  SelectableText(
                                    '${_generatedToken!['token']}',
                                    style: TextStyle(
                                      color: t.textHeading,
                                      fontSize: 12,
                                      fontFamily: 'monospace',
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'Shown once. Save it now or revoke it below anytime.',
                                    style: TextStyle(color: t.textMuted, fontSize: 11.5),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      FilledButton.icon(
                                        key: const ValueKey('mcp_copy_generated_token'),
                                        onPressed: () => _copyText(
                                          '${_generatedToken!['token']}',
                                          'Token copied',
                                          'Store this securely; it will not be shown again.',
                                        ),
                                        icon: const Icon(Icons.copy_outlined, size: 16),
                                        label: const Text('Copy token'),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: () => _copyText(
                                          'Authorization: Bearer ${_generatedToken!['token']}',
                                          'Header copied',
                                          'Authorization header ready to paste.',
                                        ),
                                        icon: const Icon(Icons.http_outlined, size: 16),
                                        label: const Text('Copy Bearer header'),
                                      ),
                                      TextButton(
                                        onPressed: () => setState(() => _generatedToken = null),
                                        child: const Text('Dismiss'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                          const SizedBox(height: 16),
                          Divider(height: 1, color: t.borderSubtle),
                          const SizedBox(height: 10),
                          if (tokens.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Text(
                                'No connection tokens issued yet.',
                                style: TextStyle(color: t.textMuted, fontSize: 12.5),
                              ),
                            )
                          else
                            for (var i = 0; i < tokens.length; i++) ...[
                              if (i > 0) Divider(height: 1, color: t.borderSubtle),
                              Padding(
                                padding: const EdgeInsets.symmetric(vertical: 10),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${tokens[i]['label'] ?? 'Connection token'}',
                                            style: TextStyle(
                                              color: t.textTitle,
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'ID: ${tokens[i]['id']} · Expires: ${_formatEpoch(tokens[i]['expires_at'])}',
                                            style: TextStyle(
                                              color: t.textMuted,
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    HarrborStatusBadge(
                                      label: tokens[i]['revoked'] == true
                                          ? 'Revoked'
                                          : (tokens[i]['active'] == true ? 'Active' : 'Expired'),
                                      tone: tokens[i]['active'] == true
                                          ? HarrborBadgeTone.healthy
                                          : HarrborBadgeTone.neutral,
                                    ),
                                    if (tokens[i]['active'] == true) ...[
                                      const SizedBox(width: 8),
                                      OutlinedButton(
                                        onPressed: _revokingId == '${tokens[i]['id']}'
                                            ? null
                                            : () => _revokeToken(
                                                  '${tokens[i]['id']}',
                                                  '${tokens[i]['label'] ?? 'token'}',
                                                ),
                                        child: Text(
                                          _revokingId == '${tokens[i]['id']}'
                                              ? 'Revoking...'
                                              : 'Revoke',
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                        ],
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 22),
                Text(
                  'AUDIT LOG',
                  style: TextStyle(
                    color: t.textMuted,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(height: 8),

                HarrborGroupedCard(
                  children: [
                    if (auditEntries.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          'No tool calls recorded yet.',
                          style: TextStyle(color: t.textMuted, fontSize: 12.5),
                        ),
                      )
                    else
                      for (var i = 0; i < auditEntries.length; i++) ...[
                        if (i > 0) Divider(height: 1, color: t.borderSubtle),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _formatIsoShort('${auditEntries[i]['ts'] ?? ''}'),
                                style: TextStyle(
                                  color: t.textMuted,
                                  fontSize: 11.5,
                                  fontFamily: 'monospace',
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${auditEntries[i]['tool'] ?? ''}',
                                      style: TextStyle(
                                        color: t.textTitle,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    if ('${auditEntries[i]['args'] ?? ''}'.isNotEmpty)
                                      Text(
                                        '${auditEntries[i]['args']}',
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: t.textMuted,
                                          fontSize: 11.5,
                                          fontFamily: 'monospace',
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              HarrborStatusBadge(
                                label: auditEntries[i]['ok'] == true
                                    ? (auditEntries[i]['exit_code'] != null
                                        ? 'exit ${auditEntries[i]['exit_code']}'
                                        : 'OK')
                                    : 'Error',
                                tone: auditEntries[i]['ok'] == true
                                    ? HarrborBadgeTone.healthy
                                    : HarrborBadgeTone.error,
                              ),
                            ],
                          ),
                        ),
                      ],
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
