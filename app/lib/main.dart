import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'bootstrap.dart';
import 'features/hub/hub_screen.dart';
import 'features/settings/settings_screen.dart';

void main() {
  final runtime = bootstrapHarrbor(
    persistence: defaultSettingsPersistence(),
  );
  runtime.loadPersistedSettings();
  runtime.updater.checkForUpdates(silent: true);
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
      listenable: Listenable.merge([
        widget.runtime.registry,
        widget.runtime.updater,
      ]),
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
        final bootAnimation = settings.resolve<bool>(
          HarrborSettingKeys.hubBootAnimation,
          device: _previewDevice,
          fallback: HarrborSettingKeys.defaultBootAnimation,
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
          connection: widget.runtime.connection,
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
            _ShellDestination.settings => SettingsScreen(
                runtime: widget.runtime,
                previewDevice: _previewDevice,
                applyAsDeviceOverride: _applyAsDeviceOverride,
                displayName: displayName,
                greetingMode: greetingMode,
                customGreeting: customGreeting,
                wallpaperId: wallpaperId,
                layout: layout,
                liteMode: liteMode,
                bootAnimation: bootAnimation,
                onPreviewDeviceChanged: (kind) =>
                    setState(() => _previewDevice = kind),
                onApplyScopeChanged: (isOverride) =>
                    setState(() => _applyAsDeviceOverride = isOverride),
                onDisplayNameChanged: (name) => _setSetting<String>(
                  HarrborSettingKeys.hubDisplayName,
                  name,
                  device: targetDevice,
                ),
                onGreetingModeChanged: (mode) => _setSetting<String>(
                  HarrborSettingKeys.hubGreetingMode,
                  mode.name,
                  device: targetDevice,
                ),
                onCustomGreetingChanged: (text) => _setSetting<String>(
                  HarrborSettingKeys.hubCustomGreeting,
                  text,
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
                onBootAnimationChanged: (value) => _setSetting<bool>(
                  HarrborSettingKeys.hubBootAnimation,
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
                        destinations: [
                          const NavigationRailDestination(
                            icon: Icon(Icons.grid_view_outlined),
                            selectedIcon: Icon(Icons.grid_view),
                            label: Text('Hub'),
                          ),
                          NavigationRailDestination(
                            icon: Badge(
                              isLabelVisible: widget.runtime.updater.hasUpdate,
                              child: const Icon(Icons.settings_outlined),
                            ),
                            selectedIcon: Badge(
                              isLabelVisible: widget.runtime.updater.hasUpdate,
                              child: const Icon(Icons.settings),
                            ),
                            label: const Text('Settings'),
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
                  destinations: [
                    const NavigationDestination(
                      icon: Icon(Icons.grid_view_outlined),
                      selectedIcon: Icon(Icons.grid_view),
                      label: 'Hub',
                    ),
                    NavigationDestination(
                      icon: Badge(
                        isLabelVisible: widget.runtime.updater.hasUpdate,
                        child: const Icon(Icons.settings_outlined),
                      ),
                      selectedIcon: Badge(
                        isLabelVisible: widget.runtime.updater.hasUpdate,
                        child: const Icon(Icons.settings),
                      ),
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
