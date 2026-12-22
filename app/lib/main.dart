import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
import 'services/platform_updater.dart';
import 'services/session_store.dart';
import 'services/update_apply.dart';

Future<void> main(List<String> args) async {
  // A freshly downloaded update starts itself this way to replace the old copy.
  if (Platform.isWindows && args.contains(kApplyUpdateFlag)) {
    await runApplyUpdate(args);
    exit(0);
  }
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final runtime = bootstrapHarrbor(
    persistence: defaultSettingsPersistence(),
    sessionPersistence: SessionPersistence(),
  );
  runtime.loadPersistedSettings();
  runApp(HarrborApp(runtime: runtime, checkForUpdates: true));
}

class HarrborApp extends StatelessWidget {
  const HarrborApp({
    super.key,
    required this.runtime,
    this.showBootOverlay = true,
    this.checkForUpdates = false,
  });

  final HarrborRuntime runtime;
  final bool showBootOverlay;

  /// Off in tests, which must not reach GitHub.
  final bool checkForUpdates;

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
          builder: (context, child) => HarrborToastScope(
            controller: runtime.notifications,
            // Above the navigator, so messages show over viewers and dialogs.
            child: HarrborToastHost(
              controller: runtime.notifications,
              child: child ?? const SizedBox.shrink(),
            ),
          ),
          home: AnimatedTheme(
            data: HarrborTheme.dark(tokens),
            duration: const Duration(milliseconds: 600),
            child: HarrborShell(
              runtime: runtime,
              showBootOverlay: showBootOverlay,
              checkForUpdates: checkForUpdates,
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
    this.checkForUpdates = false,
  });

  final HarrborRuntime runtime;
  final bool showBootOverlay;
  final bool checkForUpdates;

  @override
  State<HarrborShell> createState() => _HarrborShellState();
}

class _HarrborShellState extends State<HarrborShell>
    with WidgetsBindingObserver {
  _OverlayMode _overlay = _OverlayMode.none;
  String? _activeModuleId;
  final List<String> _openModuleIds = [];
  bool _dialOpen = false;
  late DeviceKind _previewDevice;
  bool _applyAsDeviceOverride = false;
  late bool _bootVisible;
  Timer? _updateTimer;
  Timer? _firstUpdateCheck;
  String? _notifiedUpdateVersion;
  final Set<String> _approvedLaunchers = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _previewDevice = widget.runtime.defaultDeviceKind;
    final bootEnabled = widget.runtime.settings.resolve<bool>(
      HarrborSettingKeys.hubBootAnimation,
      device: _previewDevice,
      fallback: HarrborSettingKeys.defaultBootAnimation,
    );
    _bootVisible = widget.showBootOverlay && bootEnabled;
    widget.runtime.notifications.suspended = _bootVisible;
    widget.runtime.updater.addListener(_onUpdaterChanged);
    // A short tick that asks "is a check due?", so changing the interval in
    // Settings takes effect without a restart.
    _updateTimer = Timer.periodic(
      const Duration(minutes: 5),
      (_) => _checkForUpdatesIfDue(),
    );
    // Shortly after opening, once saved settings are loaded.
    if (widget.checkForUpdates) {
      _firstUpdateCheck =
          Timer(const Duration(seconds: 5), _checkForUpdatesIfDue);
    }
    _loadApprovedLaunchers();
    _reportLastUpdate();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.runtime.updater.removeListener(_onUpdaterChanged);
    _updateTimer?.cancel();
    _firstUpdateCheck?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final client = widget.runtime.connection.client;
      if (client != null) {
        unawaited(
          widget.runtime.pullSettingsQuietly(client).catchError((_) {}),
        );
      }
      _checkForUpdatesIfDue();
    }
  }

  void _checkForUpdatesIfDue() {
    if (!widget.checkForUpdates) return;
    final settings = widget.runtime.settings;
    final updater = widget.runtime.updater;
    updater.includeTestBuilds = settings.resolve<bool>(
      HarrborSettingKeys.updateTestBuilds,
      device: _previewDevice,
      fallback: HarrborSettingKeys.defaultUpdateTestBuilds,
    );
    final minutes = settings.resolve<int>(
      HarrborSettingKeys.updateCheckMinutes,
      device: _previewDevice,
      fallback: HarrborSettingKeys.defaultUpdateCheckMinutes,
    );
    if (updater.isCheckDue(minutes)) updater.checkForUpdates(silent: true);
  }

  void _onUpdaterChanged() {
    final updater = widget.runtime.updater;
    final rel = updater.availableRelease;
    if (updater.hasUpdate &&
        rel != null &&
        rel.version != _notifiedUpdateVersion) {
      _notifiedUpdateVersion = rel.version;
      widget.runtime.notifications.show(
        title: 'Harrbor v${rel.version} is ready',
        message: 'See what is new and update in Settings.',
        icon: Icons.system_update_alt,
        actionLabel: 'Open',
        onAction: _openSettings,
      );
    }
  }

  Future<void> _reportLastUpdate() async {
    final outcome = await takeLastUpdateOutcome();
    if (!mounted || outcome == null) return;
    widget.runtime.notifications.show(
      title: outcome.ok
          ? 'Updated to v${outcome.version}'
          : 'Update to v${outcome.version} did not finish',
      message: outcome.message,
      icon: outcome.ok ? Icons.check_circle_outline : Icons.error_outline,
      actionLabel: outcome.ok ? null : 'Settings',
      onAction: outcome.ok ? null : _openSettings,
    );
  }

  File? _approvedLaunchersFile() {
    if (!Platform.isWindows) return null;
    final local = Platform.environment['LOCALAPPDATA'];
    if (local == null || local.isEmpty) return null;
    return File('$local\\Harrbor\\approved_launchers.json');
  }

  Future<void> _loadApprovedLaunchers() async {
    final file = _approvedLaunchersFile();
    if (file == null || !await file.exists()) return;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is List) {
        _approvedLaunchers.addAll(decoded.map((e) => '$e'));
      }
    } catch (_) {}
  }

  Future<void> _saveApprovedLauncher(String key) async {
    _approvedLaunchers.add(key);
    final file = _approvedLaunchersFile();
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(_approvedLaunchers.toList()));
    } catch (_) {}
  }

  void _openModule(String moduleId) {
    setState(() {
      _dialOpen = false;
      _overlay = _OverlayMode.module;
      _activeModuleId = moduleId;
      // System opens as a modal window and never enters the open-modules bar.
      if (moduleId != 'mod_system') {
        _openModuleIds.remove(moduleId);
        _openModuleIds.add(moduleId);
        if (_openModuleIds.length > 3) {
          _openModuleIds.removeAt(0);
        }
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
    widget.runtime.notifications.suspended = true;
  }

  Future<void> _openCustomApp(InstalledAppEntry app) async {
    setState(() => _dialOpen = false);
    if (_previewDevice == DeviceKind.desktop &&
        Platform.isWindows &&
        app.windowsTarget.trim().isNotEmpty) {
      final approvalKey = '${app.id}::${app.windowsTarget.trim()}';
      if (!_approvedLaunchers.contains(approvalKey)) {
        final ok = await showHarrborDialog<bool>(
          context: context,
          title: 'Run ${app.name}?',
          message:
              'This synced launcher wants to run on this PC:\n\n${app.windowsTarget.trim()}\n\nApprove only if you trust this program.',
          actions: const [
            HarrborDialogAction(label: 'Cancel', result: false),
            HarrborDialogAction(
              label: 'Run and remember',
              result: true,
              variant: HarrborButtonVariant.primary,
            ),
          ],
        );
        if (ok != true || !mounted) return;
        await _saveApprovedLauncher(approvalKey);
      }
    }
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
                    foregroundVisible: _overlay == _OverlayMode.none,
                  ),

                  // Every menu and module opens in the same window card.
                  if (_overlay == _OverlayMode.module && moduleAvailable)
                    HarrborWindow(
                      key: ValueKey('window_${activeModule.id}'),
                      size: activeModule.id == 'mod_system'
                          ? HarrborWindowSize.medium
                          : HarrborWindowSize.wide,
                      onClose: activeModule.id == 'mod_system'
                          ? _returnToHub
                          : () => _closeModule(activeModule.id),
                      onTapOutside: _returnToHub,
                      blurBackground: blurWindows,
                      // Only needed to switch between several open modules.
                      footer: openChips.length > 1 && activeModule.id != 'mod_system'
                          ? HarrborOpenModulesBar(
                              chips: openChips,
                              onHome: _returnToHub,
                              onSelect: _openModule,
                              onClose: _closeModule,
                            )
                          : null,
                      child: activeModule.buildHome(context, host),
                    ),

                  if (_overlay == _OverlayMode.settings)
                    HarrborWindow(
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

                  // Studio-style opening mark & circular reveal.
                  if (_bootVisible)
                    Positioned.fill(
                      child: HarrborBootOverlay(
                        markId: brandMarkId,
                        onCompleted: () {
                          if (mounted) {
                            setState(() => _bootVisible = false);
                            widget.runtime.notifications.suspended = false;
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
