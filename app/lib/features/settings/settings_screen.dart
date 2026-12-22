import 'dart:async';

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
  Timer? _meterTimer;
  bool _wasConnected = false;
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
    _wasConnected = widget.runtime.connection.isConnected;
    widget.runtime.connection.addListener(_onConnectionChanged);
    _meterTimer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => _loadLiveMeters(),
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
    _meterTimer?.cancel();
    widget.runtime.connection.removeListener(_onConnectionChanged);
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
    // Loaded separately: one slow or failing answer must not blank the others.
    void load(Future<Map<String, dynamic>> request, void Function(Map<String, dynamic>) store) {
      unawaited(request.then((value) {
        if (mounted && value.isNotEmpty) setState(() => store(value));
      }).catchError((_) {}));
    }

    load(client.fetchTelemetry(), (v) => _telemetry = v);
    load(client.fetchDriveQuota(), (v) => _quota = v);
    load(client.fetchBackupStatus(), (v) => _backupStatus = v);
    load(client.fetchMcpStatus(), (v) => _mcpStatus = v);
  }

  void _onConnectionChanged() {
    final connected = widget.runtime.connection.isConnected;
    if (connected == _wasConnected) return;
    _wasConnected = connected;
    if (connected) _loadLiveMeters();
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
        final confirmed = await showHarrborDialog<bool>(
          context: context,
          title: 'Turn on two-factor sign-in',
          message:
              'Add this key to your authenticator app (Google Authenticator, Aegis, Bitwarden), then enter the 6-digit code it shows.',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SelectableText(
                secret,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: HarrborButton(
                  label: 'Copy setup link',
                  icon: Icons.copy_rounded,
                  variant: HarrborButtonVariant.ghost,
                  compact: true,
                  onPressed: () => Clipboard.setData(
                    ClipboardData(text: uri.isNotEmpty ? uri : secret),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              HarrborField(
                controller: codeCtrl,
                label: '6-digit code',
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                autofocus: true,
              ),
            ],
          ),
          actions: const [
            HarrborDialogAction(label: 'Cancel', result: false),
            HarrborDialogAction(
              label: 'Turn on',
              result: true,
              variant: HarrborButtonVariant.primary,
            ),
          ],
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
            await showHarrborDialog<void>(
              context: context,
              barrierDismissible: false,
              title: 'Save your recovery codes',
              message:
                  'Each code signs you in once if you lose your authenticator app. Store them in your password manager.',
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: HarrborTheme.tokensOf(context).groupFill,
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
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: HarrborButton(
                      label: 'Copy codes',
                      icon: Icons.copy_rounded,
                      variant: HarrborButtonVariant.ghost,
                      compact: true,
                      onPressed: () => Clipboard.setData(
                        ClipboardData(text: recovery.join('\n')),
                      ),
                    ),
                  ),
                ],
              ),
              actions: const [
                HarrborDialogAction(
                  label: 'Done',
                  result: null,
                  variant: HarrborButtonVariant.primary,
                ),
              ],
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
    final confirmed = await showHarrborDialog<bool>(
      context: context,
      title: 'Turn off two-factor sign-in',
      message: 'Enter your password to confirm.',
      content: HarrborField(
        controller: pwCtrl,
        label: 'Password',
        obscure: true,
        autofocus: true,
      ),
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(
          label: 'Turn off',
          result: true,
          variant: HarrborButtonVariant.destructive,
        ),
      ],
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
      await showHarrborDialog<void>(
        context: context,
        title: 'Signed-in devices',
        content: StatefulBuilder(
          builder: (context, setDlg) {
            final t = HarrborTheme.tokensOf(context);
            if (sessions.isEmpty) {
              return Text(
                'No other devices are signed in.',
                style: TextStyle(color: t.textSecondary, fontSize: 14),
              );
            }
            return ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: sessions.length,
                separatorBuilder: (_, __) => const SizedBox(height: 4),
                itemBuilder: (context, index) {
                  final s = sessions[index];
                  final id = '${s['id'] ?? ''}';
                  return HarrborSettingsRow(
                    title: '${s['device_name'] ?? 'Harrbor'}',
                    subtitle:
                        'Last active ${'${s['last_used_at'] ?? ''}'.split('T').first}',
                    trailing: HarrborButton(
                      label: 'Sign out',
                      compact: true,
                      variant: HarrborButtonVariant.destructive,
                      onPressed: () async {
                        await client.revokeSession(id);
                        sessions = await client.fetchSessions();
                        setDlg(() {});
                      },
                    ),
                  );
                },
              ),
            );
          },
        ),
        actions: const [
          HarrborDialogAction(label: 'Close', result: null),
        ],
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
    final confirmed = await showHarrborDialog<bool>(
      context: context,
      title: 'Remove ${module.displayName}?',
      message: module.id == 'mod_files'
          ? 'Harrbor will use ${widget.runtime.storage.name} for files instead.'
          : 'You can add it back later in Settings.',
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(
          label: 'Remove',
          result: true,
          variant: HarrborButtonVariant.destructive,
        ),
      ],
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

    final saved = await showHarrborDialog<bool>(
      context: context,
      title: existing == null ? 'Add app' : 'Edit ${existing.name}',
      content: StatefulBuilder(
        builder: (context, setDialogState) => SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HarrborField(
                controller: nameCtrl,
                label: 'Name',
                hint: 'Aves Gallery',
                autofocus: existing == null,
              ),
              const SizedBox(height: 12),
              HarrborField(
                controller: descCtrl,
                label: 'Description (optional)',
              ),
              const SizedBox(height: 12),
              HarrborField(
                controller: winCtrl,
                label: 'Windows program',
                hint: r'C:\Program Files\App\App.exe',
              ),
              const SizedBox(height: 12),
              HarrborField(
                controller: andCtrl,
                label: 'Android app ID',
                hint: 'deckers.thibault.aves',
              ),
              const SizedBox(height: 12),
              HarrborSettingsRow(
                title: 'Icon',
                trailing: HarrborSelect<String>(
                  semanticLabel: 'Icon',
                  value: iconKey,
                  options: const [
                    HarrborOption(value: 'apps', label: 'App grid'),
                    HarrborOption(value: 'cloud', label: 'Cloud'),
                    HarrborOption(value: 'layers', label: 'Documents'),
                    HarrborOption(value: 'image', label: 'Upscaler'),
                    HarrborOption(value: 'photo', label: 'Gallery'),
                    HarrborOption(value: 'folder', label: 'Folder'),
                    HarrborOption(value: 'terminal', label: 'Terminal'),
                    HarrborOption(value: 'code', label: 'Code'),
                    HarrborOption(value: 'chart', label: 'Chart'),
                  ],
                  onChanged: (v) => setDialogState(() => iconKey = v),
                ),
              ),
              HarrborSettingsRow(
                title: 'Show in the dial',
                trailing: Switch(
                  value: showInDial,
                  onChanged: (v) => setDialogState(() => showInDial = v),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(
          label: 'Save',
          result: true,
          variant: HarrborButtonVariant.primary,
        ),
      ],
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
    final go = await showHarrborDialog<bool>(
      context: context,
      title: 'Install APK',
      content: HarrborField(
        controller: pathCtrl,
        label: 'APK file on this phone',
        hint: '/storage/emulated/0/Download/app.apk',
        autofocus: true,
      ),
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(
          label: 'Install',
          result: true,
          variant: HarrborButtonVariant.primary,
        ),
      ],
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
              'Try another keyword like wallpaper, rotation, 2FA, backups, remote access, or updates.',
          action: HarrborButton(
            key: const ValueKey('clear_settings_search'),
            label: 'Clear search',
            onPressed: () {
              _searchController.clear();
              setState(() => _query = '');
            },
          ),
        ),
      );
    }

    final content = LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= 820;

        if (isDesktop) {
          return Padding(
            padding: HarrborWindow.contentPadding(constraints.maxWidth),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 300,
                  child: RepaintBoundary(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.only(bottom: 36),
                      child: _buildProfileColumn(t),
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
              const HarrborWindowHeader(title: 'Settings'),
              const SizedBox(height: 18),
              // Tabs and search come first so they are reachable without
              // scrolling; the profile card only shows on the overview, never
              // above search results or another tab.
              KeyedSubtree(
                key: const ValueKey('settings_tab_bar'),
                child: tabBar,
              ),
              const SizedBox(height: 18),
              if (_tab == _SettingsTab.all && _query.trim().isEmpty) ...[
                _buildProfileColumn(t, showTitle: false),
                const SizedBox(height: 20),
              ],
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

  Widget _buildProfileColumn(HarrborThemeTokens t, {bool showTitle = true}) {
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
        if (showTitle) ...[
          const HarrborWindowHeader(
            title: 'Settings',
            clearCloseButton: false,
          ),
          const SizedBox(height: 18),
        ],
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
                              '${HubScreen.greetingPrefix()} ${widget.displayName}.',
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
        HarrborCard(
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
              HarrborButton(label: 'Sign out', onPressed: _signOut)
            else if (widget.onOpenSignIn != null)
              HarrborButton(
                label: 'Sign in',
                variant: HarrborButtonVariant.primary,
                onPressed: widget.onOpenSignIn,
              ),
          ],
        ),
        const SizedBox(height: 12),
        HarrborMetricGaugeCard.dense(
          title: 'Google Drive',
          value: driveUsed is num && driveTotal is num
              ? '${driveUsed >= 1 ? '${driveUsed.toStringAsFixed(2)} TB' : '${(driveUsed * 1024).round()} GB'} of ${driveTotal.toStringAsFixed(1)} TB'
              : _meterPlaceholder,
          progress: driveUsed is num && driveTotal is num && driveTotal > 0
              ? driveUsed / driveTotal
              : 0,
        ),
        const SizedBox(height: 10),
        HarrborMetricGaugeCard.dense(
          title: 'Server memory',
          value: memUsed != null && memTotal != null
              ? '${memUsed.toStringAsFixed(1)} of ${memTotal.toStringAsFixed(1)} GB'
              : _meterPlaceholder,
          progress: memUsed != null && memTotal != null && memTotal > 0
              ? memUsed / memTotal
              : 0,
        ),
        const SizedBox(height: 10),
        HarrborMetricGaugeCard.dense(
          title: 'Server disk',
          value: diskUsed != null && diskTotal != null
              ? '${diskUsed.toStringAsFixed(0)} of ${diskTotal.toStringAsFixed(0)} GB'
              : _meterPlaceholder,
          progress: diskUsed != null && diskTotal != null && diskTotal > 0
              ? diskUsed / diskTotal
              : 0,
        ),
        const SizedBox(height: 10),
        HarrborMetricGaugeCard.dense(
          title: 'Server CPU',
          value: cpuPct != null ? '${cpuPct.toStringAsFixed(0)}%' : _meterPlaceholder,
          progress: cpuPct != null ? cpuPct / 100 : 0,
        ),
      ],
    );
  }

  String get _meterPlaceholder =>
      widget.runtime.connection.isConnected ? 'Loading' : 'Offline';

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
          trailing: HarrborButton(
            key: const ValueKey('open_customise_canvas'),
            label: 'Open',
            variant: HarrborButtonVariant.primary,
            onPressed: widget.onOpenCustomise,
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
              HarrborButton(
                label: wp.isSyncing ? 'Syncing' : 'Sync',
                busy: wp.isSyncing,
                onPressed: () => wp.syncFromServer(),
              ),
              if (wp.items.any((e) => e.localFile != null))
                HarrborButton(
                  label: 'Next',
                  onPressed: wp.nextWallpaper,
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
          trailing: HarrborSelect<int>(
            semanticLabel: 'Wallpaper rotation',
            value: [0, 15, 30, 60].contains(wp.rotationMinutes)
                ? wp.rotationMinutes
                : 30,
            options: const [
              HarrborOption(value: 0, label: 'Off'),
              HarrborOption(value: 15, label: '15 min'),
              HarrborOption(value: 30, label: '30 min'),
              HarrborOption(value: 60, label: '1 hour'),
            ],
            onChanged: (v) {
              settings.setShared<int>(
                HarrborSettingKeys.wallpaperRotationMinutes,
                v,
              );
              wp.enableAutoRotation();
            },
          ),
        ),
      if (_matches('wallpaper collection folder yours umbrel group look'))
        _SettingsRow(
          icon: Icons.collections_outlined,
          title: 'Wallpaper collection',
          subtitle: 'Choose which folder rotates.',
          trailing: HarrborSelect<String>(
            semanticLabel: 'Wallpaper collection',
            value: wp.activeGroup,
            options: const [
              HarrborOption(value: 'yours', label: 'Yours'),
              HarrborOption(value: 'umbrel', label: 'Umbrel'),
              HarrborOption(value: 'all', label: 'All'),
            ],
            onChanged: (v) {
              settings.setShared<String>(
                HarrborSettingKeys.wallpaperGroup,
                v,
              );
              wp.enableAutoRotation();
            },
          ),
        ),
      if (_matches('home style layout dock menu dial grid look'))
        _SettingsRow(
          icon: Icons.donut_large_outlined,
          title: 'Home style',
          subtitle: 'Dock button + half dial, or classic icon grid.',
          trailing: HarrborSegmented<HubLauncherLayout>(
            options: const [
              HarrborOption(value: HubLauncherLayout.dial, label: 'Dock'),
              HarrborOption(value: HubLauncherLayout.grid, label: 'Menu'),
            ],
            value: widget.layout,
            onChanged: widget.onLayoutChanged,
          ),
        ),
      if (_matches('window glass blur solid frosted transparency look'))
        _SettingsRow(
          icon: Icons.blur_on_outlined,
          title: 'Window glass',
          subtitle: 'Solid saves battery. Blur softens the wallpaper behind windows.',
          trailing: HarrborSegmented<String>(
            options: const [
              HarrborOption(value: 'solid', label: 'Solid'),
              HarrborOption(value: 'frosted', label: 'Blur'),
            ],
            value: widget.glassStyle == 'solid' ? 'solid' : 'frosted',
            onChanged: widget.onGlassStyleChanged,
          ),
        ),
      if (_matches('logo mark brand icon umbrella anchor look'))
        _SettingsRow(
          icon: Icons.auto_awesome_outlined,
          title: 'Logo mark',
          subtitle: 'Shown above the greeting and in the opening animation.',
          trailing: HarrborSelect<String>(
            semanticLabel: 'Logo mark',
            value: HarrborBrandMark.options
                    .any((o) => o.$1 == widget.brandMarkId)
                ? widget.brandMarkId
                : 'umbrella',
            options: [
              for (final opt in HarrborBrandMark.options)
                HarrborOption(value: opt.$1, label: opt.$2),
            ],
            onChanged: widget.onBrandMarkChanged,
          ),
        ),
      if (_matches('display name greeting profile user look'))
        _SettingsRow(
          icon: Icons.person_outline,
          title: 'Display name',
          subtitle: 'Shown in the home screen greeting.',
          trailing: SizedBox(
            width: 170,
            child: HarrborField(
              key: const ValueKey('display_name_field'),
              controller: _nameController,
              hint: 'Your name',
              onSubmitted: widget.onDisplayNameChanged,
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
              HarrborButton(
                label: 'Play',
                icon: Icons.play_arrow_rounded,
                onPressed: widget.onPreviewBootAnimation,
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
              HarrborButton(
                label: 'Install APK',
                icon: Icons.android_outlined,
                onPressed: _showInstallApkDialog,
              ),
              const SizedBox(width: 8),
            ],
            HarrborButton(
              key: const ValueKey('add_custom_app'),
              label: 'Add app',
              icon: Icons.add_rounded,
              variant: HarrborButtonVariant.primary,
              onPressed: () => _showAppEditor(),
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
                      HarrborButton(
                        label: 'Open',
                        compact: true,
                        onPressed: () => widget.onLaunchApp(app),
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
                HarrborButton(label: 'Devices', onPressed: _showSessionsDialog),
              if (isConnected)
                HarrborButton(label: 'Sign out', onPressed: _signOut),
              if (widget.onOpenSignIn != null && !isConnected)
                HarrborButton(
                  key: const ValueKey('open_signin_screen'),
                  label: 'Sign in',
                  variant: HarrborButtonVariant.primary,
                  onPressed: widget.onOpenSignIn,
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
        child: HarrborWindow(
          overWindow: true,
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
        child: HarrborWindow(
          overWindow: true,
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

  static const Map<int, String> _updateIntervals = {
    0: 'Off',
    60: 'Every hour',
    360: 'Every 6 hours',
    1440: 'Every day',
    10080: 'Every week',
  };

  String _lastChecked(HarrborUpdateController updater) {
    final at = updater.lastCheckedAt;
    if (at == null || updater.status == HarrborUpdateStatus.checking) return '';
    final minutes = DateTime.now().difference(at).inMinutes;
    if (minutes < 1) return ' Checked just now.';
    if (minutes < 60) return ' Checked $minutes min ago.';
    return ' Checked ${minutes ~/ 60} h ago.';
  }

  Widget? _buildSystemSection(HarrborThemeTokens t, ModuleRegistry registry) {
    final updater = widget.runtime.updater;
    final checkMinutes = widget.runtime.settings.resolve<int>(
      HarrborSettingKeys.updateCheckMinutes,
      device: widget.previewDevice,
      fallback: HarrborSettingKeys.defaultUpdateCheckMinutes,
    );
    final testBuilds = widget.runtime.settings.resolve<bool>(
      HarrborSettingKeys.updateTestBuilds,
      device: widget.previewDevice,
      fallback: HarrborSettingKeys.defaultUpdateTestBuilds,
    );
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
    final showUpdates = _matches('update updates app version release install check automatic timer interval test beta builds');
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
                    trailing: HarrborButton(
                      key: const ValueKey('open_backups_sheet'),
                      label: 'Open',
                      onPressed: _openBackupsSheet,
                    ),
                  ),
                if (showMcp)
                  _SettingsRow(
                    icon: Icons.hub_outlined,
                    highlightedIcon: m?['service_active'] == true,
                    title: 'Remote access',
                    subtitle: mcpSubtitle,
                    trailing: HarrborButton(
                      key: const ValueKey('open_mcp_control_sheet'),
                      label: 'Open',
                      onPressed: _openMcpControlSheet,
                    ),
                  ),
                if (showUpdates)
                  _SettingsRow(
                    icon: Icons.system_update_alt,
                    highlightedIcon: updater.hasUpdate,
                    title: 'App updates',
                    subtitle: updater.errorMessage ??
                        (updater.statusMessage != null
                            ? '${updater.statusMessage}${_lastChecked(updater)}'
                            : 'Current version: v${updater.currentVersion}'),
                    trailing: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        HarrborButton(
                          key: const ValueKey('check_app_updates'),
                          label: 'Check now',
                          busy: updater.status == HarrborUpdateStatus.checking,
                          onPressed:
                              busy ? null : () => updater.checkForUpdates(),
                        ),
                        if (updater.hasUpdate)
                          HarrborButton(
                            key: const ValueKey('install_app_update'),
                            label:
                                'Update to v${updater.availableRelease!.version}',
                            variant: HarrborButtonVariant.primary,
                            onPressed: busy
                                ? null
                                : () => updater.installAvailableUpdate(),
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
                if (showUpdates)
                  _SettingsRow(
                    icon: Icons.schedule_outlined,
                    title: 'Check automatically',
                    subtitle: 'How often Harrbor looks for a new version.',
                    trailing: HarrborSelect<int>(
                      key: const ValueKey('update_check_interval'),
                      semanticLabel: 'Check for updates',
                      value: _updateIntervals.containsKey(checkMinutes)
                          ? checkMinutes
                          : HarrborSettingKeys.defaultUpdateCheckMinutes,
                      options: [
                        for (final e in _updateIntervals.entries)
                          HarrborOption(value: e.key, label: e.value),
                      ],
                      onChanged: (v) => widget.runtime.settings.setShared<int>(
                        HarrborSettingKeys.updateCheckMinutes,
                        v,
                      ),
                    ),
                  ),
                if (showUpdates)
                  _SettingsRow(
                    icon: Icons.science_outlined,
                    title: 'Test builds',
                    subtitle: 'Also offer early versions that are still being tested.',
                    trailing: Switch(
                      key: const ValueKey('update_test_builds'),
                      value: testBuilds,
                      onChanged: busy
                          ? null
                          : (v) {
                              widget.runtime.settings.setShared<bool>(
                                HarrborSettingKeys.updateTestBuilds,
                                v,
                              );
                              updater.includeTestBuilds = v;
                              updater.checkForUpdates();
                            },
                    ),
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
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          HarrborButton(
                            key: const ValueKey('test_server_connection'),
                            label: _testingServer ? 'Testing' : 'Test connection',
                            icon: Icons.wifi_tethering,
                            busy: _testingServer,
                            onPressed: _testServerConnection,
                          ),
                          HarrborButton(
                            key: const ValueKey('push_server_settings'),
                            label: _syncingServer ? 'Syncing' : 'Sync now',
                            icon: Icons.cloud_upload_outlined,
                            variant: HarrborButtonVariant.primary,
                            busy: _syncingServer,
                            onPressed: _pushPreferencesToServer,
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
                  trailing: HarrborSegmented<bool>(
                    options: [
                      const HarrborOption(value: false, label: 'All devices'),
                      HarrborOption(value: true, label: 'This ${device.label.toLowerCase()}'),
                    ],
                    value: widget.applyAsDeviceOverride,
                    onChanged: widget.onApplyScopeChanged,
                  ),
                ),
              if (showDiagnostics)
                _SettingsRow(
                  icon: Icons.health_and_safety_outlined,
                  title: 'Module diagnostics',
                  subtitle: _healthReports.isEmpty
                      ? 'Verify every installed module self-check.'
                      : '${_healthReports.values.where((r) => r.status == ModuleHealthStatus.healthy).length}/${_healthReports.length} healthy.',
                  trailing: HarrborButton(
                    key: const ValueKey('run_health_checks'),
                    label: _checkingHealth ? 'Checking' : 'Run checks',
                    busy: _checkingHealth,
                    onPressed: _runHealthChecks,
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
                  trailing: HarrborButton(
                    label: 'Copy',
                    icon: Icons.copy_rounded,
                    onPressed: _copySnapshot,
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
