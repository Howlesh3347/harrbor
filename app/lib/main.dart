import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'bootstrap.dart';
import 'features/hub/hub_screen.dart';

void main() {
  final runtime = bootstrapHarrbor();
  runApp(HarrborApp(runtime: runtime));
}

class HarrborApp extends StatelessWidget {
  const HarrborApp({
    super.key,
    required this.runtime,
    this.showBootOverlay = true,
  });

  final HarrborRuntime runtime;
  final bool showBootOverlay;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Harrbor',
      debugShowCheckedModeBanner: false,
      theme: HarrborTheme.dark(),
      home: HarrborShell(
        runtime: runtime,
        showBootOverlay: showBootOverlay,
      ),
    );
  }
}

enum _ShellDestination { hub, settings }

class HarrborShell extends StatefulWidget {
  const HarrborShell({
    super.key,
    required this.runtime,
    this.showBootOverlay = true,
  });

  final HarrborRuntime runtime;
  final bool showBootOverlay;

  @override
  State<HarrborShell> createState() => _HarrborShellState();
}

class _HarrborShellState extends State<HarrborShell> {
  _ShellDestination _destination = _ShellDestination.hub;
  String? _activeModuleId;
  late DeviceKind _previewDevice;
  bool _applyAsDeviceOverride = false;
  late bool _bootVisible;

  @override
  void initState() {
    super.initState();
    _previewDevice = widget.runtime.defaultDeviceKind;
    final bootEnabled = widget.runtime.settings.resolve<bool>(
      HarrborSettingKeys.hubBootAnimation,
      device: _previewDevice,
      fallback: HarrborSettingKeys.defaultBootAnimation,
    );
    _bootVisible = widget.showBootOverlay && bootEnabled;
  }

  void _openModule(String moduleId) {
    setState(() {
      _destination = _ShellDestination.hub;
      _activeModuleId = moduleId;
    });
  }

  void _returnToHub() {
    setState(() {
      _destination = _ShellDestination.hub;
      _activeModuleId = null;
    });
  }

  void _openSettings() {
    setState(() {
      _destination = _ShellDestination.settings;
      _activeModuleId = null;
    });
  }

  void _setSetting<T>(String key, T value, {DeviceKind? device}) {
    if (device == null) {
      widget.runtime.settings.setShared<T>(key, value);
    } else {
      widget.runtime.settings.setDeviceOverride<T>(key, device, value);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.runtime.registry,
      builder: (context, _) {
        final t = HarrborTheme.tokensOf(context);
        final registry = widget.runtime.registry;
        final settings = widget.runtime.settings;

        final displayName = settings.resolve<String>(
          HarrborSettingKeys.hubDisplayName,
          device: _previewDevice,
          fallback: HarrborSettingKeys.defaultDisplayName,
        );
        final greetingMode = HubGreetingMode.fromStorage(
          settings.resolve<String>(
            HarrborSettingKeys.hubGreetingMode,
            device: _previewDevice,
            fallback: HarrborSettingKeys.defaultGreetingMode,
          ),
        );
        final customGreeting = settings.resolve<String>(
          HarrborSettingKeys.hubCustomGreeting,
          device: _previewDevice,
          fallback: HarrborSettingKeys.defaultCustomGreeting,
        );
        final wallpaperId = settings.resolve<String>(
          HarrborSettingKeys.hubWallpaperId,
          device: _previewDevice,
          fallback: HarrborSettingKeys.defaultWallpaperId,
        );
        final liteMode = settings.resolve<bool>(
          HarrborSettingKeys.hubGlassLiteMode,
          device: _previewDevice,
          fallback: HarrborSettingKeys.defaultGlassLiteMode,
        );
        final layout = HubLauncherLayout.fromStorage(
          settings.resolve<String>(
            HarrborSettingKeys.hubLauncherLayout,
            device: _previewDevice,
            fallback: HarrborSettingKeys.defaultLauncherLayout,
          ),
        );

        final activeModule =
            _activeModuleId == null ? null : registry.byId(_activeModuleId!);
        final moduleAvailable = activeModule != null &&
            registry.isEnabled(activeModule.id, _previewDevice);

        final host = ModuleHost(
          deviceKind: _previewDevice,
          settings: settings,
          storage: widget.runtime.storage,
          openModule: _openModule,
        );

        final targetDevice = _applyAsDeviceOverride ? _previewDevice : null;

        final Widget shellContent;
        if (_destination == _ShellDestination.hub && !moduleAvailable) {
          shellContent = Scaffold(
            body: HubScreen(
              modules: registry.enabledModulesFor(_previewDevice),
              deviceKind: _previewDevice,
              displayName: displayName,
              greetingMode: greetingMode,
              customGreeting: customGreeting,
              wallpaperId: wallpaperId,
              layout: layout,
              liteMode: liteMode,
              onOpenModule: _openModule,
              onOpenSettings: _openSettings,
              onCycleWallpaper: () {
                final next = HarrborWallpapers.nextAfter(wallpaperId);
                _setSetting<String>(
                  HarrborSettingKeys.hubWallpaperId,
                  next.id,
                  device: targetDevice,
                );
              },
              onToggleLayout: () {
                final next = layout == HubLauncherLayout.dial
                    ? HubLauncherLayout.grid
                    : HubLauncherLayout.dial;
                _setSetting<String>(
                  HarrborSettingKeys.hubLauncherLayout,
                  next.name,
                  device: targetDevice,
                );
              },
            ),
          );
        } else {
          final Widget body = switch (_destination) {
            _ShellDestination.hub => Column(
                children: [
                  _ModuleHeaderBar(
                    module: activeModule!,
                    onBack: _returnToHub,
                  ),
                  Expanded(child: activeModule.buildHome(context, host)),
                ],
              ),
            _ShellDestination.settings => _AppManagerSettingsView(
                runtime: widget.runtime,
                previewDevice: _previewDevice,
                applyAsDeviceOverride: _applyAsDeviceOverride,
                displayName: displayName,
                wallpaperId: wallpaperId,
                layout: layout,
                liteMode: liteMode,
                onPreviewDeviceChanged: (kind) =>
                    setState(() => _previewDevice = kind),
                onApplyScopeChanged: (isOverride) =>
                    setState(() => _applyAsDeviceOverride = isOverride),
                onDisplayNameChanged: (name) => _setSetting<String>(
                  HarrborSettingKeys.hubDisplayName,
                  name,
                  device: targetDevice,
                ),
                onWallpaperChanged: (id) => _setSetting<String>(
                  HarrborSettingKeys.hubWallpaperId,
                  id,
                  device: targetDevice,
                ),
                onLayoutChanged: (next) => _setSetting<String>(
                  HarrborSettingKeys.hubLauncherLayout,
                  next.name,
                  device: targetDevice,
                ),
                onLiteModeChanged: (value) => _setSetting<bool>(
                  HarrborSettingKeys.hubGlassLiteMode,
                  value,
                  device: targetDevice,
                ),
              ),
          };

          shellContent = LayoutBuilder(
            builder: (context, constraints) {
              final isDesktop =
                  constraints.maxWidth >= HarrborTheme.desktopBreakpoint;

              if (isDesktop) {
                return Scaffold(
                  body: Row(
                    children: [
                      NavigationRail(
                        selectedIndex: _destination.index,
                        onDestinationSelected: (index) {
                          setState(() {
                            _destination = _ShellDestination.values[index];
                            _activeModuleId = null;
                          });
                        },
                        labelType: NavigationRailLabelType.all,
                        leading: Padding(
                          padding: EdgeInsets.symmetric(vertical: t.spaceMd),
                          child: Icon(Icons.anchor, color: t.accent, size: 28),
                        ),
                        destinations: const [
                          NavigationRailDestination(
                            icon: Icon(Icons.grid_view_outlined),
                            selectedIcon: Icon(Icons.grid_view),
                            label: Text('Hub'),
                          ),
                          NavigationRailDestination(
                            icon: Icon(Icons.settings_outlined),
                            selectedIcon: Icon(Icons.settings),
                            label: Text('Settings'),
                          ),
                        ],
                      ),
                      VerticalDivider(width: 1, color: t.borderSubtle),
                      Expanded(child: SafeArea(child: body)),
                    ],
                  ),
                );
              }

              return Scaffold(
                body: SafeArea(child: body),
                bottomNavigationBar: NavigationBar(
                  selectedIndex: _destination.index,
                  onDestinationSelected: (index) {
                    setState(() {
                      _destination = _ShellDestination.values[index];
                      _activeModuleId = null;
                    });
                  },
                  destinations: const [
                    NavigationDestination(
                      icon: Icon(Icons.grid_view_outlined),
                      selectedIcon: Icon(Icons.grid_view),
                      label: 'Hub',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.settings_outlined),
                      selectedIcon: Icon(Icons.settings),
                      label: 'Settings',
                    ),
                  ],
                ),
              );
            },
          );
        }

        return Stack(
          children: [
            shellContent,
            if (_bootVisible)
              Positioned.fill(
                child: HarrborBootOverlay(
                  onCompleted: () {
                    if (mounted) {
                      setState(() => _bootVisible = false);
                    }
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ModuleHeaderBar extends StatelessWidget {
  const _ModuleHeaderBar({
    required this.module,
    required this.onBack,
  });

  final HarrborModule module;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: t.spaceMd, vertical: t.spaceSm),
      decoration: BoxDecoration(
        color: t.surfaceSubtle,
        border: Border(bottom: BorderSide(color: t.borderSubtle)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back to Hub',
            onPressed: onBack,
            icon: Icon(Icons.arrow_back, color: t.textPrimary),
          ),
          SizedBox(width: t.spaceXs),
          Icon(module.icon, color: t.accent, size: 20),
          SizedBox(width: t.spaceSm),
          Expanded(
            child: Text(
              module.displayName,
              style: TextStyle(
                color: t.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          HarrborStatusBadge(label: module.category.label),
        ],
      ),
    );
  }
}

class _AppManagerSettingsView extends StatefulWidget {
  const _AppManagerSettingsView({
    required this.runtime,
    required this.previewDevice,
    required this.applyAsDeviceOverride,
    required this.displayName,
    required this.wallpaperId,
    required this.layout,
    required this.liteMode,
    required this.onPreviewDeviceChanged,
    required this.onApplyScopeChanged,
    required this.onDisplayNameChanged,
    required this.onWallpaperChanged,
    required this.onLayoutChanged,
    required this.onLiteModeChanged,
  });

  final HarrborRuntime runtime;
  final DeviceKind previewDevice;
  final bool applyAsDeviceOverride;
  final String displayName;
  final String wallpaperId;
  final HubLauncherLayout layout;
  final bool liteMode;
  final ValueChanged<DeviceKind> onPreviewDeviceChanged;
  final ValueChanged<bool> onApplyScopeChanged;
  final ValueChanged<String> onDisplayNameChanged;
  final ValueChanged<String> onWallpaperChanged;
  final ValueChanged<HubLauncherLayout> onLayoutChanged;
  final ValueChanged<bool> onLiteModeChanged;

  @override
  State<_AppManagerSettingsView> createState() =>
      _AppManagerSettingsViewState();
}

class _AppManagerSettingsViewState extends State<_AppManagerSettingsView> {
  late final TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.displayName);
  }

  @override
  void didUpdateWidget(covariant _AppManagerSettingsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.displayName != _nameController.text) {
      _nameController.text = widget.displayName;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final registry = widget.runtime.registry;
    final device = widget.previewDevice;

    return ListView(
      padding: EdgeInsets.all(t.spaceLg),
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
          'Manage hub appearance, modules, device-specific overrides, and storage fallback.',
          style: TextStyle(color: t.textMuted, fontSize: 13),
        ),
        SizedBox(height: t.spaceLg),
        HarrborWindowFrame(
          title: 'Settings scope',
          subtitle:
              'Choose whether changes apply to all devices or only the selected profile.',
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
            ],
          ),
        ),
        SizedBox(height: t.spaceLg),
        HarrborWindowFrame(
          title: 'Hub appearance',
          subtitle: 'Launcher mode, ambient wallpaper, glass blur, and greeting.',
          bodyPadding: EdgeInsets.zero,
          child: Column(
            children: [
              HarrborSettingsRow(
                title: 'Launcher layout',
                subtitle: 'Choose between the radial App Dial and a module grid.',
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
                title: 'Wallpaper preset',
                subtitle: HarrborWallpapers.byId(widget.wallpaperId).description,
                trailing: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    key: const ValueKey('wallpaper_dropdown'),
                    value: HarrborWallpapers.byId(widget.wallpaperId).id,
                    dropdownColor: t.surfaceElevated,
                    items: [
                      for (final preset in HarrborWallpapers.presets)
                        DropdownMenuItem(
                          value: preset.id,
                          child: Text(preset.name),
                        ),
                    ],
                    onChanged: (id) {
                      if (id != null) widget.onWallpaperChanged(id);
                    },
                  ),
                ),
              ),
              Divider(height: 1, color: t.borderSubtle),
              HarrborSettingsRow(
                title: 'Display name',
                subtitle: 'Updates in place with an underline swap animation.',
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
              Divider(height: 1, color: t.borderSubtle),
              HarrborSettingsRow(
                title: 'Lite glass mode',
                subtitle: 'Uses solid dark tint instead of backdrop blur.',
                trailing: Switch(
                  key: const ValueKey('toggle_glass_lite'),
                  value: widget.liteMode,
                  onChanged: widget.onLiteModeChanged,
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: t.spaceLg),
        HarrborWindowFrame(
          title: 'App & Module Manager',
          subtitle:
              'Disable or swap optional modules without affecting the core hub.',
          variant: HarrborSurfaceVariant.standard,
          bodyPadding: EdgeInsets.zero,
          child: Column(
            children: [
              for (int i = 0; i < registry.modules.length; i++) ...[
                if (i > 0) Divider(height: 1, color: t.borderSubtle),
                _ModuleToggleRow(
                  module: registry.modules[i],
                  registry: registry,
                  device: device,
                  applyAsDeviceOverride: widget.applyAsDeviceOverride,
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: t.spaceLg),
        HarrborWindowFrame(
          title: 'Storage fallback',
          subtitle: 'Non-removable Layer 0 service protecting file access.',
          variant: HarrborSurfaceVariant.subtle,
          bodyPadding: EdgeInsets.zero,
          child: HarrborSettingsRow(
            leading: Icon(Icons.security_outlined, color: t.statusHealthy),
            title: widget.runtime.storage.name,
            subtitle: 'Active when the Files module is disabled or removed.',
            trailing: const HarrborStatusBadge(
              label: 'Protected',
              tone: HarrborBadgeTone.healthy,
            ),
          ),
        ),
      ],
    );
  }
}

class _ModuleToggleRow extends StatelessWidget {
  const _ModuleToggleRow({
    required this.module,
    required this.registry,
    required this.device,
    required this.applyAsDeviceOverride,
  });

  final HarrborModule module;
  final ModuleRegistry registry;
  final DeviceKind device;
  final bool applyAsDeviceOverride;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final enabled = registry.isEnabled(module.id, device);
    final hasOverride = registry.hasEnabledOverride(module.id, device);

    return HarrborSettingsRow(
      leading: Icon(
        module.icon,
        color: module.isCoreProtected ? t.accent : t.textSecondary,
      ),
      title: module.displayName,
      subtitle: module.description,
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
          Switch(
            key: ValueKey('toggle_${module.id}'),
            value: enabled,
            onChanged: module.isCoreProtected
                ? null
                : (value) => registry.setEnabled(
                      module.id,
                      value,
                      device: applyAsDeviceOverride ? device : null,
                    ),
          ),
        ],
      ),
    );
  }
}
