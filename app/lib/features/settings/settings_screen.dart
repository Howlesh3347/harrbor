import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../bootstrap.dart';

enum _SettingsSection {
  all,
  appearance,
  modules,
  storageSync,
  health;

  String get label => switch (this) {
        _SettingsSection.all => 'All',
        _SettingsSection.appearance => 'Appearance',
        _SettingsSection.modules => 'Apps & Modules',
        _SettingsSection.storageSync => 'Storage & Sync',
        _SettingsSection.health => 'Health',
      };

  IconData get icon => switch (this) {
        _SettingsSection.all => Icons.tune_outlined,
        _SettingsSection.appearance => Icons.palette_outlined,
        _SettingsSection.modules => Icons.extension_outlined,
        _SettingsSection.storageSync => Icons.cloud_sync_outlined,
        _SettingsSection.health => Icons.verified_user_outlined,
      };
}

/// Categorized Settings and App & Module Manager screen with live search,
/// visual wallpaper presets, per-device override controls, and health checks.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.runtime,
    required this.previewDevice,
    required this.applyAsDeviceOverride,
    required this.displayName,
    required this.greetingMode,
    required this.customGreeting,
    required this.wallpaperId,
    required this.layout,
    required this.liteMode,
    required this.bootAnimation,
    required this.onPreviewDeviceChanged,
    required this.onApplyScopeChanged,
    required this.onDisplayNameChanged,
    required this.onGreetingModeChanged,
    required this.onCustomGreetingChanged,
    required this.onWallpaperChanged,
    required this.onLayoutChanged,
    required this.onLiteModeChanged,
    required this.onBootAnimationChanged,
  });

  final HarrborRuntime runtime;
  final DeviceKind previewDevice;
  final bool applyAsDeviceOverride;
  final String displayName;
  final HubGreetingMode greetingMode;
  final String customGreeting;
  final String wallpaperId;
  final HubLauncherLayout layout;
  final bool liteMode;
  final bool bootAnimation;
  final ValueChanged<DeviceKind> onPreviewDeviceChanged;
  final ValueChanged<bool> onApplyScopeChanged;
  final ValueChanged<String> onDisplayNameChanged;
  final ValueChanged<HubGreetingMode> onGreetingModeChanged;
  final ValueChanged<String> onCustomGreetingChanged;
  final ValueChanged<String> onWallpaperChanged;
  final ValueChanged<HubLauncherLayout> onLayoutChanged;
  final ValueChanged<bool> onLiteModeChanged;
  final ValueChanged<bool> onBootAnimationChanged;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  _SettingsSection _section = _SettingsSection.all;
  String _query = '';
  late final TextEditingController _searchController;
  late final TextEditingController _nameController;
  late final TextEditingController _customGreetingController;
  late final TextEditingController _serverUrlController;
  late final TextEditingController _apiTokenController;
  Map<String, ModuleHealthReport> _healthReports = {};
  bool _checkingHealth = false;
  HarrborApiHealth? _apiHealth;
  bool _testingServer = false;
  bool _syncingServer = false;

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _nameController = TextEditingController(text: widget.displayName);
    _customGreetingController =
        TextEditingController(text: widget.customGreeting);
    final initialUrl = widget.runtime.settings.resolve<String>(
      HarrborSettingKeys.syncServerUrl,
      device: widget.previewDevice,
      fallback: HarrborSettingKeys.defaultSyncServerUrl,
    );
    _serverUrlController = TextEditingController(text: initialUrl);
    _apiTokenController = TextEditingController();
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
    _nameController.dispose();
    _customGreetingController.dispose();
    _serverUrlController.dispose();
    _apiTokenController.dispose();
    super.dispose();
  }

  bool _matches(String haystack) {
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return haystack.toLowerCase().contains(q);
  }

  bool _showSection(_SettingsSection section) {
    return _section == _SettingsSection.all || _section == section;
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
      builder: (context) {
        return AlertDialog(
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
        );
      },
    );

    if (confirmed == true) {
      widget.runtime.registry.uninstall(module.id);
    }
  }

  Future<void> _copySnapshot() async {
    final json = widget.runtime.settings.toJsonString();
    await Clipboard.setData(ClipboardData(text: json));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Settings snapshot copied to clipboard.')),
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
    setState(() {
      _apiHealth = health;
      _testingServer = false;
    });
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
      setState(() => _apiHealth = health);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Preferences synced to harrbor-api.')),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Sync failed: $err')),
      );
    } finally {
      if (mounted) setState(() => _syncingServer = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final settings = widget.runtime.settings;
    final registry = widget.runtime.registry;
    final device = widget.previewDevice;
    final overrideCount = settings.overrideCountFor(device);

    final contentChildren = <Widget>[
      _buildScopeBar(t, device, overrideCount),
      SizedBox(height: t.spaceLg),
      if (_showSection(_SettingsSection.appearance) &&
          _matches(
            'appearance wallpaper layout dial grid greeting display name boot lite glass',
          )) ...[
        _buildAppearanceSection(t),
        SizedBox(height: t.spaceLg),
      ],
      if (_showSection(_SettingsSection.modules))
        _buildModulesSection(t, registry, device),
      if (_showSection(_SettingsSection.storageSync) &&
          _matches('storage fallback sync snapshot json backup')) ...[
        SizedBox(height: t.spaceLg),
        _buildStorageAndSyncSection(t),
      ],
      if (_showSection(_SettingsSection.health) &&
          _matches(
            'health diagnostics check status system core update updates version release install',
          )) ...[
        SizedBox(height: t.spaceLg),
        _buildHealthSection(t, registry),
      ],
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop =
            constraints.maxWidth >= HarrborTheme.desktopBreakpoint;

        final header = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Settings',
              style: TextStyle(
                color: t.textPrimary,
                fontSize: 28,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: t.spaceXs),
            Text(
              'Preferences sync across devices unless overridden for a single profile.',
              style: TextStyle(color: t.textMuted, fontSize: 13),
            ),
            SizedBox(height: t.spaceMd),
            HarrborSearchField(
              controller: _searchController,
              hintText: 'Search settings or modules',
              onChanged: (value) => setState(() => _query = value),
            ),
          ],
        );

        if (isDesktop) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 232,
                child: Container(
                  padding: EdgeInsets.all(t.spaceMd),
                  decoration: BoxDecoration(
                    color: t.surfaceSubtle,
                    border: Border(right: BorderSide(color: t.borderSubtle)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const HarrborSectionHeader(title: 'Categories'),
                      for (final section in _SettingsSection.values) ...[
                        HarrborSidebarNavItem(
                          icon: section.icon,
                          label: section.label,
                          selected: _section == section,
                          badgeCount: section == _SettingsSection.modules
                              ? registry.modules.length
                              : null,
                          onTap: () => setState(() => _section = section),
                        ),
                        const SizedBox(height: 4),
                      ],
                      const Spacer(),
                      HarrborSurface(
                        variant: HarrborSurfaceVariant.subtle,
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Profile overrides',
                              style: TextStyle(
                                color: t.textMuted,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '$overrideCount active on ${device.label}',
                              style: TextStyle(
                                color: t.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: EdgeInsets.all(t.spaceLg),
                  children: [
                    header,
                    SizedBox(height: t.spaceLg),
                    ...contentChildren,
                  ],
                ),
              ),
            ],
          );
        }

        return ListView(
          padding: EdgeInsets.all(t.spaceMd),
          children: [
            header,
            SizedBox(height: t.spaceMd),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final section in _SettingsSection.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(section.label),
                        selected: _section == section,
                        onSelected: (_) => setState(() => _section = section),
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(height: t.spaceMd),
            ...contentChildren,
          ],
        );
      },
    );
  }

  Widget _buildScopeBar(
    HarrborThemeTokens t,
    DeviceKind device,
    int overrideCount,
  ) {
    return HarrborSurface(
      variant: HarrborSurfaceVariant.subtle,
      padding: EdgeInsets.all(t.spaceMd),
      child: Wrap(
        spacing: t.spaceSm,
        runSpacing: t.spaceSm,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SegmentedButton<DeviceKind>(
            segments: const [
              ButtonSegment(
                value: DeviceKind.desktop,
                label: Text('Desktop'),
                icon: Icon(Icons.desktop_windows_outlined),
              ),
              ButtonSegment(
                value: DeviceKind.android,
                label: Text('Android'),
                icon: Icon(Icons.phone_android_outlined),
              ),
            ],
            selected: {device},
            onSelectionChanged: (set) =>
                widget.onPreviewDeviceChanged(set.first),
          ),
          FilterChip(
            key: const ValueKey('scope_override_chip'),
            label: Text(
              widget.applyAsDeviceOverride
                  ? 'Save as ${device.label} override'
                  : 'Save as shared setting',
            ),
            selected: widget.applyAsDeviceOverride,
            onSelected: widget.onApplyScopeChanged,
          ),
          if (overrideCount > 0)
            TextButton(
              onPressed: () =>
                  widget.runtime.settings.clearAllOverridesFor(device),
              child: Text('Reset $overrideCount overrides'),
            ),
        ],
      ),
    );
  }

  Widget _buildAppearanceSection(HarrborThemeTokens t) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const HarrborSectionHeader(title: 'Appearance'),
        HarrborWindowFrame(
          title: 'Hub appearance',
          subtitle: 'Launcher mode, ambient wallpaper, greeting, and effects.',
          bodyPadding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.all(t.spaceMd),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Wallpaper preset',
                      style: TextStyle(
                        color: t.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 10),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final cols = constraints.maxWidth >= 640
                            ? 4
                            : constraints.maxWidth >= 320
                                ? 2
                                : 1;
                        const gap = 10.0;
                        final width =
                            (constraints.maxWidth - gap * (cols - 1)) / cols;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: [
                            for (final preset in HarrborWallpapers.presets)
                              SizedBox(
                                width: width,
                                child: HarrborWallpaperSwatchCard(
                                  preset: preset,
                                  selected: widget.wallpaperId == preset.id,
                                  onTap: () =>
                                      widget.onWallpaperChanged(preset.id),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: t.borderSubtle),
              HarrborSettingsRow(
                title: 'Launcher layout',
                subtitle: 'Switch between the radial App Dial and module grid.',
                trailing: SegmentedButton<HubLauncherLayout>(
                  segments: const [
                    ButtonSegment(
                      value: HubLauncherLayout.dial,
                      label: Text('Dial'),
                    ),
                    ButtonSegment(
                      value: HubLauncherLayout.grid,
                      label: Text('Grid'),
                    ),
                  ],
                  selected: {widget.layout},
                  onSelectionChanged: (set) =>
                      widget.onLayoutChanged(set.first),
                ),
              ),
              Divider(height: 1, color: t.borderSubtle),
              HarrborSettingsRow(
                title: 'Greeting mode',
                subtitle: 'Show time-of-day greeting, custom text, or hide it.',
                trailing: DropdownButtonHideUnderline(
                  child: DropdownButton<HubGreetingMode>(
                    value: widget.greetingMode,
                    dropdownColor: t.surfaceElevated,
                    items: [
                      for (final mode in HubGreetingMode.values)
                        DropdownMenuItem(value: mode, child: Text(mode.label)),
                    ],
                    onChanged: (mode) {
                      if (mode != null) widget.onGreetingModeChanged(mode);
                    },
                  ),
                ),
              ),
              if (widget.greetingMode == HubGreetingMode.timeOfDay) ...[
                Divider(height: 1, color: t.borderSubtle),
                HarrborSettingsRow(
                  title: 'Display name',
                  subtitle: 'Updates in place with an underline swap transition.',
                  trailing: SizedBox(
                    width: 150,
                    child: TextField(
                      key: const ValueKey('display_name_field'),
                      controller: _nameController,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (val) {
                        final trimmed = val.trim();
                        if (trimmed.isNotEmpty) {
                          widget.onDisplayNameChanged(trimmed);
                        }
                      },
                      decoration: const InputDecoration(
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ),
              ],
              if (widget.greetingMode == HubGreetingMode.custom) ...[
                Divider(height: 1, color: t.borderSubtle),
                HarrborSettingsRow(
                  title: 'Custom greeting',
                  subtitle: 'Short phrase displayed above the launcher.',
                  trailing: SizedBox(
                    width: 180,
                    child: TextField(
                      controller: _customGreetingController,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (val) =>
                          widget.onCustomGreetingChanged(val.trim()),
                      decoration: const InputDecoration(
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                ),
              ],
              Divider(height: 1, color: t.borderSubtle),
              HarrborSettingsRow(
                title: 'Opening animation',
                subtitle: 'Play the brief anchor emblem transition on launch.',
                trailing: Switch(
                  value: widget.bootAnimation,
                  onChanged: widget.onBootAnimationChanged,
                ),
              ),
              Divider(height: 1, color: t.borderSubtle),
              HarrborSettingsRow(
                title: 'Lite glass mode',
                subtitle: 'Uses solid dark surfaces instead of backdrop blur.',
                trailing: Switch(
                  key: const ValueKey('toggle_glass_lite'),
                  value: widget.liteMode,
                  onChanged: widget.onLiteModeChanged,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildModulesSection(
    HarrborThemeTokens t,
    ModuleRegistry registry,
    DeviceKind device,
  ) {
    final filtered = registry.modules
        .where(
          (m) => _matches(
            '${m.displayName} ${m.description} ${m.category.label} ${m.id}',
          ),
        )
        .toList(growable: false);

    if (filtered.isEmpty && _query.trim().isNotEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HarrborSectionHeader(
          title: 'Apps & Modules',
          trailing: Text(
            '${filtered.length} installed',
            style: TextStyle(color: t.textMuted, fontSize: 11),
          ),
        ),
        HarrborWindowFrame(
          title: 'App & Module Manager',
          subtitle: 'Toggle, inspect, or remove optional modules safely.',
          bodyPadding: EdgeInsets.zero,
          child: Column(
            children: [
              for (int i = 0; i < filtered.length; i++) ...[
                if (i > 0) Divider(height: 1, color: t.borderSubtle),
                _buildModuleRow(t, registry, filtered[i], device),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildModuleRow(
    HarrborThemeTokens t,
    ModuleRegistry registry,
    HarrborModule module,
    DeviceKind device,
  ) {
    final enabled = registry.isEnabled(module.id, device);
    final hasOverride = registry.hasEnabledOverride(module.id, device);
    final health = _healthReports[module.id];

    return HarrborSettingsRow(
      leading: Icon(
        module.icon,
        color: module.isCoreProtected ? t.accent : t.textSecondary,
      ),
      title: module.displayName,
      subtitle: health != null
          ? '${module.description} · Health: ${health.summary}'
          : module.description,
      badge: module.isCoreProtected
          ? const HarrborStatusBadge(
              label: 'Core',
              tone: HarrborBadgeTone.healthy,
            )
          : HarrborStatusBadge(
              label: hasOverride ? '${device.label} override' : 'Shared',
              tone: hasOverride
                  ? HarrborBadgeTone.warning
                  : HarrborBadgeTone.neutral,
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hasOverride)
            TextButton(
              onPressed: () => registry.clearEnabledOverride(module.id, device),
              child: const Text('Reset'),
            ),
          if (!module.isCoreProtected)
            IconButton(
              tooltip: 'Remove ${module.displayName}',
              onPressed: () => _confirmUninstall(module),
              icon: Icon(
                Icons.delete_outline,
                size: 19,
                color: t.textMuted,
              ),
            ),
          Switch(
            key: ValueKey('toggle_${module.id}'),
            value: enabled,
            onChanged: module.isCoreProtected
                ? null
                : (value) => registry.setEnabled(
                      module.id,
                      value,
                      device: widget.applyAsDeviceOverride ? device : null,
                    ),
          ),
        ],
      ),
    );
  }

  Widget _buildStorageAndSyncSection(HarrborThemeTokens t) {
    final health = _apiHealth;
    final badgeLabel = health == null
        ? 'Not connected'
        : (health.ok ? 'Connected (v${health.version})' : 'Offline');
    final badgeTone = health == null
        ? HarrborBadgeTone.neutral
        : (health.ok ? HarrborBadgeTone.healthy : HarrborBadgeTone.error);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const HarrborSectionHeader(title: 'Storage & Sync'),
        HarrborWindowFrame(
          title: 'Server sync (harrbor-api)',
          subtitle: 'Syncs lightweight preferences only. Media stays on Google Drive.',
          trailing: HarrborStatusBadge(label: badgeLabel, tone: badgeTone),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('sync_server_url_field'),
                controller: _serverUrlController,
                decoration: const InputDecoration(
                  labelText: 'Server URL',
                  hintText: 'https://api.harrbor.com',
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
                    onPressed: _testingServer ? null : _testServerConnection,
                    icon: const Icon(Icons.wifi_tethering, size: 17),
                    label: Text(
                      _testingServer ? 'Testing...' : 'Test connection',
                    ),
                  ),
                  FilledButton.tonalIcon(
                    key: const ValueKey('push_server_settings'),
                    onPressed: _syncingServer ? null : _pushPreferencesToServer,
                    icon: const Icon(Icons.cloud_upload_outlined, size: 17),
                    label: Text(
                      _syncingServer ? 'Syncing...' : 'Sync preferences',
                    ),
                  ),
                ],
              ),
              if (health != null && !health.ok && health.errorMessage != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    health.errorMessage!,
                    style: TextStyle(color: t.statusError, fontSize: 11.5),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(height: t.spaceMd),
        HarrborWindowFrame(
          title: 'Storage fallback',
          subtitle: 'Non-removable Layer 0 service protecting file access.',
          variant: HarrborSurfaceVariant.subtle,
          bodyPadding: EdgeInsets.zero,
          child: Column(
            children: [
              HarrborSettingsRow(
                leading: Icon(Icons.security_outlined, color: t.statusHealthy),
                title: widget.runtime.storage.name,
                subtitle:
                    'Active when the Files module is disabled or removed.',
                trailing: const HarrborStatusBadge(
                  label: 'Protected',
                  tone: HarrborBadgeTone.healthy,
                ),
              ),
              Divider(height: 1, color: t.borderSubtle),
              HarrborSettingsRow(
                leading: Icon(Icons.sync_outlined, color: t.textSecondary),
                title: 'Preferences snapshot',
                subtitle:
                    'Exports shared and device override preferences as JSON.',
                trailing: OutlinedButton.icon(
                  onPressed: _copySnapshot,
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('Copy JSON'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildHealthSection(HarrborThemeTokens t, ModuleRegistry registry) {
    final reports = _healthReports.values.toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const HarrborSectionHeader(title: 'System & Health'),
        ListenableBuilder(
          listenable: widget.runtime.updater,
          builder: (context, _) => _buildAppUpdatesCard(t),
        ),
        SizedBox(height: t.spaceMd),
        HarrborWindowFrame(
          title: 'Module diagnostics',
          subtitle: 'Runs lightweight self-checks for each installed module.',
          trailing: FilledButton.tonalIcon(
            key: const ValueKey('run_health_checks'),
            onPressed: _checkingHealth ? null : _runHealthChecks,
            icon: const Icon(Icons.play_arrow, size: 18),
            label: Text(_checkingHealth ? 'Checking...' : 'Run health checks'),
          ),
          bodyPadding: EdgeInsets.zero,
          child: reports.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Run health checks to verify all installed modules.',
                  ),
                )
              : Column(
                  children: [
                    for (int i = 0; i < reports.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: t.borderSubtle),
                      HarrborSettingsRow(
                        title: registry.byId(reports[i].moduleId)?.displayName ??
                            reports[i].moduleId,
                        subtitle: reports[i].summary,
                        trailing: HarrborStatusBadge(
                          label: reports[i].status.label,
                          tone: switch (reports[i].status) {
                            ModuleHealthStatus.healthy =>
                              HarrborBadgeTone.healthy,
                            ModuleHealthStatus.degraded =>
                              HarrborBadgeTone.warning,
                            ModuleHealthStatus.unavailable =>
                              HarrborBadgeTone.error,
                          },
                        ),
                      ),
                    ],
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildAppUpdatesCard(HarrborThemeTokens t) {
    final updater = widget.runtime.updater;
    final busy = updater.status == HarrborUpdateStatus.checking ||
        updater.status == HarrborUpdateStatus.downloading ||
        updater.status == HarrborUpdateStatus.installing;
    final (badgeLabel, badgeTone) = switch (updater.status) {
      HarrborUpdateStatus.checking => ('Checking...', HarrborBadgeTone.neutral),
      HarrborUpdateStatus.upToDate => ('Up to date', HarrborBadgeTone.healthy),
      HarrborUpdateStatus.available => (
          'v${updater.availableRelease?.version ?? ''} available',
          HarrborBadgeTone.warning,
        ),
      HarrborUpdateStatus.downloading => (
          'Downloading',
          HarrborBadgeTone.neutral,
        ),
      HarrborUpdateStatus.installing => (
          'Installing',
          HarrborBadgeTone.neutral,
        ),
      HarrborUpdateStatus.readyToInstall => (
          'Ready',
          HarrborBadgeTone.healthy,
        ),
      HarrborUpdateStatus.error => ('Update error', HarrborBadgeTone.error),
      HarrborUpdateStatus.idle => (
          'v${updater.currentVersion}',
          HarrborBadgeTone.neutral,
        ),
    };

    return HarrborWindowFrame(
      title: 'App updates',
      subtitle: 'Current version: v${updater.currentVersion} · Checks GitHub Releases only.',
      trailing: HarrborStatusBadge(label: badgeLabel, tone: badgeTone),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                key: const ValueKey('check_app_updates'),
                onPressed: busy ? null : () => updater.checkForUpdates(),
                icon: const Icon(Icons.refresh, size: 17),
                label: Text(
                  updater.status == HarrborUpdateStatus.checking
                      ? 'Checking...'
                      : 'Check for updates',
                ),
              ),
              if (updater.hasUpdate)
                FilledButton.tonalIcon(
                  key: const ValueKey('install_app_update'),
                  onPressed:
                      busy ? null : () => updater.installAvailableUpdate(),
                  icon: const Icon(Icons.system_update_alt, size: 17),
                  label: Text(
                    'Download & install v${updater.availableRelease!.version}',
                  ),
                ),
            ],
          ),
          if (updater.status == HarrborUpdateStatus.downloading ||
              updater.status == HarrborUpdateStatus.installing) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(value: updater.progress),
          ],
          if (updater.statusMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              updater.statusMessage!,
              style: TextStyle(color: t.textSecondary, fontSize: 12),
            ),
          ],
          if (updater.errorMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              updater.errorMessage!,
              style: TextStyle(color: t.statusError, fontSize: 12),
            ),
          ],
          if (updater.hasUpdate &&
              updater.availableRelease!.releaseNotes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              updater.availableRelease!.releaseNotes.split('\n').take(4).join('\n'),
              style: TextStyle(color: t.textMuted, fontSize: 11.5),
            ),
          ],
        ],
      ),
    );
  }
}
