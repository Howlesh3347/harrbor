import 'package:material_ui/material_ui.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';

import 'bootstrap.dart';

void main() {
  final runtime = bootstrapHarrbor();
  runApp(HarrborApp(runtime: runtime));
}

class HarrborApp extends StatelessWidget {
  const HarrborApp({super.key, required this.runtime});

  final HarrborRuntime runtime;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Harrbor',
      debugShowCheckedModeBanner: false,
      theme: HarrborTheme.dark(),
      home: HarrborShell(runtime: runtime),
    );
  }
}

enum _ShellDestination { hub, settings }

class HarrborShell extends StatefulWidget {
  const HarrborShell({super.key, required this.runtime});

  final HarrborRuntime runtime;

  @override
  State<HarrborShell> createState() => _HarrborShellState();
}

class _HarrborShellState extends State<HarrborShell> {
  _ShellDestination _destination = _ShellDestination.hub;
  String? _activeModuleId;
  late DeviceKind _previewDevice;
  bool _applyAsDeviceOverride = false;

  @override
  void initState() {
    super.initState();
    _previewDevice = widget.runtime.defaultDeviceKind;
  }

  void _openModule(String moduleId) {
    setState(() {
      _destination = _ShellDestination.hub;
      _activeModuleId = moduleId;
    });
  }

  void _returnToHub() {
    setState(() {
      _activeModuleId = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.runtime.registry,
      builder: (context, _) {
        final t = HarrborTheme.tokensOf(context);
        final registry = widget.runtime.registry;
        final activeModule =
            _activeModuleId == null ? null : registry.byId(_activeModuleId!);

        // If the currently open module was disabled/uninstalled, return smoothly to Hub.
        final moduleAvailable = activeModule != null &&
            registry.isEnabled(activeModule.id, _previewDevice);

        final host = ModuleHost(
          deviceKind: _previewDevice,
          settings: widget.runtime.settings,
          storage: widget.runtime.storage,
          openModule: _openModule,
        );

        final Widget body = switch (_destination) {
          _ShellDestination.hub => moduleAvailable
              ? Column(
                  children: [
                    _ModuleHeaderBar(
                      module: activeModule,
                      onBack: _returnToHub,
                    ),
                    Expanded(child: activeModule.buildHome(context, host)),
                  ],
                )
              : _HubHomeView(
                  modules: registry.enabledModulesFor(_previewDevice),
                  deviceKind: _previewDevice,
                  onOpenModule: _openModule,
                  onOpenSettings: () => setState(() {
                    _destination = _ShellDestination.settings;
                    _activeModuleId = null;
                  }),
                ),
          _ShellDestination.settings => _AppManagerSettingsView(
              runtime: widget.runtime,
              previewDevice: _previewDevice,
              applyAsDeviceOverride: _applyAsDeviceOverride,
              onPreviewDeviceChanged: (kind) =>
                  setState(() => _previewDevice = kind),
              onApplyScopeChanged: (isOverride) =>
                  setState(() => _applyAsDeviceOverride = isOverride),
            ),
        };

        return LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= HarrborTheme.desktopBreakpoint;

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

class _HubHomeView extends StatelessWidget {
  const _HubHomeView({
    required this.modules,
    required this.deviceKind,
    required this.onOpenModule,
    required this.onOpenSettings,
  });

  final List<HarrborModule> modules;
  final DeviceKind deviceKind;
  final ValueChanged<String> onOpenModule;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);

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
                  'Harrbor',
                  style: TextStyle(
                    color: t.textPrimary,
                    fontSize: 28,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: t.spaceXs),
                Text(
                  'Personal workspace · ${deviceKind.label} profile',
                  style: TextStyle(color: t.textMuted, fontSize: 13),
                ),
              ],
            ),
            HarrborStatusBadge(
              label: '${modules.length} active modules',
              tone: HarrborBadgeTone.healthy,
            ),
          ],
        ),
        SizedBox(height: t.spaceLg),
        if (modules.isEmpty)
          HarrborEmptyState(
            icon: Icons.extension_off_outlined,
            title: 'No modules enabled',
            message: 'Enable modules in Settings > App & Module Manager.',
            action: FilledButton(
              onPressed: onOpenSettings,
              child: const Text('Open App Manager'),
            ),
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 900
                  ? 3
                  : constraints.maxWidth >= 560
                      ? 2
                      : 1;
              final spacing = t.spaceMd;
              final tileWidth =
                  (constraints.maxWidth - (spacing * (columns - 1))) / columns;

              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final module in modules)
                    SizedBox(
                      width: tileWidth,
                      child: HarrborSurface(
                        variant: module.isCoreProtected
                            ? HarrborSurfaceVariant.framedAccent
                            : HarrborSurfaceVariant.standard,
                        onTap: () => onOpenModule(module.id),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  module.icon,
                                  color: module.isCoreProtected
                                      ? t.accent
                                      : t.textPrimary,
                                  size: 24,
                                ),
                                const Spacer(),
                                HarrborStatusBadge(label: module.category.label),
                              ],
                            ),
                            SizedBox(height: t.spaceMd),
                            Text(
                              module.displayName,
                              style: TextStyle(
                                color: t.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            SizedBox(height: t.spaceXs),
                            Text(
                              module.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: t.textSecondary,
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }
}

class _AppManagerSettingsView extends StatelessWidget {
  const _AppManagerSettingsView({
    required this.runtime,
    required this.previewDevice,
    required this.applyAsDeviceOverride,
    required this.onPreviewDeviceChanged,
    required this.onApplyScopeChanged,
  });

  final HarrborRuntime runtime;
  final DeviceKind previewDevice;
  final bool applyAsDeviceOverride;
  final ValueChanged<DeviceKind> onPreviewDeviceChanged;
  final ValueChanged<bool> onApplyScopeChanged;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final registry = runtime.registry;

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
          'Manage modules, device-specific overrides, and storage fallback.',
          style: TextStyle(color: t.textMuted, fontSize: 13),
        ),
        SizedBox(height: t.spaceLg),
        HarrborWindowFrame(
          title: 'Settings scope',
          subtitle: 'Choose whether toggles apply to all devices or only the selected profile.',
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
                selected: {previewDevice},
                onSelectionChanged: (set) => onPreviewDeviceChanged(set.first),
              ),
              FilterChip(
                label: Text(
                  applyAsDeviceOverride
                      ? 'Save as ${previewDevice.label} override'
                      : 'Save as shared setting',
                ),
                selected: applyAsDeviceOverride,
                onSelected: onApplyScopeChanged,
              ),
            ],
          ),
        ),
        SizedBox(height: t.spaceLg),
        HarrborWindowFrame(
          title: 'App & Module Manager',
          subtitle: 'Disable or swap optional modules without affecting the core hub.',
          variant: HarrborSurfaceVariant.standard,
          bodyPadding: EdgeInsets.zero,
          child: Column(
            children: [
              for (int i = 0; i < registry.modules.length; i++) ...[
                if (i > 0) Divider(height: 1, color: t.borderSubtle),
                _ModuleToggleRow(
                  module: registry.modules[i],
                  registry: registry,
                  device: previewDevice,
                  applyAsDeviceOverride: applyAsDeviceOverride,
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
            title: runtime.storage.name,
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
