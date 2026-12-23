import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bootstrap.dart';
import '../settings_page.dart';

/// Server connection, module checks and a copy of all settings.
class AdvancedPage extends StatefulWidget {
  const AdvancedPage({super.key, required this.runtime, this.beside = false});

  final HarrborRuntime runtime;
  final bool beside;

  @override
  State<AdvancedPage> createState() => _AdvancedPageState();
}

class _AdvancedPageState extends State<AdvancedPage> {
  late final _serverUrlController = TextEditingController(
    text: widget.runtime.connection.config.baseUrl,
  );
  late final _apiTokenController = TextEditingController(
    text: widget.runtime.connection.config.apiToken,
  );
  Map<String, ModuleHealthReport> _healthReports = {};
  bool _checkingHealth = false;
  bool _testingServer = false;
  bool _syncingServer = false;

  @override
  void dispose() {
    _serverUrlController.dispose();
    _apiTokenController.dispose();
    super.dispose();
  }

  Future<void> _runHealthChecks() async {
    setState(() => _checkingHealth = true);
    final reports = await widget.runtime.registry.runAllHealthChecks();
    if (!mounted) return;
    setState(() {
      _healthReports = {for (final r in reports) r.moduleId: r};
      _checkingHealth = false;
    });
  }

  Future<void> _copySnapshot() async {
    await Clipboard.setData(
      ClipboardData(text: widget.runtime.settings.toJsonString()),
    );
    widget.runtime.notifications.show(
      title: 'Snapshot copied',
      message: 'Settings JSON copied to clipboard.',
      icon: Icons.copy_outlined,
    );
  }

  Future<void> _testServerConnection() async {
    final url = _serverUrlController.text.trim();
    final token = _apiTokenController.text.trim();
    widget.runtime.settings.setShared<String>(
      HarrborSettingKeys.syncServerUrl,
      url,
    );
    setState(() => _testingServer = true);
    final config = HarrborServerConfig(baseUrl: url, apiToken: token);
    final health = await HarrborApiClient(config: config).checkHealth();
    widget.runtime.connection.updateConfig(config, health: health);
    if (!mounted) return;
    setState(() => _testingServer = false);
    if (health.ok) {
      widget.runtime.notifications.show(
        title: 'Connected',
        message: 'harrbor-api v${health.version} is online.',
        icon: Icons.cloud_done_outlined,
      );
    }
  }

  Future<void> _pushPreferencesToServer() async {
    setState(() => _syncingServer = true);
    try {
      final config = HarrborServerConfig(
        baseUrl: _serverUrlController.text.trim(),
        apiToken: _apiTokenController.text.trim(),
      );
      final client = HarrborApiClient(config: config);
      await client.pushSettings(widget.runtime.settings);
      final health = await client.checkHealth();
      widget.runtime.connection.updateConfig(config, health: health);
      if (!mounted) return;
      widget.runtime.notifications.show(
        title: 'Preferences synced',
        message: 'Saved look and module settings to harrbor-api.',
        icon: Icons.sync_rounded,
      );
    } catch (err) {
      if (!mounted) return;
      widget.runtime.notifications.show(
        title: 'Sync failed',
        message: '$err',
        icon: Icons.error_outline,
      );
    } finally {
      if (mounted) setState(() => _syncingServer = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return ListenableBuilder(
      listenable: widget.runtime.connection,
      builder: (context, _) {
        final health = widget.runtime.connection.health;
        final failing = _healthReports.values
            .where((r) => r.status != ModuleHealthStatus.healthy)
            .toList();
        return SettingsPageBody(
          title: SettingsPage.advanced.title,
          beside: widget.beside,
          children: [
            SettingsGroup(
              title: 'Server connection',
              trailing: HarrborStatusBadge(
                label: health == null
                    ? 'Not connected'
                    : (health.ok ? 'Connected (v${health.version})' : 'Offline'),
                tone: health == null
                    ? HarrborBadgeTone.neutral
                    : (health.ok ? HarrborBadgeTone.healthy : HarrborBadgeTone.error),
              ),
              children: [
                SettingsBlock(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      HarrborField(
                        key: const ValueKey('sync_server_url_field'),
                        controller: _serverUrlController,
                        label: 'Server address',
                        hint: 'https://',
                        keyboardType: TextInputType.url,
                      ),
                      const SizedBox(height: 12),
                      HarrborField(
                        key: const ValueKey('sync_api_token_field'),
                        controller: _apiTokenController,
                        label: 'Access token (this device only)',
                        obscure: true,
                      ),
                      if (health != null && !health.ok && health.errorMessage != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            health.errorMessage!,
                            style: TextStyle(color: t.statusError, fontSize: 12),
                          ),
                        ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          HarrborButton(
                            key: const ValueKey('test_server_connection'),
                            label: 'Test connection',
                            icon: Icons.wifi_tethering,
                            busy: _testingServer,
                            onPressed: _testServerConnection,
                          ),
                          HarrborButton(
                            key: const ValueKey('push_server_settings'),
                            label: 'Sync settings now',
                            icon: Icons.cloud_upload_outlined,
                            busy: _syncingServer,
                            onPressed: _pushPreferencesToServer,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            SettingsGroup(
              children: [
                HarrborSettingsRow(
                  icon: Icons.health_and_safety_outlined,
                  title: 'Module checks',
                  subtitle: _healthReports.isEmpty
                      ? 'Check that every module works.'
                      : failing.isEmpty
                          ? 'All ${_healthReports.length} modules are healthy.'
                          : failing.map((r) => r.summary).join(' '),
                  trailing: HarrborButton(
                    key: const ValueKey('run_health_checks'),
                    label: 'Run checks',
                    busy: _checkingHealth,
                    onPressed: _runHealthChecks,
                  ),
                ),
                HarrborSettingsRow(
                  icon: Icons.copy_outlined,
                  title: 'Copy all settings',
                  subtitle: 'Puts every setting on the clipboard as text.',
                  trailing: HarrborButton(label: 'Copy', onPressed: _copySnapshot),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
