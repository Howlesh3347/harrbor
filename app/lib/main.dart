import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'bootstrap.dart';
import 'features/auth/sign_in_screen.dart';
import 'features/customise/customise_screen.dart';
import 'features/hub/hub_screen.dart';
import 'features/settings/settings_screen.dart';
import 'services/app_launcher.dart';
import 'services/session_store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final runtime = bootstrapHarrbor(
    persistence: defaultSettingsPersistence(),
    sessionPersistence: SessionPersistence(),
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
    return ListenableBuilder(
      listenable: runtime.wallpapers,
      builder: (context, _) {
        final tokens = HarrborThemeTokens.darkDefaults.withBrand(
          runtime.wallpapers.activeBrandColor,
        );
        return MaterialApp(
          title: 'Harrbor',
          debugShowCheckedModeBanner: false,
          theme: HarrborTheme.dark(tokens),
          home: AnimatedTheme(
            data: HarrborTheme.dark(tokens),
            duration: const Duration(milliseconds: 600),
            child: HarrborShell(
              runtime: runtime,
              showBootOverlay: showBootOverlay,
            ),
          ),
        );
      },
    );
  }
}

enum _OverlayMode { none, settings, module, customise, signIn }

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
  _OverlayMode _overlay = _OverlayMode.none;
  String? _activeModuleId;
  final List<String> _openModuleIds = [];
  bool _dialOpen = false;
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
      _dialOpen = false;
      _overlay = _OverlayMode.module;
      _activeModuleId = moduleId;
      _openModuleIds.remove(moduleId);
      _openModuleIds.add(moduleId);
      if (_openModuleIds.length > 3) {
        _openModuleIds.removeAt(0);
      }
    });
  }

  void _closeModule(String moduleId) {
    setState(() {
      _openModuleIds.remove(moduleId);
      if (_activeModuleId == moduleId) {
        if (_openModuleIds.isNotEmpty) {
          _activeModuleId = _openModuleIds.last;
        } else {
          _activeModuleId = null;
          _overlay = _OverlayMode.none;
        }
      }
    });
  }

  void _returnToHub() {
    setState(() {
      _dialOpen = false;
      _overlay = _OverlayMode.none;
      _activeModuleId = null;
    });
  }

  void _openSettings() {
    setState(() {
      _dialOpen = false;
      _overlay = _OverlayMode.settings;
    });
  }

  void _openCustomise() {
    setState(() {
      _dialOpen = false;
      _overlay = _OverlayMode.customise;
    });
  }

  void _openSignIn() {
    setState(() {
      _dialOpen = false;
      _overlay = _OverlayMode.signIn;
    });
  }

  List<String> _hiddenIdsFor(SettingsStore settings, DeviceKind device) {
    final raw = settings.resolve<String>(
      HarrborSettingKeys.hubHiddenItems,
      device: device,
      fallback: '[]',
    );
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) return decoded.map((e) => '$e').toList();
    } catch (_) {}
    return const [];
  }

  void _previewBootAnimation() {
    setState(() {
      _overlay = _OverlayMode.none;
      _dialOpen = false;
      _bootVisible = true;
    });
  }

  Future<void> _openCustomApp(InstalledAppEntry app) async {
    setState(() => _dialOpen = false);
    final outcome = await launchInstalledApp(app, _previewDevice);
    if (!mounted) return;
    widget.runtime.notifications.show(
      title: app.name,
      message: outcome.message,
      icon: outcome.ok ? iconForAppKey(app.iconKey) : Icons.info_outline,
    );
  }

  void _setSetting<T>(String key, T value, {DeviceKind? device}) {
    if (device == null) {
      widget.runtime.settings.setShared<T>(key, value);
    } else {
      widget.runtime.settings.setDeviceOverride<T>(key, device, value);
    }
  }

  void _handleEscape() {
    if (_overlay != _OverlayMode.none) {
      _returnToHub();
    } else if (_dialOpen) {
      setState(() => _dialOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final merged = Listenable.merge([
      widget.runtime.registry,
      widget.runtime.settings,
      widget.runtime.updater,
      widget.runtime.installedApps,
      widget.runtime.wallpapers,
      widget.runtime.connection,
    ]);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): _handleEscape,
        const SingleActivator(LogicalKeyboardKey.comma, control: true):
            _openSettings,
      },
      child: Focus(
        autofocus: true,
        child: ListenableBuilder(
          listenable: merged,
          builder: (context, _) {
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
            final brandMarkId = settings.resolve<String>(
              HarrborSettingKeys.hubBrandMark,
              device: _previewDevice,
              fallback: HarrborSettingKeys.defaultBrandMark,
            );
            final wallpaperId = settings.resolve<String>(
              HarrborSettingKeys.hubWallpaperId,
              device: _previewDevice,
              fallback: HarrborSettingKeys.defaultWallpaperId,
            );
            final glassStyle = settings.resolve<String>(
              HarrborSettingKeys.hubGlassStyle,
              device: _previewDevice,
              fallback: HarrborSettingKeys.defaultGlassStyle,
            );
            final liteMode = glassStyle == 'solid';
            final blurWindows = glassStyle == 'clear' || glassStyle == 'frosted';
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
            final greetingOffset = settings.resolve<double>(
              HarrborSettingKeys.hubGreetingOffset,
              device: _previewDevice,
              fallback: HarrborSettingKeys.defaultGreetingOffset,
            );
            final dockScale = settings.resolve<double>(
              HarrborSettingKeys.hubDockScale,
              device: _previewDevice,
              fallback: HarrborSettingKeys.defaultDockScale,
            );
            final dockOpacity = settings.resolve<double>(
              HarrborSettingKeys.hubDockOpacity,
              device: _previewDevice,
              fallback: HarrborSettingKeys.defaultDockOpacity,
            );
            final hidden = _hiddenIdsFor(settings, _previewDevice);
            final visibleModules = registry
                .enabledModulesFor(_previewDevice)
                .where((m) => m.isCoreProtected || !hidden.contains(m.id))
                .toList(growable: false);
            final visibleCustomApps = widget.runtime.installedApps.dialApps
                .where((a) => !hidden.contains('app:${a.id}'))
                .toList(growable: false);

            final targetDevice = _applyAsDeviceOverride ? _previewDevice : null;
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

            final connHealth = widget.runtime.connection.health;
            final showOfflinePill =
                connHealth != null && connHealth.ok == false;

            final openChips = [
              for (final id in _openModuleIds)
                if (registry.byId(id) != null)
                  HarrborOpenModuleChip(
                    id: id,
                    label: registry.byId(id)!.displayName,
                    icon: registry.byId(id)!.icon,
                    isActive: id == _activeModuleId,
                  ),
            ];

            return Scaffold(
              body: Stack(
                fit: StackFit.expand,
                children: [
                  // Home screen always sits on the full-bleed wallpaper underneath.
                  HubScreen(
                    modules: visibleModules,
                    customApps: visibleCustomApps,
                    deviceKind: _previewDevice,
                    displayName: displayName,
                    greetingMode: greetingMode,
                    customGreeting: customGreeting,
                    brandMarkId: brandMarkId,
                    wallpaperId: wallpaperId,
                    photoFile: widget.runtime.wallpapers.activePhotoFile,
                    layout: layout,
                    isDialOpen: _dialOpen,
                    showOfflinePill: showOfflinePill,
                    hasUpdateBadge: widget.runtime.updater.hasUpdate,
                    greetingOffset: greetingOffset,
                    dockScale: dockScale,
                    dockOpacity: dockOpacity,
                    onToggleDial: () => setState(() => _dialOpen = !_dialOpen),
                    onOpenModule: _openModule,
                    onOpenCustomApp: _openCustomApp,
                    onOpenSettings: _openSettings,
                    onRetryConnection: _openSignIn,
                    onOpenCustomise: _openCustomise,
                    onNextWallpaper: widget.runtime.wallpapers.nextWallpaper,
                  ),

                  // Windowed modules layered cleanly over the wallpaper.
                  if (_overlay == _OverlayMode.module && moduleAvailable)
                    if (activeModule.id == 'mod_files')
                      HarrborSheetScaffold(
                        onClose: _returnToHub,
                        blurBackground: blurWindows,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: activeModule.buildHome(context, host),
                        ),
                      )
                    else if (activeModule.id == 'mod_system')
                      HarrborModalWindow(
                        onClose: _returnToHub,
                        blurBackground: blurWindows,
                        child: activeModule.buildHome(context, host),
                      )
                    else
                      Positioned.fill(
                        child: ColoredBox(
                          color: const Color(0xFF0D0D10),
                          child: Stack(
                            children: [
                              Positioned.fill(
                                child: SafeArea(
                                  bottom: false,
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 72),
                                    child: activeModule.buildHome(context, host),
                                  ),
                                ),
                              ),
                              Positioned(
                                bottom: MediaQuery.of(context).padding.bottom + 14,
                                left: 0,
                                right: 0,
                                child: Center(
                                  child: HarrborOpenModulesBar(
                                    chips: openChips,
                                    onHome: _returnToHub,
                                    onSelect: _openModule,
                                    onClose: _closeModule,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                  // Umbrel full-height bottom sheet for Settings.
                  if (_overlay == _OverlayMode.settings)
                    HarrborSheetScaffold(
                      onClose: _returnToHub,
                      blurBackground: blurWindows,
                      child: SettingsScreen(
                        runtime: widget.runtime,
                        previewDevice: _previewDevice,
                        applyAsDeviceOverride: _applyAsDeviceOverride,
                        displayName: displayName,
                        greetingMode: greetingMode,
                        customGreeting: customGreeting,
                        brandMarkId: brandMarkId,
                        wallpaperId: wallpaperId,
                        glassStyle: glassStyle,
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
                        onBrandMarkChanged: (id) => _setSetting<String>(
                          HarrborSettingKeys.hubBrandMark,
                          id,
                          device: targetDevice,
                        ),
                        onWallpaperChanged: (id) => _setSetting<String>(
                          HarrborSettingKeys.hubWallpaperId,
                          id,
                          device: targetDevice,
                        ),
                        onGlassStyleChanged: (style) => _setSetting<String>(
                          HarrborSettingKeys.hubGlassStyle,
                          style,
                          device: targetDevice,
                        ),
                        onLayoutChanged: (next) => _setSetting<String>(
                          HarrborSettingKeys.hubLauncherLayout,
                          next.name,
                          device: targetDevice,
                        ),
                        onBootAnimationChanged: (value) => _setSetting<bool>(
                          HarrborSettingKeys.hubBootAnimation,
                          value,
                          device: targetDevice,
                        ),
                        onPreviewBootAnimation: _previewBootAnimation,
                        onLaunchApp: _openCustomApp,
                        onOpenCustomise: _openCustomise,
                        onOpenSignIn: _openSignIn,
                      ),
                    ),

                  // Live drag-and-drop Customise canvas.
                  if (_overlay == _OverlayMode.customise)
                    Positioned.fill(
                      child: CustomiseScreen(
                        runtime: widget.runtime,
                        initialDevice: _previewDevice,
                        onClose: _returnToHub,
                        onPreviewBoot: _previewBootAnimation,
                      ),
                    ),

                  // Umbrel password + optional 2FA Sign-in overlay.
                  if (_overlay == _OverlayMode.signIn)
                    Positioned.fill(
                      child: SignInScreen(
                        runtime: widget.runtime,
                        brandMarkId: brandMarkId,
                        wallpaperId: wallpaperId,
                        onSignedIn: _returnToHub,
                        onContinueOffline: _returnToHub,
                      ),
                    ),

                  // Non-overlapping notification deck.
                  HarrborNotificationDeck(
                    controller: widget.runtime.notifications,
                  ),

                  // Studio-style opening mark & circular reveal.
                  if (_bootVisible)
                    Positioned.fill(
                      child: HarrborBootOverlay(
                        markId: brandMarkId,
                        onCompleted: () {
                          if (mounted) {
                            setState(() => _bootVisible = false);
                          }
                        },
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
