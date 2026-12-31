import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show FramePhase;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mod_photos/mod_photos.dart';

import 'bootstrap.dart';
import 'features/auth/sign_in_screen.dart';
import 'features/customise/customise_screen.dart';
import 'features/frame/window_frame.dart';
import 'features/hub/hub_screen.dart';
import 'features/look/look_editor.dart';
import 'features/look/look_panel.dart';
import 'features/settings/settings_page.dart';
import 'features/settings/settings_screen.dart';
import 'features/share/share_app.dart';
import 'features/store/app_store.dart';
import 'features/web/web_app_view.dart';
import 'features/web/web_page.dart';
import 'services/app_icon.dart';
import 'services/app_launcher.dart';
import 'services/gigapixel.dart';
import 'services/notices.dart';
import 'services/page_holes.dart';
import 'services/platform_updater.dart';
import 'services/session_store.dart';
import 'services/update_apply.dart';
import 'version.dart';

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
  // Reads only this device's disk. Waiting for it means the first frame
  // already has your logo and wallpaper.
  await runtime
      .loadLocal()
      .timeout(const Duration(seconds: 2), onTimeout: () {});
  runApp(HarrborApp(
    runtime: runtime,
    checkForUpdates: true,
    onOpened: () => unawaited(runtime.connect()),
  ));
}

/// The sheet Android's share menu opens, see `ShareActivity.kt`. It runs beside
/// Harrbor, so it is there at once and Harrbor stays as it is.
@pragma('vm:entry-point')
Future<void> shareMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  final runtime = bootstrapHarrbor(sessionPersistence: SessionPersistence());
  await runtime
      .loadLocal(readOnly: true)
      .timeout(const Duration(seconds: 2), onTimeout: () {});
  runApp(ShareApp(runtime: runtime));
}

class HarrborApp extends StatelessWidget {
  const HarrborApp({
    super.key,
    required this.runtime,
    this.showBootOverlay = true,
    this.checkForUpdates = false,
    this.onOpened,
    this.webPages,
    this.windowFrame,
  });

  final HarrborRuntime runtime;
  final bool showBootOverlay;

  /// Makes the pages server apps are shown in. Null opens them in the browser
  /// where Harrbor cannot show them itself.
  final WebPageMaker? webPages;

  /// Whether Harrbor draws its own window buttons. Defaults to Windows only.
  final bool? windowFrame;

  /// Called once, when the opening animation is over or was not shown. Work
  /// that redraws the app waits for this, so the animation stays smooth.
  final VoidCallback? onOpened;

  /// Off in tests, which must not reach GitHub.
  final bool checkForUpdates;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([runtime.wallpapers, runtime.settings]),
      builder: (context, _) {
        final tokens = harrborTokens(runtime);
        return MaterialApp(
          title: 'Harrbor',
          debugShowCheckedModeBanner: false,
          theme: HarrborTheme.dark(tokens),
          themeAnimationDuration: const Duration(milliseconds: 180),
          builder: (context, child) {
            final app = HarrborToastScope(
              controller: runtime.notifications,
              // Above the navigator, so messages show over viewers and dialogs.
              child: HarrborToastHost(
                controller: runtime.notifications,
                onPlace: (place) => PageHoles.set(
                  'messages',
                  place == null
                      ? null
                      : RRect.fromRectAndRadius(
                          place,
                          Radius.circular(tokens.radiusToast),
                        ),
                ),
                child: child ?? const SizedBox.shrink(),
              ),
            );
            return windowFrame ?? Platform.isWindows
                ? WindowFrame(child: app)
                : app;
          },
          home: HarrborShell(
            runtime: runtime,
            showBootOverlay: showBootOverlay,
            checkForUpdates: checkForUpdates,
            onOpened: onOpened,
            webPages: webPages ?? (canShowWebPages ? makeWebPage : null),
          ),
        );
      },
    );
  }
}

enum _OverlayMode { none, settings, store, module, customise }

class HarrborShell extends StatefulWidget {
  const HarrborShell({
    super.key,
    required this.runtime,
    this.showBootOverlay = true,
    this.checkForUpdates = false,
    this.onOpened,
    this.webPages,
  });

  final HarrborRuntime runtime;
  final WebPageMaker? webPages;
  final bool showBootOverlay;
  final bool checkForUpdates;
  final VoidCallback? onOpened;

  @override
  State<HarrborShell> createState() => _HarrborShellState();
}

class _HarrborShellState extends State<HarrborShell>
    with WidgetsBindingObserver {
  _OverlayMode _overlay = _OverlayMode.none;
  String? _activeModuleId;
  final List<String> _openModuleIds = [];

  /// Server apps that are open, by the same ids as [_openModuleIds].
  final Map<String, ({ServerApp app, WebPage page})> _webApps = {};
  bool _dialOpen = false;
  late final DeviceKind _device = widget.runtime.defaultDeviceKind;
  late bool _bootVisible;
  Future<void>? _wallpaperReady;

  /// The home screen as one still picture while the opening animation plays.
  /// Otherwise it is drawn again under every step of it, blur and all.
  final _still = SnapshotController();
  SettingsPage? _settingsPage;

  /// Part of the home screen whose panel is open, and where it was clicked.
  HubTarget? _editing;
  Offset _editingAt = Offset.zero;
  final _back = HarrborBackStack();
  final _appIcon = AppIcon();
  Timer? _updateTimer;
  Timer? _firstUpdateCheck;
  String? _notifiedUpdateVersion;
  final Set<String> _approvedLaunchers = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final bootEnabled = widget.runtime.settings.resolve<bool>(
      HarrborSettingKeys.hubBootAnimation,
      device: _device,
      fallback: HarrborSettingKeys.defaultBootAnimation,
    );
    _bootVisible = widget.showBootOverlay && bootEnabled;
    widget.runtime.notifications.suspended = _bootVisible;
    widget.runtime.updater.addListener(_onUpdaterChanged);
    widget.runtime.connection.addListener(_onConnection);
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
    if (!_bootVisible) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _opened());
    }
  }

  bool _hasOpened = false;

  /// The home screen is in view: start everything that is not needed for it.
  void _opened() {
    if (_hasOpened || !mounted) return;
    _hasOpened = true;
    widget.onOpened?.call();
    _reportLastUpdate();
    if (widget.checkForUpdates) _startNotices();
    widget.runtime.settings.addListener(_matchAppIcon);
    _matchAppIcon();
    unawaited(widget.runtime.prepareLogos(keptOnly: true));
  }

  /// How smooth the opening was, and where it stopped longest.
  void _reportOpening(HarrborOpeningTimings opening) {
    final frames = opening.frames;
    final hz = View.of(context).display.refreshRate;
    final due = 1000000 / (hz < 30 ? 60 : hz);
    int at(FrameTiming f, FramePhase phase) => f.timestampInMicroseconds(phase);
    int middle(Duration Function(FrameTiming) part) {
      final all = [for (final f in frames) part(f).inMicroseconds]..sort();
      return (all[all.length ~/ 2] / 1000).round();
    }

    // What the eye sees is the time between two pictures.
    final gaps = [
      for (var i = 1; i < frames.length; i++)
        (
          gap: at(frames[i], FramePhase.rasterFinish) -
              at(frames[i - 1], FramePhase.rasterFinish),
          frame: frames[i],
        ),
    ]..sort((a, b) => b.gap.compareTo(a.gap));
    int ms(num micros) => (micros / 1000).round();
    final numbers = {
      'device': _device.name,
      'frames': frames.length,
      'late': gaps.where((g) => g.gap > due * 1.6).length,
      'slowest_ms': gaps.isEmpty ? 0 : ms(gaps.first.gap),
      'build_ms': middle((f) => f.buildDuration),
      'raster_ms': middle((f) => f.rasterDuration),
      'hz': hz.round(),
      'waited_ms': opening.waited.inMilliseconds,
      'stops': [
        for (final g in gaps.take(4))
          [
            ms(at(g.frame, FramePhase.rasterFinish) - opening.startedAt),
            ms(g.gap),
            ms(g.frame.buildDuration.inMicroseconds),
            ms(g.frame.rasterDuration.inMicroseconds),
          ],
      ],
    };
    // Harrbor is still connecting then.
    Timer(const Duration(seconds: 8), () {
      if (!mounted) return;
      widget.runtime.connection.client?.reportOpening(numbers).ignore();
    });
  }

  NoticeWatcher? _notices;

  /// The question about pictures for Gigapixel, while it is on screen.
  String? _upscaleQuestion;
  static const String _upscaleNotice = 'harrbor:upscale';

  void _askToUpscale(SystemNotices system, UpscaleQuestion question) {
    if (!mounted) return;
    final notifications = widget.runtime.notifications;
    if (_upscaleQuestion case final old?) notifications.dismiss(old);
    _upscaleQuestion = notifications.show(
      title: question.title,
      message: question.message,
      icon: Icons.auto_awesome_outlined,
      actionLabel: question.action,
      onAction: _upscale,
      autoDismiss: Duration.zero,
    );
    unawaited(system.show(ServerNotice(
      id: _upscaleNotice,
      app: _upscaleNotice,
      title: question.title,
      message: '${question.message} Click to go on.',
      at: '',
    )));
  }

  void _upscale() {
    if (_upscaleQuestion case final question?) {
      widget.runtime.notifications.dismiss(question);
    }
    _upscaleQuestion = null;
    unawaited(widget.runtime.upscaling?.process());
  }

  /// As a Windows notification, or in Harrbor when that is in front.
  Future<void> _tell(
    SystemNotices system, {
    required String title,
    required String message,
    required String app,
  }) async {
    final notice = ServerNotice(id: title, app: app, title: title, message: message, at: '');
    if (await system.show(notice) || !mounted) return;
    widget.runtime.notifications.show(
      title: title,
      message: message,
      icon: Icons.check_circle_outline,
      actionLabel: 'Open',
      onAction: () => _openNoticeApp(app),
    );
  }

  /// Messages from server apps, such as price alerts.
  void _startNotices() {
    const system = SystemNotices();
    system.onOpened(_openNoticeApp);
    if (Platform.isAndroid) {
      unawaited(system.takeOpened().then((app) {
        if (app != null) _openNoticeApp(app);
      }));
      _watchOnPhone();
      return;
    }
    if (!Platform.isWindows) return;
    if (gigapixelFolder() case final folder?) {
      widget.runtime.upscaling = UpscaleWorker(
        folder: folder,
        client: () => widget.runtime.connection.client,
        when: () => UpscaleWhen.of(widget.runtime.settings.resolve<String>(
          HarrborSettingKeys.appsGigapixel,
          device: _device,
          fallback: UpscaleWhen.ask.name,
        )),
        onAsk: (question) => _askToUpscale(system, question),
        onDone: (count) {
          final many = count == 1 ? '1 picture is' : '$count pictures are';
          _tell(system, title: '$many upscaled', message: 'In Photos now.', app: 'harrbor:photos');
        },
      )..start();
    }
    _notices = NoticeWatcher(
      seenFile: noticesSeenFile(),
      fetch: () async =>
          await widget.runtime.connection.client?.notices() ?? const [],
      show: (notice) async {
        if (await system.show(notice) || !mounted) return;
        widget.runtime.notifications.show(
          title: notice.title,
          message: notice.message,
          icon: Icons.trending_down_rounded,
          actionLabel: 'Open',
          onAction: () => _openNoticeApp(notice.app),
        );
      },
    )..start();
  }

  /// Signed in, there is always something that can have news.
  void _watchOnPhone() {
    if (!widget.checkForUpdates || !Platform.isAndroid || _locked) return;
    unawaited(const SystemNotices().watchOnPhone());
  }

  /// What a tapped notification leads to: an app, by its full name or the first
  /// part of it, or something of Harrbor's own.
  void _openNoticeApp(String urn) {
    if (_locked || !mounted) return;
    switch (urn) {
      case _upscaleNotice:
        return _upscale();
      case 'harrbor:photos':
        return _openPhotos(PhotosSection.all);
      case 'harrbor:automation':
        return _openPhotos(PhotosSection.automation);
      case 'harrbor:store':
        return _openStore();
      case 'harrbor:update':
        return _openSettings(SettingsPage.updates);
      case 'harrbor:install':
        _openSettings(SettingsPage.updates);
        final updater = widget.runtime.updater;
        unawaited(updater
            .checkForUpdates()
            .then((_) => updater.installAvailableUpdate()));
        return;
    }
    final app = widget.runtime.serverApps.byUrn(urn) ??
        widget.runtime.serverApps.apps
            .where((a) => a.urn.startsWith('$urn:'))
            .firstOrNull;
    if (app != null && mounted && !_locked) unawaited(_openServerApp(app));
  }

  void _matchAppIcon() => unawaited(
        _appIcon.apply(HomeLook.of(widget.runtime.settings, _device).logoId),
      );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_bootVisible && _wallpaperReady == null) {
      final wallpaper = _loadWallpaper();
      _wallpaperReady = Future.wait([
        if (wallpaper != null) wallpaper,
        widget.runtime.prepareLogos(keptOnly: true),
      ]);
    }
  }

  /// Loads the wallpaper before the opening animation uncovers it.
  Future<void>? _loadWallpaper() {
    final file = widget.runtime.wallpapers.activePhotoFile;
    if (file == null) return null;
    final look = HomeLook.of(widget.runtime.settings, _device);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return precacheImage(
      HarrborWallpaperBackdrop.providerFor(
        file,
        physicalSize: MediaQuery.sizeOf(context) * dpr,
        frame: _frame,
        physicalBlur: look(LookSliders.wallpaperBlur) * dpr,
      ),
      context,
      onError: (_, __) {},
    );
  }

  WallpaperFrame get _frame {
    final wp = widget.runtime.wallpapers;
    return wp.frameFor(wp.activeItem?.id);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.runtime.updater.removeListener(_onUpdaterChanged);
    widget.runtime.connection.removeListener(_onConnection);
    widget.runtime.settings.removeListener(_matchAppIcon);
    _still.dispose();
    _updateTimer?.cancel();
    _firstUpdateCheck?.cancel();
    _notices?.dispose();
    for (final open in _webApps.values) {
      open.page.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final client = widget.runtime.connection.client;
      if (client != null) {
        unawaited(
          widget.runtime
              .pullSettingsQuietly(client)
              .then((_) => widget.runtime.serverApps.refresh())
              .catchError((_) {}),
        );
      }
      _checkForUpdatesIfDue();
    }
  }

  void _checkForUpdatesIfDue() {
    if (!widget.checkForUpdates) return;
    final settings = widget.runtime.settings;
    final updater = widget.runtime.updater;
    final minutes = settings.resolve<int>(
      HarrborSettingKeys.updateCheckMinutes,
      device: _device,
      fallback: HarrborSettingKeys.defaultUpdateCheckMinutes,
    );
    if (updater.isCheckDue(minutes)) updater.checkForUpdates(silent: true);
  }

  void _onUpdaterChanged() {
    final updater = widget.runtime.updater;
    final rel = updater.availableRelease;
    if (updater.hasUpdate &&
        rel != null &&
        !_locked && // The sign-in screen has its own update button.
        rel.version != _notifiedUpdateVersion) {
      _notifiedUpdateVersion = rel.version;
      widget.runtime.notifications.show(
        title: 'Harrbor v${rel.version} is ready',
        message: 'See what is new and update in Settings.',
        icon: Icons.system_update_alt,
        actionLabel: 'Open',
        onAction: () => _openSettings(SettingsPage.updates),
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
      message: outcome.ok ? kWhatsNew.text : outcome.message,
      icon: outcome.ok ? Icons.check_circle_outline : Icons.error_outline,
      actionLabel: outcome.ok ? null : 'Settings',
      onAction: outcome.ok ? null : () => _openSettings(SettingsPage.updates),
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

  void _openPhotos(PhotosSection section) {
    final photos = widget.runtime.registry.byId('mod_photos');
    if (photos is! PhotosModule) return;
    photos.section.value = section;
    _openModule(photos.id);
  }

  void _openModule(String moduleId) {
    setState(() {
      _editing = null;
      _dialOpen = false;
      _overlay = _OverlayMode.module;
      _activeModuleId = moduleId;
      // System opens as a modal window and never enters the open-modules bar.
      if (moduleId != 'mod_system') {
        _openModuleIds.remove(moduleId);
        _openModuleIds.add(moduleId);
        if (_openModuleIds.length > 3) {
          _forgetWebApp(_openModuleIds.removeAt(0));
        }
      }
    });
  }

  /// Closes the page of a server app, once its window is gone.
  void _forgetWebApp(String id) {
    final open = _webApps.remove(id);
    if (open == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => open.page.dispose());
  }

  void _closeModule(String moduleId) {
    _forgetWebApp(moduleId);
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

  void _openSettings([SettingsPage? page]) {
    if (_locked) return;
    setState(() {
      _dialOpen = false;
      _editing = null;
      _settingsPage = page;
      _overlay = _OverlayMode.settings;
    });
  }

  bool get _appsFull => widget.runtime.settings.resolve<bool>(
        HarrborSettingKeys.appsFull,
        device: _device,
        fallback: false,
      );

  bool _toldAboutTab = false;

  /// Remembered for the next app too, on this kind of device.
  void _toggleFull() {
    final full = !_appsFull;
    widget.runtime.settings
        .setDeviceOverride(HarrborSettingKeys.appsFull, _device, full);
    if (!full || _toldAboutTab) return;
    _toldAboutTab = true;
    widget.runtime.notifications.show(
      title: 'Full screen',
      message: 'Home and your apps are in the tab on the edge. Drag it to move it.',
      icon: Icons.open_in_full_rounded,
    );
  }

  /// The controls of an app that fills the screen. [page] is null for Files.
  Widget _edgePanel(List<HubItem> items, WebPage? page) {
    final settings = widget.runtime.settings;
    final id = _activeModuleId!;
    return HarrborEdgePanel(
      key: const ValueKey('edge'),
      place: HarrborEdgePlace.parse(settings.resolve<String>(
        HarrborSettingKeys.appsTab,
        device: _device,
        fallback: '',
      )),
      onMoved: (place) => settings.setDeviceOverride(
        HarrborSettingKeys.appsTab,
        _device,
        '$place',
      ),
      busy: page?.loading ?? false,
      onShape: page?.drawsOnTop ?? false
          ? (shape) => PageHoles.set('edge', shape)
          : null,
      onTabPlace: PageHoles.keepBackAwayFrom,
      apps: [
        for (final item in items)
          if (_openModuleIds.contains(item.id))
            HarrborEdgeApp(
              id: item.id,
              label: item.label,
              icon: item.icon,
              image: item.image,
              color: item.color,
              isActive: id == item.id,
            ),
        // Open, but not on the dial: a hidden app, or the server's own page.
        for (final open in _openModuleIds)
          if (_webApps[open] case final app?
              when !items.any((item) => item.id == open))
            HarrborEdgeApp(
              id: open,
              label: app.app.name,
              icon: Icons.public_outlined,
              isActive: id == open,
            ),
      ],
      actions: [
        if (page != null)
          HarrborEdgeAction(
            id: 'reload',
            label: 'Reload',
            icon: Icons.refresh_rounded,
            onTap: page.reload,
          ),
        HarrborEdgeAction(
          id: 'window',
          label: 'Window',
          icon: Icons.close_fullscreen_rounded,
          onTap: _toggleFull,
        ),
      ],
      onHome: _returnToHub,
      onSelect: _openModule,
      onCloseApp: _closeModule,
    );
  }

  void _openCustomise() {
    setState(() {
      _editing = null;
      _dialOpen = false;
      _overlay = _OverlayMode.customise;
    });
  }

  late bool _locked = widget.runtime.needsSignIn;

  /// Signing out, here or from another device, closes everything that is open.
  void _onConnection() {
    if (_locked == widget.runtime.needsSignIn) return;
    setState(() {
      _locked = !_locked;
      _overlay = _OverlayMode.none;
      _dialOpen = false;
      _editing = null;
      _activeModuleId = null;
    });
    if (!_locked) return _watchOnPhone();
    _openModuleIds.clear();
    _webApps.keys.toList().forEach(_forgetWebApp);
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  bool _connecting = false;

  Future<void> _reconnect() async {
    if (_connecting) return;
    _connecting = true;
    await widget.runtime.connect();
    _connecting = false;
    if (!mounted || _locked || widget.runtime.connection.isConnected) return;
    widget.runtime.notifications.show(
      title: 'Still offline',
      message: 'The server did not answer.',
      icon: Icons.cloud_off_outlined,
    );
  }

  void _previewBootAnimation() {
    setState(() {
      _overlay = _OverlayMode.none;
      _dialOpen = false;
      _wallpaperReady = null;
      _bootVisible = true;
    });
    widget.runtime.notifications.suspended = true;
  }

  Future<void> _openCustomApp(InstalledAppEntry app) async {
    setState(() => _dialOpen = false);
    if (_device == DeviceKind.desktop &&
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
    final outcome = await launchInstalledApp(app, _device);
    if (!mounted) return;
    widget.runtime.notifications.show(
      title: app.name,
      message: outcome.message,
      icon: outcome.ok ? iconForAppKey(app.iconKey) : Icons.info_outline,
    );
  }

  void _openStore() => setState(() {
        _overlay = _OverlayMode.store;
        _dialOpen = false;
        _editing = null;
      });

  /// [page] by a link that is already signed in, so an app never asks again
  /// inside Harrbor. Falls back to the page itself.
  Future<Uri> _entrance(Uri page) async {
    try {
      final link = widget.runtime.connection.client?.entrance(page);
      return link == null ? page : await link.timeout(const Duration(seconds: 5));
    } catch (_) {
      return page;
    }
  }

  /// Opens the maker's own Android app when it is on this phone, else the app's
  /// page in a Harrbor window. [web] always opens the page.
  Future<void> _openServerApp(ServerApp app, {bool web = false}) async {
    setState(() => _dialOpen = false);
    final notifications = widget.runtime.notifications;
    if (!app.isRunning) {
      notifications.show(
        title: '${app.name} is not running',
        message: 'Start it in the app store.',
        icon: Icons.dns_outlined,
        actionLabel: 'Open',
        onAction: _openStore,
      );
      return;
    }
    final package = web ? null : phoneAppFor(app.urn);
    if (package != null && await openPhoneApp(package)) return;
    if (!mounted) return;
    final url = Uri.tryParse(app.url);
    if (widget.webPages != null && url?.scheme == 'https') {
      final id = '${HubItem.serverPrefix}${app.urn}';
      if (_webApps[id]?.page.home != url) {
        _forgetWebApp(id);
        _webApps[id] = (app: app, page: widget.webPages!(url!, start: _entrance(url)));
      }
      _openModule(id);
      return;
    }
    if (!await openWebAddress(app.url)) {
      notifications.show(
        title: app.name,
        message: 'Could not open ${app.url}',
        icon: Icons.info_outline,
      );
    }
  }

  /// Closes whatever is on top: submenu, window, panel, dial. False when only
  /// the home screen is left.
  bool _handleBack() {
    if (_bootVisible) return true;
    if (_back.handleBack()) return true;
    if (_editing != null) {
      setState(() => _editing = null);
      return true;
    }
    if (_overlay == _OverlayMode.module && _activeModuleId != null) {
      if (_activeModuleId == 'mod_system') {
        _returnToHub();
      } else {
        _closeModule(_activeModuleId!);
      }
      return true;
    }
    if (_overlay != _OverlayMode.none) {
      _returnToHub();
      return true;
    }
    if (_dialOpen) {
      setState(() => _dialOpen = false);
      return true;
    }
    return false;
  }

  void _openItem(String id) {
    if (id == HubItem.settingsId) {
      _openSettings();
    } else if (id == HubItem.storeId) {
      _openStore();
    } else if (id.startsWith('app:')) {
      for (final app in widget.runtime.installedApps.apps) {
        if ('app:${app.id}' == id) unawaited(_openCustomApp(app));
      }
    } else if (id.startsWith(HubItem.serverPrefix)) {
      final app = widget.runtime.serverApps
          .byUrn(id.substring(HubItem.serverPrefix.length));
      if (app != null) unawaited(_openServerApp(app));
    } else {
      _openModule(id);
    }
  }

  /// Right-click or hold on the home screen. Empty wallpaper opens a short
  /// menu; anything else opens its own panel.
  void _onContext(HubTarget target, Offset at) {
    if (target.element != HomeElement.wallpaper) {
      setState(() {
        _editing = target;
        _editingAt = at;
      });
      return;
    }
    showHarrborMenu(
      context,
      position: at,
      items: [
        HarrborMenuItem(
          label: 'Edit home screen',
          icon: Icons.tune_rounded,
          onSelected: _openCustomise,
        ),
        HarrborMenuItem(
          label: 'Next wallpaper',
          icon: Icons.skip_next_rounded,
          onSelected: widget.runtime.wallpapers.nextWallpaper,
        ),
        HarrborMenuItem(
          label: 'Adjust wallpaper',
          icon: Icons.brightness_6_outlined,
          onSelected: () => setState(() {
            _editing = target;
            _editingAt = at;
          }),
        ),
        HarrborMenuItem(
          label: 'All wallpapers',
          icon: Icons.collections_outlined,
          onSelected: () => _openSettings(SettingsPage.wallpaper),
        ),
        HarrborMenuItem(
          label: 'Settings',
          icon: Icons.settings_outlined,
          onSelected: _openSettings,
        ),
      ],
    );
  }

  /// The panel beside what was clicked on wide screens, along the bottom or
  /// top edge on phones, wherever it does not cover the part being changed.
  Widget _editPanel(List<HubItem> items) {
    final target = _editing!;
    final panel = LookPanel(
      editor: LookEditor(settings: widget.runtime.settings, device: _device),
      target: target,
      items: items,
      onClose: () => setState(() => _editing = null),
      onNextWallpaper: widget.runtime.wallpapers.nextWallpaper,
      onOpenWallpapers: () => _openSettings(SettingsPage.wallpaper),
      onSelect: (next) => setState(() {
        _editing = next;
        _dialOpen = next.element == HomeElement.dial;
      }),
    );
    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= HarrborTheme.desktopBreakpoint;
          final pad = MediaQuery.paddingOf(context);
          final Widget placed;
          if (wide) {
            const width = 330.0;
            final toRight = _editingAt.dx + width + 32 < box.maxWidth;
            final low = _editingAt.dy > box.maxHeight / 2;
            placed = Positioned(
              left: (toRight ? _editingAt.dx + 16 : _editingAt.dx - width - 16)
                  .clamp(12.0, box.maxWidth - width - 12),
              width: width,
              top: low ? 24 : (_editingAt.dy - 24).clamp(24.0, box.maxHeight / 2),
              bottom: 24,
              child: Align(
                alignment: low ? Alignment.bottomCenter : Alignment.topCenter,
                child: panel,
              ),
            );
          } else {
            final atTop = _editingAt.dy > box.maxHeight / 2;
            placed = Positioned(
              left: 12,
              right: 12,
              top: atTop ? pad.top + 12 : box.maxHeight * 0.48,
              bottom: atTop ? box.maxHeight * 0.48 : pad.bottom + 12,
              child: Align(
                alignment: atTop ? Alignment.topCenter : Alignment.bottomCenter,
                child: panel,
              ),
            );
          }
          return Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => setState(() => _editing = null),
                ),
              ),
              placed,
            ],
          );
        },
      ),
    );
  }

  /// The wallpaper with the window blur baked in, for windows to show behind
  /// them. Null when windows are plain.
  Widget? _windowBackdrop(HomeLook look) {
    if (!look.blurWindows) return null;
    return HarrborWallpaperBackdrop(
      wallpaperId: look.fallbackWallpaperId,
      photoFile: widget.runtime.wallpapers.activePhotoFile,
      frame: _frame,
      dim: look(LookSliders.wallpaperDim),
      blur: look(LookSliders.windowBlur),
      child: const SizedBox.expand(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final runtime = widget.runtime;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        // Nothing left to close: leave Harrbor, as Back does on any home page.
        if (!didPop && !_handleBack()) unawaited(SystemNavigator.pop());
      },
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): _handleBack,
          const SingleActivator(LogicalKeyboardKey.comma, control: true):
              _openSettings,
        },
        child: Focus(
          autofocus: true,
          child: HarrborBackScope(
            stack: _back,
            child: ListenableBuilder(
              listenable: Listenable.merge([
                runtime.registry,
                runtime.settings,
                runtime.updater,
                runtime.installedApps,
                runtime.serverApps,
                runtime.wallpapers,
                runtime.connection,
              ]),
              builder: _content,
            ),
          ),
        ),
      ),
    );
  }

  Widget _opening(HomeLook look) => HarrborBootOverlay(
        key: const ValueKey('opening'),
        markId: look.logoId,
        ready: _wallpaperReady,
        onStart: () => _still.allowSnapshotting = true,
        onTimings: widget.checkForUpdates ? _reportOpening : null,
        onCompleted: () {
          if (!mounted) return;
          _still.allowSnapshotting = false;
          setState(() => _bootVisible = false);
          widget.runtime.notifications.suspended = false;
          _opened();
        },
      );

  Widget _content(BuildContext context, Widget? _) {
    final runtime = widget.runtime;
    final registry = runtime.registry;
    final look = HomeLook.of(runtime.settings, _device);
    // Nothing of Harrbor is built behind the sign-in, so there is no way past.
    if (_locked) {
      return Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            SignInScreen(
              key: const ValueKey('sign_in'),
              runtime: runtime,
              brandMarkId: look.logoId,
              wallpaperId: look.fallbackWallpaperId,
            ),
            if (_bootVisible) _opening(look),
          ],
        ),
      );
    }
    final items = hubItems(
      modules: registry.enabledModulesFor(_device),
      apps: runtime.installedApps.apps,
      serverApps: runtime.serverApps.apps,
      serverLogo: runtime.serverLogo,
      look: look,
    );
    final active = _activeModuleId == null ? null : registry.byId(_activeModuleId!);
    final backdrop = _overlay == _OverlayMode.none ? null : _windowBackdrop(look);
    final webApp = _webApps[_activeModuleId];
    final chips = [
      for (final id in _openModuleIds)
        if (_webApps[id] case final open?)
          HarrborOpenModuleChip(
            id: id,
            label: open.app.name,
            icon: Icons.public_outlined,
            isActive: id == _activeModuleId,
          )
        else if (registry.byId(id) != null)
          HarrborOpenModuleChip(
            id: id,
            label: registry.byId(id)!.displayName,
            icon: registry.byId(id)!.icon,
            isActive: id == _activeModuleId,
          ),
    ];

    // Only needed to switch between several open modules.
    final openModules = chips.length > 1 && _activeModuleId != 'mod_system'
        ? HarrborOpenModulesBar(
            chips: chips,
            onHome: _returnToHub,
            onSelect: _openModule,
            onClose: _closeModule,
          )
        : null;

    return Scaffold(
      resizeToAvoidBottomInset: _overlay != _OverlayMode.none || _editing != null,
      body: Stack(
        fit: StackFit.expand,
        children: [
          SnapshotWidget(
            controller: _still,
            autoresize: true,
            child: HubScreen(
              key: const ValueKey('hub'),
              look: look,
              items: items,
              photoFile: runtime.wallpapers.activePhotoFile,
              frame: _frame,
              isDialOpen: _dialOpen,
              onToggleDial: () => setState(() => _dialOpen = !_dialOpen),
              onOpenItem: _openItem,
              onContext: _onContext,
              selected: _editing,
              showOfflinePill: runtime.connection.health?.ok == false,
              onRetryConnection: _reconnect,
              showUpdateBadge: runtime.updater.hasUpdate,
              onOpenUpdates: () => _openSettings(SettingsPage.updates),
              foregroundVisible: _overlay == _OverlayMode.none,
            ),
          ),
          if (_overlay == _OverlayMode.none && _editing != null) _editPanel(items),

          // Every menu and module opens in the same window card.
          if (_overlay == _OverlayMode.module &&
              active != null &&
              registry.isEnabled(active.id, _device))
            HarrborWindow(
              key: ValueKey('window_${active.id}'),
              size: switch (active.id) {
                'mod_system' => HarrborWindowSize.medium,
                'mod_photos' => HarrborWindowSize.large,
                _ => HarrborWindowSize.wide,
              },
              onClose: active.id == 'mod_system'
                  ? _returnToHub
                  : () => _closeModule(active.id),
              onTapOutside: _returnToHub,
              full: active.id != 'mod_system' && _appsFull,
              onToggleFull: active.id == 'mod_system' ? null : _toggleFull,
              backdrop: backdrop,
              footer: _appsFull ? null : openModules,
              child: active.buildHome(
                context,
                ModuleHost(
                  deviceKind: _device,
                  settings: runtime.settings,
                  storage: runtime.storage,
                  openModule: _openModule,
                  connection: runtime.connection,
                ),
              ),
            ),
          if (_overlay == _OverlayMode.module && webApp != null)
            TooltipVisibility(
              key: ValueKey('window_$_activeModuleId'),
              // They would open behind the page.
              visible: !webApp.page.drawsOnTop,
              child: HarrborWindow(
                size: HarrborWindowSize.large,
                onClose: () => _closeModule(_activeModuleId!),
                onTapOutside: _returnToHub,
                full: _appsFull,
                onToggleFull: _toggleFull,
                backdrop: backdrop,
                footer: _appsFull ? null : openModules,
                child: WebAppView(
                  key: ObjectKey(webApp.page),
                  name: webApp.app.name,
                  page: webApp.page,
                  logo: webApp.app.urn.startsWith('_')
                      ? null
                      : runtime.serverLogo(webApp.app),
                ),
              ),
            ),
          if (_overlay == _OverlayMode.module &&
              _appsFull &&
              _activeModuleId != 'mod_system' &&
              (webApp != null || active != null))
            webApp == null
                ? _edgePanel(items, null)
                : Positioned.fill(
                    key: const ValueKey('edge'),
                    child: ListenableBuilder(
                      listenable: webApp.page,
                      builder: (_, __) => Stack(
                        children: [_edgePanel(items, webApp.page)],
                      ),
                    ),
                  ),
          if (_overlay == _OverlayMode.settings)
            HarrborWindow(
              key: const ValueKey('window_settings'),
              onClose: _returnToHub,
              backdrop: backdrop,
              child: SettingsScreen(
                runtime: runtime,
                initialPage: _settingsPage,
                onLaunchApp: _openCustomApp,
                onOpenEditor: _openCustomise,
                onReconnect: _reconnect,
              ),
            ),
          if (_overlay == _OverlayMode.store)
            HarrborWindow(
              key: const ValueKey('window_store'),
              onClose: _returnToHub,
              backdrop: backdrop,
              child: AppStoreView(
                runtime: runtime,
                openApp: _openServerApp,
                openWebVersion: (app) => _openServerApp(app, web: true),
              ),
            ),
          if (_overlay == _OverlayMode.customise)
            CustomiseScreen(
              key: const ValueKey('customise'),
              runtime: runtime,
              initialDevice: _device,
              onClose: _returnToHub,
              onOpenWallpapers: () => _openSettings(SettingsPage.wallpaper),
              onPlayOpening: _previewBootAnimation,
            ),
          if (_bootVisible) _opening(look),
        ],
      ),
    );
  }
}
