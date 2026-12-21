import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../bootstrap.dart';
import '../../services/app_launcher.dart';
import '../hub/hub_screen.dart';
import 'backups_sheet.dart';
import 'mcp_control_sheet.dart';

enum _SettingsTab {
  all('All'),
  look('Look'),
  modules('Modules'),
  apps('Apps'),
  sync('Storage & Sync'),
  system('System');

  const _SettingsTab(this.label);
  final String label;
}

/// UmbrelOS 2.0 two-column Settings sheet with profile column, live meters,
/// pinned capsule tab bar + search, grouped white-4% lists, custom Desktop &
/// Android app installer/launcher manager, wallpaper gallery, sync, and updates.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.runtime,
    required this.previewDevice,
    required this.applyAsDeviceOverride,
    required this.displayName,
    required this.greetingMode,
    required this.customGreeting,
    required this.brandMarkId,
    required this.wallpaperId,
    required this.glassStyle,
    required this.layout,
    required this.liteMode,
    required this.bootAnimation,
    required this.onPreviewDeviceChanged,
    required this.onApplyScopeChanged,
    required this.onDisplayNameChanged,
    required this.onGreetingModeChanged,
    required this.onCustomGreetingChanged,
    required this.onBrandMarkChanged,
    required this.onWallpaperChanged,
    required this.onGlassStyleChanged,
    required this.onLayoutChanged,
    required this.onBootAnimationChanged,
    required this.onPreviewBootAnimation,
    required this.onLaunchApp,
    this.onOpenCustomise,
    this.onOpenSignIn,
  });

  final HarrborRuntime runtime;
  final DeviceKind previewDevice;
  final bool applyAsDeviceOverride;
  final String displayName;
  final HubGreetingMode greetingMode;
  final String customGreeting;
  final String brandMarkId;
  final String wallpaperId;
  final String glassStyle;
  final HubLauncherLayout layout;
  final bool liteMode;
  final bool bootAnimation;
  final ValueChanged<DeviceKind> onPreviewDeviceChanged;
  final ValueChanged<bool> onApplyScopeChanged;
  final ValueChanged<String> onDisplayNameChanged;
  final ValueChanged<HubGreetingMode> onGreetingModeChanged;
  final ValueChanged<String> onCustomGreetingChanged;
  final ValueChanged<String> onBrandMarkChanged;
  final ValueChanged<String> onWallpaperChanged;
  final ValueChanged<String> onGlassStyleChanged;
  final ValueChanged<HubLauncherLayout> onLayoutChanged;
  final ValueChanged<bool> onBootAnimationChanged;
  final VoidCallback onPreviewBootAnimation;
  final ValueChanged<InstalledAppEntry> onLaunchApp;
  final VoidCallback? onOpenCustomise;
  final VoidCallback? onOpenSignIn;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  _SettingsTab _tab = _SettingsTab.all;
  String _query = '';
  bool _advancedExpanded = false;
  late final TextEditingController _searchController;
  late final FocusNode _searchFocusNode;
  late final TextEditingController _nameController;
  late final TextEditingController _customGreetingController;
  late final TextEditingController _serverUrlController;
  late final TextEditingController _apiTokenController;
  Map<String, ModuleHealthReport> _healthReports = {};
  bool _checkingHealth = false;
  bool _testingServer = false;
  bool _syncingServer = false;
  Map<String, dynamic>? _telemetry;
  Map<String, dynamic>? _quota;
  Map<String, dynamic>? _backupStatus;
  Map<String, dynamic>? _mcpStatus;
  bool? _totpEnabled;
  bool? _passwordSet;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _searchFocusNode = FocusNode();
    _nameController = TextEditingController(text: widget.displayName);
    _customGreetingController =
        TextEditingController(text: widget.customGreeting);
    final initialUrl = widget.runtime.settings.resolve<String>(
      HarrborSettingKeys.syncServerUrl,
      device: widget.previewDevice,
      fallback: HarrborSettingKeys.defaultSyncServerUrl,
    );
    _serverUrlController = TextEditingController(text: initialUrl);
    _apiTokenController = TextEditingController(
      text: widget.runtime.connection.config.apiToken,
    );
    _loadLiveMeters();
  }

  @override
  void didUpdateWidget(covariant SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.displayName != _nameController.text) {
      _nameController.text = widget.displayName;
    }
    if (widget.customGreeting != _customGreetingController.text) {
      _customGreetingController.text = widget.customGreeting;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    _nameController.dispose();
    _customGreetingController.dispose();
    _serverUrlController.dispose();
    _apiTokenController.dispose();
    super.dispose();
  }

  Future<void> _loadLiveMeters() async {
    final baseUrl = widget.runtime.connection.config.normalizedBaseUrl;
    if (widget.runtime.connection.isConnected) {
      final authClient = HarrborApiClient(
        config: HarrborServerConfig(baseUrl: baseUrl),
      );
      authClient.fetchAuthStatus().then((st) {
        if (!mounted) return;
        setState(() {
          _passwordSet = st['password_set'] == true;
          _totpEnabled = st['totp_enabled'] == true;
        });
      }).catchError((_) {});
    }
    final client = widget.runtime.connection.client;
    if (client == null) return;
    try {
      final tel = await client.fetchTelemetry();
      final q = await client.fetchDriveQuota();
      final b = await client.fetchBackupStatus().catchError((_) => <String, dynamic>{});
      final m = await client.fetchMcpStatus().catchError((_) => <String, dynamic>{});
      if (!mounted) return;
      setState(() {
        _telemetry = tel;
        _quota = q;
        if (b.isNotEmpty) _backupStatus = b;
        if (m.isNotEmpty) _mcpStatus = m;
      });
    } catch (_) {
      // Quietly keep cached/placeholder values.
    }
  }

  Future<void> _signOut() async {
    final client = widget.runtime.connection.client;
    if (client != null) {
      try {
        await client.logout();
      } catch (_) {}
    }
    await widget.runtime.sessionPersistence?.clear();
    widget.runtime.connection.updateConfig(
      HarrborServerConfig(
        baseUrl: widget.runtime.connection.config.normalizedBaseUrl,
      ),
    );
    widget.runtime.connection.disconnect();
    if (!mounted) return;
    setState(() {
      _totpEnabled = null;
      _passwordSet = null;
    });
    widget.runtime.notifications.show(
      title: 'Signed out',
      message: 'Local session removed from this device.',
      icon: Icons.logout,
    );
  }

  Future<void> _toggleTwoFactor(bool enable) async {
    final client = widget.runtime.connection.client;
    if (client == null) {
      widget.onOpenSignIn?.call();
      return;
    }
    if (enable) {
      try {
        final enroll = await client.enrollTwoFactor();
        final secret = '${enroll['secret'] ?? ''}';
        final uri = '${enroll['otpauth_uri'] ?? ''}';
        if (!mounted) return;
        final codeCtrl = TextEditingController();
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Enable 2FA'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Add this secret key to your authenticator app (Google Authenticator, Aegis, Bitwarden), then enter the 6-digit code.',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 12),
                  SelectableText(
                    secret,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () {
                        Clipboard.setData(ClipboardData(text: uri.isNotEmpty ? uri : secret));
                      },
                      icon: const Icon(Icons.copy, size: 15),
                      label: const Text('Copy setup URI'),
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: codeCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    decoration: const InputDecoration(
                      labelText: '6-digit verification code',
                      counterText: '',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Enable'),
              ),
            ],
          ),
        );
        if (confirmed == true) {
          final enableRes = await client.enableTwoFactor(codeCtrl.text.trim());
          final recovery = (enableRes['recovery_codes'] is List)
              ? (enableRes['recovery_codes'] as List)
                  .map((e) => '$e')
                  .toList(growable: false)
              : const <String>[];
          if (!mounted) return;
          setState(() => _totpEnabled = true);
          widget.runtime.notifications.show(
            title: '2FA enabled',
            message: 'New device sign-ins now require a 6-digit code.',
            icon: Icons.security_outlined,
          );
          if (recovery.isNotEmpty) {
            await showDialog<void>(
              context: context,
              builder: (recContext) => AlertDialog(
                title: const Text('Save your recovery codes'),
                content: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 380),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Each code works once if you lose your authenticator app. Store them in your password manager.',
                        style: TextStyle(fontSize: 12.5),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0x14FFFFFF),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: SelectableText(
                          recovery.join('\n'),
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 14,
                            height: 1.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                actions: [
                  OutlinedButton.icon(
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: recovery.join('\n')),
                      );
                    },
                    icon: const Icon(Icons.copy, size: 15),
                    label: const Text('Copy recovery codes'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(recContext).pop(),
                    child: const Text('Done'),
                  ),
                ],
              ),
            );
          }
        }
        codeCtrl.dispose();
      } catch (err) {
        widget.runtime.notifications.show(
          title: '2FA setup failed',
          message: '$err',
          icon: Icons.error_outline,
        );
      }
      return;
    }

    // Disable 2FA (requires password confirmation).
    final pwCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Disable 2FA'),
        content: TextField(
          controller: pwCtrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Confirm your password',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Disable'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      try {
        await client.disableTwoFactor(pwCtrl.text);
        if (!mounted) return;
        setState(() => _totpEnabled = false);
        widget.runtime.notifications.show(
          title: '2FA disabled',
          message: 'Sign-in now uses password only.',
          icon: Icons.lock_open_outlined,
        );
      } catch (err) {
        widget.runtime.notifications.show(
          title: 'Could not disable 2FA',
          message: '$err',
          icon: Icons.error_outline,
        );
      }
    }
    pwCtrl.dispose();
  }

  Future<void> _showSessionsDialog() async {
    final client = widget.runtime.connection.client;
    if (client == null) return;
    try {
      var sessions = await client.fetchSessions();
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => StatefulBuilder(
          builder: (context, setDlg) => AlertDialog(
            title: const Text('Signed-in devices'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420, maxHeight: 360),
              child: sessions.isEmpty
                  ? const Text('No active device sessions.')
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: sessions.length,
                      itemBuilder: (context, index) {
                        final s = sessions[index];
                        final id = '${s['id'] ?? ''}';
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text('${s['device_name'] ?? 'Harrbor'}'),
                          subtitle: Text(
                            'Last active: ${'${s['last_used_at'] ?? ''}'.split('T').first}',
                          ),
                          trailing: TextButton(
                            onPressed: () async {
                              await client.revokeSession(id);
                              sessions = await client.fetchSessions();
                              setDlg(() {});
                            },
                            child: const Text('Revoke'),
                          ),
                        );
                      },
                    ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      );
    } catch (err) {
      widget.runtime.notifications.show(
        title: 'Could not load devices',
        message: '$err',
        icon: Icons.error_outline,
      );
    }
  }

  bool _showTab(_SettingsTab tab) =>
      _tab == _SettingsTab.all || _query.trim().isNotEmpty || _tab == tab;

  bool _matches(String haystack) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    final lower = haystack.toLowerCase();
    final words = q.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    return words.every((w) => lower.contains(w));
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

  Future<void> _confirmUninstall(HarrborModule module) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${module.displayName}?'),
        content: Text(
          module.id == 'mod_files'
              ? 'Harrbor will fall back to ${widget.runtime.storage.name} so file access stays available.'
              : 'You can re-register this module later without affecting the core hub.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      widget.runtime.registry.uninstall(module.id);
    }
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
      _loadLiveMeters();
      widget.runtime.wallpapers.syncFromServer();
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

  Future<void> _showAppEditor({InstalledAppEntry? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    final winCtrl = TextEditingController(text: existing?.windowsTarget ?? '');
    final andCtrl = TextEditingController(text: existing?.androidPackage ?? '');
    var iconKey = existing?.iconKey ?? 'apps';
    var showInDial = existing?.showInDial ?? true;

    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(existing == null ? 'Add app launcher' : 'Edit ${existing.name}'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'App name',
                      hintText: 'e.g. Aves Gallery, Obsidian',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: descCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Short description (optional)',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: winCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Windows command or .exe path',
                      hintText: 'e.g. C:\\Program Files\\App\\App.exe',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: andCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Android package name',
                      hintText: 'e.g. deckers.thibault.aves',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    initialValue: iconKey,
                    decoration: const InputDecoration(labelText: 'Icon'),
                    items: const [
                      DropdownMenuItem(value: 'apps', child: Text('App grid')),
                      DropdownMenuItem(value: 'cloud', child: Text('Cloud')),
                      DropdownMenuItem(value: 'layers', child: Text('Layers / Docs')),
                      DropdownMenuItem(value: 'image', child: Text('Upscaler / AI')),
                      DropdownMenuItem(value: 'photo', child: Text('Gallery')),
                      DropdownMenuItem(value: 'folder', child: Text('Folder')),
                      DropdownMenuItem(value: 'terminal', child: Text('Terminal')),
                      DropdownMenuItem(value: 'code', child: Text('Code')),
                      DropdownMenuItem(value: 'chart', child: Text('Chart')),
                    ],
                    onChanged: (v) {
                      if (v != null) setDialogState(() => iconKey = v);
                    },
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show on App Dial'),
                    value: showInDial,
                    onChanged: (v) => setDialogState(() => showInDial = v),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );

    if (saved == true && nameCtrl.text.trim().isNotEmpty) {
      final entry = InstalledAppEntry(
        id: existing?.id ?? 'app_${DateTime.now().millisecondsSinceEpoch}',
        name: nameCtrl.text.trim(),
        description: descCtrl.text.trim(),
        windowsTarget: winCtrl.text.trim(),
        androidPackage: andCtrl.text.trim(),
        iconKey: iconKey,
        showInDial: showInDial,
      );
      if (existing == null) {
        widget.runtime.installedApps.addApp(entry);
      } else {
        widget.runtime.installedApps.updateApp(entry);
      }
    }
    nameCtrl.dispose();
    descCtrl.dispose();
    winCtrl.dispose();
    andCtrl.dispose();
  }

  Future<void> _showInstallApkDialog() async {
    final pathCtrl = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Install APK'),
        content: TextField(
          controller: pathCtrl,
          decoration: const InputDecoration(
            labelText: 'Local APK file path',
            hintText: '/storage/emulated/0/Download/app.apk',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Install'),
          ),
        ],
      ),
    );
    if (go == true) {
      final res = await installLocalApk(pathCtrl.text);
      widget.runtime.notifications.show(
        title: 'APK Installer',
        message: res.message,
        icon: Icons.android_outlined,
      );
    }
    pathCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final registry = widget.runtime.registry;
    final settings = widget.runtime.settings;
    final device = widget.previewDevice;

    final profileColumn = _buildProfileColumn(t);
    final tabBar = _buildTabAndSearchBar(t);

    final lookSection = _showTab(_SettingsTab.look)
        ? _buildLookSection(t, settings, device)
        : null;
    final modulesSection = _showTab(_SettingsTab.modules)
        ? _buildModulesSection(t, registry, device)
        : null;
    final appsSection = _showTab(_SettingsTab.apps)
        ? _buildAppsSection(t)
        : null;
    final syncSection = _showTab(_SettingsTab.sync)
        ? _buildSyncSection(t)
        : null;
    final systemSection = _showTab(_SettingsTab.system)
        ? _buildSystemSection(t, registry)
        : null;
    final advancedSection = _buildAdvancedSection(t, device);

    final sections = <Widget>[
      for (final s in [
        lookSection,
        modulesSection,
        appsSection,
        syncSection,
        systemSection,
        advancedSection,
      ])
        if (s != null) ...[
          s,
          const SizedBox(height: 22),
        ],
    ];

    if (sections.isEmpty && _query.trim().isNotEmpty) {
      sections.add(
        HarrborEmptyState(
          icon: Icons.search_off_outlined,
          title: 'No settings match "${_query.trim()}"',
          message:
              'Try another keyword like wallpaper, rotation, 2FA, backups, MCP, or updates.',
          action: OutlinedButton(
            key: const ValueKey('clear_settings_search'),
            onPressed: () {
              _searchController.clear();
              setState(() => _query = '');
            },
            child: const Text('Clear'),
          ),
        ),
      );
    }

    final content = LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 820;

        if (isDesktop) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(36, 30, 36, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 300,
                  child: RepaintBoundary(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 36),
                      child: profileColumn,
                    ),
                  ),
                ),
                const SizedBox(width: 36),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 40, top: 8),
                        child: tabBar,
                      ),
                      const SizedBox(height: 20),
                      Expanded(
                        child: RepaintBoundary(
                          child: ListView(
                            scrollCacheExtent: const ScrollCacheExtent.pixels(600),
                            padding: const EdgeInsets.only(bottom: 40),
                            children: sections,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        return RepaintBoundary(
          child: ListView(
            scrollCacheExtent: const ScrollCacheExtent.pixels(600),
            padding: const EdgeInsets.fromLTRB(18, 22, 18, 36),
            children: [
              profileColumn,
              const SizedBox(height: 20),
              tabBar,
              const SizedBox(height: 18),
              ...sections,
            ],
          ),
        );
      },
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () =>
            _searchFocusNode.requestFocus(),
        if (_query.isNotEmpty)
          const SingleActivator(LogicalKeyboardKey.escape): () {
            _searchController.clear();
            setState(() => _query = '');
          },
      },
      child: content,
    );
  }

  Widget _buildProfileColumn(HarrborThemeTokens t) {
    final conn = widget.runtime.connection;
    final health = conn.health;
    final photoFile = widget.runtime.wallpapers.activePhotoFile;
    final driveUsed = _quota?['used_tb'];
    final driveTotal = _quota?['total_tb'];
    final cpuPct = (_telemetry?['cpu_percent'] as num?)?.toDouble();
    final memUsed = (_telemetry?['memory_used_gb'] as num?)?.toDouble();
    final memTotal = (_telemetry?['memory_total_gb'] as num?)?.toDouble();
    final diskUsed = (_telemetry?['disk_used_gb'] as num?)?.toDouble();
    final diskTotal = (_telemetry?['disk_total_gb'] as num?)?.toDouble();

    final avatarLetter = widget.displayName.trim().isNotEmpty
        ? widget.displayName.trim()[0].toUpperCase()
        : 'H';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Settings',
          style: TextStyle(
            color: t.textHeading,
            fontSize: 36,
            fontWeight: FontWeight.w700,
            letterSpacing: -1.0,
            height: 1.0,
          ),
        ),
        const SizedBox(height: 18),
        // Framed live wallpaper preview + overlapping gradient avatar.
        SizedBox(
          height: 170,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: 152,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(18),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: const Color(0x1FFFFFFF),
                        width: 0.8,
                      ),
                    ),
                    child: HarrborWallpaperBackdrop(
                      wallpaperId: widget.wallpaperId,
                      photoFile: photoFile,
                      cacheWidth: 640,
                      softVignette: false,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            HarrborBrandMark(
                              markId: widget.brandMarkId,
                              size: 20,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Good evening, ${widget.displayName}.',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                                shadows: [
                                  Shadow(color: Colors.black, blurRadius: 8),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 12,
                bottom: 0,
                child: Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        t.brandLightest,
                        t.accent,
                        const Color(0xFF4D295E),
                      ],
                    ),
                    border: Border.all(
                      color: const Color(0xFF0A0A0D),
                      width: 3,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      avatarLetter,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        RichText(
          text: TextSpan(
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 22,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.8,
            ),
            children: [
              TextSpan(
                text: "${widget.displayName}'s ",
                style: const TextStyle(color: Colors.white),
              ),
              TextSpan(
                text: 'Harrbor',
                style: TextStyle(color: t.textLabel),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        HarrborEdgeCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Column(
            children: [
              _InfoRow(
                label: 'Running',
                value: 'Harrbor v${widget.runtime.updater.currentVersion}',
                t: t,
              ),
              const SizedBox(height: 10),
              _InfoRow(
                label: 'Device',
                value: widget.previewDevice.label,
                t: t,
              ),
              const SizedBox(height: 10),
              _InfoRow(
                label: 'Server',
                value: health?.ok == true ? 'Online (v${health!.version})' : 'Local / offline',
                t: t,
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (widget.runtime.connection.isConnected)
              OutlinedButton(
                onPressed: _signOut,
                child: const Text('Sign out'),
              )
            else if (widget.onOpenSignIn != null)
              FilledButton(
                onPressed: widget.onOpenSignIn,
                child: const Text('Sign in'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        _MeterCard(
          label: 'Google Drive',
          valueText: driveUsed != null && driveTotal != null
              ? '$driveUsed TB / $driveTotal TB'
              : '5.0 TB vault',
          ratio: (driveUsed is num && driveTotal is num && driveTotal > 0)
              ? (driveUsed / driveTotal).clamp(0.0, 1.0)
              : 0.02,
          t: t,
        ),
        const SizedBox(height: 10),
        _MeterCard(
          label: 'VPS Memory',
          valueText: memUsed != null && memTotal != null
              ? '${memUsed.toStringAsFixed(1)} GB / ${memTotal.toStringAsFixed(1)} GB'
              : '—',
          ratio: (memUsed != null && memTotal != null && memTotal > 0)
              ? (memUsed / memTotal).clamp(0.0, 1.0)
              : 0.0,
          t: t,
        ),
        const SizedBox(height: 10),
        _MeterCard(
          label: 'VPS Disk',
          valueText: diskUsed != null && diskTotal != null
              ? '${diskUsed.toStringAsFixed(1)} GB / ${diskTotal.toStringAsFixed(0)} GB'
              : '—',
          ratio: (diskUsed != null && diskTotal != null && diskTotal > 0)
              ? (diskUsed / diskTotal).clamp(0.0, 1.0)
              : 0.0,
          t: t,
        ),
        const SizedBox(height: 10),
        _MeterCard(
          label: 'VPS CPU',
          valueText: cpuPct != null ? '${cpuPct.toStringAsFixed(0)}%' : '—',
          ratio: cpuPct != null ? (cpuPct / 100.0).clamp(0.0, 1.0) : 0.0,
          t: t,
        ),
      ],
    );
  }

  Widget _buildTabAndSearchBar(HarrborThemeTokens t) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: t.tabBarFill,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: const Color(0x0DFFFFFF), width: 0.6),
          ),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final tab in _SettingsTab.values)
                  GestureDetector(
                    onTap: () => setState(() => _tab = tab),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: _tab == tab ? t.accent : Colors.transparent,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        tab.label,
                        style: TextStyle(
                          color: _tab == tab ? Colors.white : t.textSecondary,
                          fontSize: 12.5,
                          fontWeight:
                              _tab == tab ? FontWeight.w600 : FontWeight.w500,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        SizedBox(
          width: 196,
          height: 40,
          child: TextField(
            controller: _searchController,
            focusNode: _searchFocusNode,
            onChanged: (v) => setState(() => _query = v),
            style: const TextStyle(fontSize: 13, color: Colors.white),
            decoration: InputDecoration(
              hintText: 'Search',
              hintStyle: const TextStyle(color: Color(0x80FFFFFF), fontSize: 13),
              prefixIcon: const Icon(
                Icons.search,
                size: 17,
                color: Color(0x80FFFFFF),
              ),
              filled: true,
              fillColor: t.tabBarFill,
              contentPadding: EdgeInsets.zero,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget? _buildLookSection(
    HarrborThemeTokens t,
    SettingsStore settings,
    DeviceKind device,
  ) {
    final wp = widget.runtime.wallpapers;
    final rows = <Widget>[
      if (widget.onOpenCustomise != null &&
          _matches('customise customize home screen greeting dial glass themes look'))
        _SettingsRow(
          icon: Icons.tune_outlined,
          highlightedIcon: true,
          title: 'Customise home screen',
          subtitle: 'Drag the greeting, edit the dial, adjust glass and themes.',
          trailing: FilledButton(
            key: const ValueKey('open_customise_canvas'),
            onPressed: widget.onOpenCustomise,
            child: const Text('Open'),
          ),
        ),
      if (_matches('wallpapers wallpaper background photo drive sync next look'))
        _SettingsRow(
          icon: Icons.wallpaper_outlined,
          title: 'Wallpapers',
          subtitle: wp.items.isEmpty
              ? 'Sign in to sync your wallpapers.'
              : '${wp.items.where((e) => e.localFile != null).length} of ${wp.items.length} synced locally.',
          trailing: Wrap(
            spacing: 8,
            children: [
              OutlinedButton(
                onPressed: wp.isSyncing ? null : () => wp.syncFromServer(),
                child: Text(wp.isSyncing ? 'Syncing...' : 'Sync'),
              ),
              if (wp.items.any((e) => e.localFile != null))
                OutlinedButton(
                  onPressed: wp.nextWallpaper,
                  child: const Text('Next'),
                ),
            ],
          ),
        ),
      if (_matches('wallpapers wallpaper background photo') &&
          wp.items.any((e) => e.localFile != null))
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
          child: SizedBox(
            height: 76,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: wp.items.where((e) => e.localFile != null).length,
              separatorBuilder: (context, index) => const SizedBox(width: 10),
              itemBuilder: (context, index) {
                final synced = wp.items
                    .where((e) => e.localFile != null)
                    .toList(growable: false);
                final item = synced[index];
                final selected = wp.activeItem?.id == item.id;
                return GestureDetector(
                  onTap: () => wp.selectWallpaper(item.id),
                  child: Container(
                    width: 120,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: selected
                            ? t.brandLightest
                            : const Color(0x22FFFFFF),
                        width: selected ? 2.2 : 0.8,
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.file(
                        item.localFile!,
                        cacheWidth: 240,
                        filterQuality: FilterQuality.low,
                        fit: BoxFit.cover,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      if (_matches('wallpaper rotation rotate schedule interval timer look'))
        _SettingsRow(
          icon: Icons.schedule_outlined,
          title: 'Wallpaper rotation',
          subtitle: 'Same picture on Desktop and Android.',
          trailing: DropdownButton<int>(
            value: [0, 15, 30, 60].contains(wp.rotationMinutes)
                ? wp.rotationMinutes
                : 30,
            underline: const SizedBox.shrink(),
            dropdownColor: const Color(0xF014161A),
            items: const [
              DropdownMenuItem(value: 0, child: Text('Off')),
              DropdownMenuItem(value: 15, child: Text('15 min')),
              DropdownMenuItem(value: 30, child: Text('30 min')),
              DropdownMenuItem(value: 60, child: Text('60 min')),
            ],
            onChanged: (v) {
              if (v != null) {
                settings.setShared<int>(
                  HarrborSettingKeys.wallpaperRotationMinutes,
                  v,
                );
                wp.enableAutoRotation();
              }
            },
          ),
        ),
      if (_matches('wallpaper collection folder yours umbrel group look'))
        _SettingsRow(
          icon: Icons.collections_outlined,
          title: 'Wallpaper collection',
          subtitle: 'Choose which folder rotates.',
          trailing: DropdownButton<String>(
            value: wp.activeGroup,
            underline: const SizedBox.shrink(),
            dropdownColor: const Color(0xF014161A),
            items: const [
              DropdownMenuItem(value: 'yours', child: Text('Yours')),
              DropdownMenuItem(value: 'umbrel', child: Text('Umbrel')),
              DropdownMenuItem(value: 'all', child: Text('All')),
            ],
            onChanged: (v) {
              if (v != null) {
                settings.setShared<String>(
                  HarrborSettingKeys.wallpaperGroup,
                  v,
                );
                wp.enableAutoRotation();
              }
            },
          ),
        ),
      if (_matches('home style layout dock menu dial grid look'))
        _SettingsRow(
          icon: Icons.donut_large_outlined,
          title: 'Home style',
          subtitle: 'Dock button + half dial, or classic icon grid.',
          trailing: SegmentedButton<HubLauncherLayout>(
            segments: const [
              ButtonSegment(
                value: HubLauncherLayout.dial,
                label: Text('Dock'),
              ),
              ButtonSegment(
                value: HubLauncherLayout.grid,
                label: Text('Menu'),
              ),
            ],
            selected: {widget.layout},
            onSelectionChanged: (s) => widget.onLayoutChanged(s.first),
          ),
        ),
      if (_matches('window glass blur solid frosted transparency look'))
        _SettingsRow(
          icon: Icons.blur_on_outlined,
          title: 'Window glass',
          subtitle: 'Solid saves battery; Blur softly blurs the wallpaper.',
          trailing: SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'solid', label: Text('Solid')),
              ButtonSegment(value: 'frosted', label: Text('Blur')),
            ],
            selected: {widget.glassStyle == 'solid' ? 'solid' : 'frosted'},
            onSelectionChanged: (s) => widget.onGlassStyleChanged(s.first),
          ),
        ),
      if (_matches('logo mark brand icon umbrella anchor look'))
        _SettingsRow(
          icon: Icons.auto_awesome_outlined,
          title: 'Logo mark',
          subtitle: 'Shown above the greeting and in the opening animation.',
          trailing: DropdownButton<String>(
            value: HarrborBrandMark.options
                    .any((o) => o.$1 == widget.brandMarkId)
                ? widget.brandMarkId
                : 'umbrella',
            underline: const SizedBox.shrink(),
            dropdownColor: const Color(0xF014161A),
            items: [
              for (final opt in HarrborBrandMark.options)
                DropdownMenuItem(value: opt.$1, child: Text(opt.$2)),
            ],
            onChanged: (v) {
              if (v != null) widget.onBrandMarkChanged(v);
            },
          ),
        ),
      if (_matches('display name greeting profile user look'))
        _SettingsRow(
          icon: Icons.person_outline,
          title: 'Display name',
          subtitle: 'Shown in the home screen greeting.',
          trailing: SizedBox(
            width: 150,
            child: TextField(
              key: const ValueKey('display_name_field'),
              controller: _nameController,
              onSubmitted: widget.onDisplayNameChanged,
              style: const TextStyle(fontSize: 13),
              decoration: const InputDecoration(
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
          ),
        ),
      if (_matches('opening animation boot intro launch reveal look'))
        _SettingsRow(
          icon: Icons.play_circle_outline,
          title: 'Opening animation',
          subtitle: 'Animate the logo mark and circular reveal at launch.',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              OutlinedButton(
                onPressed: widget.onPreviewBootAnimation,
                child: const Text('Play'),
              ),
              const SizedBox(width: 8),
              Switch(
                value: widget.bootAnimation,
                onChanged: widget.onBootAnimationChanged,
              ),
            ],
          ),
        ),
    ];

    if (rows.isEmpty) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle('LOOK & APPEARANCE', t),
        HarrborGroupedCard(children: rows),
      ],
    );
  }

  Widget? _buildModulesSection(
    HarrborThemeTokens t,
    ModuleRegistry registry,
    DeviceKind device,
  ) {
    final filtered = registry.modules.where((m) {
      return _matches('${m.displayName} ${m.description} ${m.category.label} module');
    }).toList(growable: false);
    if (filtered.isEmpty) return null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle('BUILT-IN MODULES', t),
        HarrborGroupedCard(
          children: [
            for (final m in filtered)
              _SettingsRow(
                icon: m.icon,
                highlightedIcon: m.isCoreProtected,
                title: m.displayName,
                subtitle: _healthReports[m.id] != null
                    ? '${m.description} · ${_healthReports[m.id]!.summary}'
                    : m.description,
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!m.isCoreProtected)
                      IconButton(
                        tooltip: 'Remove ${m.displayName}',
                        onPressed: () => _confirmUninstall(m),
                        icon: Icon(
                          Icons.delete_outline,
                          size: 18,
                          color: t.textLabel,
                        ),
                      ),
                    Switch(
                      key: ValueKey('toggle_${m.id}'),
                      value: registry.isEnabled(m.id, device),
                      onChanged: m.isCoreProtected
                          ? null
                          : (value) => registry.setEnabled(
                                m.id,
                                value,
                                device: widget.applyAsDeviceOverride
                                    ? device
                                    : null,
                              ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  Widget? _buildAppsSection(HarrborThemeTokens t) {
    final allApps = widget.runtime.installedApps.apps;
    final appsMatchSection = _matches('apps app launcher install apk desktop android');
    final matchingApps = allApps
        .where((a) => _matches('${a.name} ${a.description} app launcher'))
        .toList(growable: false);
    if (!appsMatchSection && matchingApps.isEmpty) return null;
    final apps = appsMatchSection ? allApps : matchingApps;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _sectionTitle('DESKTOP & ANDROID APPS', t)),
            if (widget.previewDevice == DeviceKind.android) ...[
              OutlinedButton.icon(
                onPressed: _showInstallApkDialog,
                icon: const Icon(Icons.android_outlined, size: 16),
                label: const Text('Install APK'),
              ),
              const SizedBox(width: 8),
            ],
            FilledButton.icon(
              key: const ValueKey('add_custom_app'),
              onPressed: () => _showAppEditor(),
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Add app'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        HarrborGroupedCard(
          children: [
            if (apps.isEmpty)
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text('No custom apps added yet.'),
              )
            else
              for (final app in apps)
                _SettingsRow(
                  icon: iconForAppKey(app.iconKey),
                  title: app.name,
                  subtitle:
                      '${app.platformBadgeLabel()}${app.description.isNotEmpty ? ' · ${app.description}' : ''}',
                  trailing: Wrap(
                    spacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      OutlinedButton(
                        onPressed: () => widget.onLaunchApp(app),
                        child: const Text('Open'),
                      ),
                      IconButton(
                        tooltip: 'Edit ${app.name}',
                        onPressed: () => _showAppEditor(existing: app),
                        icon: Icon(Icons.edit_outlined, size: 18, color: t.textLabel),
                      ),
                      IconButton(
                        tooltip: 'Remove ${app.name}',
                        onPressed: () =>
                            widget.runtime.installedApps.removeApp(app.id),
                        icon: Icon(Icons.delete_outline, size: 18, color: t.textLabel),
                      ),
                      Switch(
                        value: app.showInDial,
                        onChanged: (v) =>
                            widget.runtime.installedApps.toggleInDial(app.id, v),
                      ),
                    ],
                  ),
                ),
          ],
        ),
      ],
    );
  }

  Widget? _buildSyncSection(HarrborThemeTokens t) {
    final isConnected = widget.runtime.connection.isConnected;
    final rows = <Widget>[
      if (_matches('sign in sign-in login password 2fa two-factor security auth devices revoke'))
        _SettingsRow(
          icon: Icons.lock_outline,
          highlightedIcon: isConnected,
          title: 'Sign-in & security',
          subtitle: isConnected
              ? (_totpEnabled == true
                  ? 'Password + 6-digit 2FA active.'
                  : (_passwordSet == false
                      ? 'Create a password for new device sign-ins.'
                      : 'Connected to your server. 2FA is optional.'))
              : 'Sign in with password and optional 2FA code.',
          trailing: Wrap(
            spacing: 8,
            children: [
              if (isConnected)
                OutlinedButton(
                  onPressed: _showSessionsDialog,
                  child: const Text('Devices'),
                ),
              if (isConnected)
                OutlinedButton(
                  onPressed: _signOut,
                  child: const Text('Sign out'),
                ),
              if (widget.onOpenSignIn != null && !isConnected)
                FilledButton(
                  key: const ValueKey('open_signin_screen'),
                  onPressed: widget.onOpenSignIn,
                  child: const Text('Sign in'),
                ),
            ],
          ),
        ),
      if (isConnected &&
          _matches('2fa two-factor authenticator code recovery security'))
        _SettingsRow(
          icon: Icons.security_outlined,
          title: 'Two-factor authentication (2FA)',
          subtitle: 'Require a 6-digit authenticator code on new devices.',
          trailing: Switch(
            value: _totpEnabled == true,
            onChanged: (v) => _toggleTwoFactor(v),
          ),
        ),
    ];

    if (rows.isEmpty) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle('SECURITY & SIGN-IN', t),
        HarrborGroupedCard(children: rows),
      ],
    );
  }

  void _openBackupsSheet() {
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close backups',
      barrierColor: Colors.transparent,
      pageBuilder: (dialogContext, animation, secondaryAnimation) => Material(
        type: MaterialType.transparency,
        child: HarrborSheetScaffold(
          onClose: () => Navigator.of(dialogContext).pop(),
          child: BackupsSheet(
            runtime: widget.runtime,
            onClose: () => Navigator.of(dialogContext).pop(),
          ),
        ),
      ),
    ).then((_) {
      if (mounted) _loadLiveMeters();
    });
  }

  void _openMcpControlSheet() {
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close remote access',
      barrierColor: Colors.transparent,
      pageBuilder: (dialogContext, animation, secondaryAnimation) => Material(
        type: MaterialType.transparency,
        child: HarrborSheetScaffold(
          onClose: () => Navigator.of(dialogContext).pop(),
          child: McpControlSheet(
            runtime: widget.runtime,
            onClose: () => Navigator.of(dialogContext).pop(),
          ),
        ),
      ),
    ).then((_) {
      if (mounted) _loadLiveMeters();
    });
  }

  Widget? _buildSystemSection(HarrborThemeTokens t, ModuleRegistry registry) {
    final updater = widget.runtime.updater;
    final b = _backupStatus;
    final m = _mcpStatus;
    final backupSubtitle = b == null
        ? 'Encrypted server snapshots (SFTP, S3, B2, Local, REST).'
        : '${b['target_name'] ?? 'Backup target'} · ${'${b['provider_type'] ?? 'sftp'}'.toUpperCase()} · ${b['last_status'] == 'ok' ? 'Healthy' : (b['pending_run'] == true ? 'Queued' : '${b['last_status'] ?? 'Ready'}')}';
    final mcpSubtitle = m == null
        ? 'Remote server control, connection tokens, and audit log.'
        : (m['available'] != true
            ? 'Control bridge unavailable on host.'
            : '${m['service_active'] == true ? 'Running' : 'Stopped'} · ${(m['active_access_tokens'] as num?)?.toInt() ?? 0} active tokens');

    final showBackups = _matches('backup backups restore snapshot restic hetzner s3 b2');
    final showMcp = _matches('mcp remote access control claude token bearer kill switch audit oauth');
    final showUpdates = _matches('update updates app version release install check');
    if (!showBackups && !showMcp && !showUpdates) return null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionTitle('SYSTEM & UPDATES', t),
        ListenableBuilder(
          listenable: updater,
          builder: (context, _) {
            final busy = updater.status == HarrborUpdateStatus.checking ||
                updater.status == HarrborUpdateStatus.downloading ||
                updater.status == HarrborUpdateStatus.installing;
            final relNotes = updater.availableRelease?.releaseNotes.trim() ?? '';
            return HarrborGroupedCard(
              children: [
                if (showBackups)
                  _SettingsRow(
                    icon: Icons.backup_outlined,
                    highlightedIcon: b?['last_status'] == 'ok',
                    title: 'Backups',
                    subtitle: backupSubtitle,
                    trailing: OutlinedButton(
                      key: const ValueKey('open_backups_sheet'),
                      onPressed: _openBackupsSheet,
                      child: const Text('Open'),
                    ),
                  ),
                if (showMcp)
                  _SettingsRow(
                    icon: Icons.hub_outlined,
                    highlightedIcon: m?['service_active'] == true,
                    title: 'Remote Access (MCP)',
                    subtitle: mcpSubtitle,
                    trailing: OutlinedButton(
                      key: const ValueKey('open_mcp_control_sheet'),
                      onPressed: _openMcpControlSheet,
                      child: const Text('Open'),
                    ),
                  ),
                if (showUpdates)
                  _SettingsRow(
                    icon: Icons.system_update_alt,
                    highlightedIcon: updater.hasUpdate,
                    title: 'App updates',
                    subtitle: updater.statusMessage ??
                        updater.errorMessage ??
                        'Current version: v${updater.currentVersion}',
                    trailing: Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton(
                          key: const ValueKey('check_app_updates'),
                          onPressed:
                              busy ? null : () => updater.checkForUpdates(),
                          child: Text(
                            updater.status == HarrborUpdateStatus.checking
                                ? 'Checking...'
                                : 'Check for updates',
                          ),
                        ),
                        if (updater.hasUpdate)
                          FilledButton(
                            key: const ValueKey('install_app_update'),
                            onPressed: busy
                                ? null
                                : () => updater.installAvailableUpdate(),
                            child: Text(
                              'Install v${updater.availableRelease!.version}',
                            ),
                          ),
                      ],
                    ),
                  ),
                if (showUpdates && updater.hasUpdate && relNotes.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                    child: Text(
                      relNotes,
                      maxLines: 6,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: t.textMuted, fontSize: 12),
                    ),
                  ),
                if (showUpdates &&
                    (updater.status == HarrborUpdateStatus.downloading ||
                        updater.status == HarrborUpdateStatus.installing))
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                    child: LinearProgressIndicator(value: updater.progress),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget? _buildAdvancedSection(HarrborThemeTokens t, DeviceKind device) {
    final health = widget.runtime.connection.health;
    final badgeLabel = health == null
        ? 'Not connected'
        : (health.ok ? 'Connected (v${health.version})' : 'Offline');
    final badgeTone = health == null
        ? HarrborBadgeTone.neutral
        : (health.ok ? HarrborBadgeTone.healthy : HarrborBadgeTone.error);

    final showServerSync =
        _matches('server url bearer token api sync connection test preferences');
    final showScope = _matches('profile scope override device shared');
    final showDiagnostics = _matches('module diagnostics health checks');
    final showFallback = _matches('storage fallback system file handler protected');
    final showSnapshot = _matches('preferences snapshot export json copy');

    final anyMatch = showServerSync ||
        showScope ||
        showDiagnostics ||
        showFallback ||
        showSnapshot;
    if (_query.trim().isNotEmpty && !anyMatch) return null;

    final expanded = _advancedExpanded || _query.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _advancedExpanded = !_advancedExpanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'ADVANCED',
                    style: TextStyle(
                      color: t.textLabel,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                Icon(
                  expanded ? Icons.expand_less : Icons.expand_more,
                  size: 18,
                  color: t.textLabel,
                ),
              ],
            ),
          ),
        ),
        if (expanded) ...[
          const SizedBox(height: 4),
          HarrborGroupedCard(
            children: [
              if (showServerSync)
                Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          const Expanded(
                            child: Text(
                              'Server sync',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                          HarrborStatusBadge(label: badgeLabel, tone: badgeTone),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('sync_server_url_field'),
                        controller: _serverUrlController,
                        decoration: const InputDecoration(
                          labelText: 'Server URL',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        key: const ValueKey('sync_api_token_field'),
                        controller: _apiTokenController,
                        obscureText: true,
                        decoration: const InputDecoration(
                          labelText: 'Bearer token (session only)',
                          isDense: true,
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          OutlinedButton.icon(
                            key: const ValueKey('test_server_connection'),
                            onPressed:
                                _testingServer ? null : _testServerConnection,
                            icon: const Icon(Icons.wifi_tethering, size: 17),
                            label: Text(
                              _testingServer ? 'Testing...' : 'Test connection',
                            ),
                          ),
                          FilledButton.icon(
                            key: const ValueKey('push_server_settings'),
                            onPressed:
                                _syncingServer ? null : _pushPreferencesToServer,
                            icon: const Icon(Icons.cloud_upload_outlined, size: 17),
                            label: Text(
                              _syncingServer ? 'Syncing...' : 'Sync now',
                            ),
                          ),
                        ],
                      ),
                      if (health != null &&
                          !health.ok &&
                          health.errorMessage != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            health.errorMessage!,
                            style: TextStyle(color: t.statusError, fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ),
              if (showScope)
                _SettingsRow(
                  icon: Icons.devices_outlined,
                  title: 'Profile scope',
                  subtitle: widget.applyAsDeviceOverride
                      ? 'Saving changes for ${device.label} only.'
                      : 'Saving changes shared across devices.',
                  trailing: FilterChip(
                    label: Text(
                      widget.applyAsDeviceOverride ? device.label : 'Shared',
                    ),
                    selected: widget.applyAsDeviceOverride,
                    onSelected: widget.onApplyScopeChanged,
                  ),
                ),
              if (showDiagnostics)
                _SettingsRow(
                  icon: Icons.health_and_safety_outlined,
                  title: 'Module diagnostics',
                  subtitle: _healthReports.isEmpty
                      ? 'Verify every installed module self-check.'
                      : '${_healthReports.values.where((r) => r.status == ModuleHealthStatus.healthy).length}/${_healthReports.length} healthy.',
                  trailing: OutlinedButton(
                    key: const ValueKey('run_health_checks'),
                    onPressed: _checkingHealth ? null : _runHealthChecks,
                    child: Text(
                      _checkingHealth ? 'Checking...' : 'Run health checks',
                    ),
                  ),
                ),
              if (showFallback)
                _SettingsRow(
                  icon: Icons.security_outlined,
                  title: widget.runtime.storage.name,
                  subtitle: 'Fallback handler when Files is disabled.',
                  trailing: const HarrborStatusBadge(
                    label: 'Protected',
                    tone: HarrborBadgeTone.healthy,
                  ),
                ),
              if (showSnapshot)
                _SettingsRow(
                  icon: Icons.copy_outlined,
                  title: 'Preferences snapshot',
                  subtitle: 'Export shared and device-override settings as JSON.',
                  trailing: OutlinedButton(
                    onPressed: _copySnapshot,
                    child: const Text('Copy JSON'),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _sectionTitle(String text, HarrborThemeTokens t) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 10),
      child: Text(
        text,
        style: TextStyle(
          color: t.textLabel,
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class _SettingsRow extends StatelessWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.highlightedIcon = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget trailing;
  final bool highlightedIcon;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return Container(
      constraints: const BoxConstraints(minHeight: 72),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      child: Row(
        children: [
          HarrborIconTile(icon: icon, highlighted: highlightedIcon),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: t.textTitle,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    letterSpacing: -0.25,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: t.textMuted,
                    fontSize: 12,
                    letterSpacing: -0.2,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            flex: 0,
            child: trailing,
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    required this.t,
  });

  final String label;
  final String value;
  final HarrborThemeTokens t;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          label,
          style: TextStyle(
            color: t.textLabel,
            fontSize: 13,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.2,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.right,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w500,
              fontFeatures: [FontFeature.tabularFigures()],
              letterSpacing: -0.2,
            ),
          ),
        ),
      ],
    );
  }
}

class _MeterCard extends StatelessWidget {
  const _MeterCard({
    required this.label,
    required this.valueText,
    required this.ratio,
    required this.t,
  });

  final String label;
  final String valueText;
  final double ratio;
  final HarrborThemeTokens t;

  @override
  Widget build(BuildContext context) {
    return HarrborEdgeCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                label,
                style: TextStyle(
                  color: t.textLabel,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  valueText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: ratio,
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
