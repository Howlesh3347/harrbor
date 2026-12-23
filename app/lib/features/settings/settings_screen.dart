import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../bootstrap.dart';
import '../../services/wallpaper_manager.dart';
import '../hub/hub_screen.dart';
import 'backups_sheet.dart';
import 'mcp_control_sheet.dart';
import 'pages/account_page.dart';
import 'pages/advanced_page.dart';
import 'pages/apps_page.dart';
import 'pages/server_apps_page.dart';
import 'pages/themes_page.dart';
import 'pages/updates_page.dart';
import 'pages/wallpaper_page.dart';
import 'server_meters.dart';
import 'settings_page.dart';

/// Settings: a short list of pages with search, and a profile column beside it
/// on wide windows. Pages open inside the same window.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.runtime,
    required this.onLaunchApp,
    required this.onOpenEditor,
    required this.onOpenSignIn,
    this.initialPage,
  });

  final HarrborRuntime runtime;
  final ValueChanged<InstalledAppEntry> onLaunchApp;
  final VoidCallback onOpenEditor;
  final VoidCallback onOpenSignIn;

  /// Opens straight on a page, for links from elsewhere in the app.
  final SettingsPage? initialPage;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late SettingsPage? _page = widget.initialPage;

  /// Picture being adjusted, one level below the wallpaper page.
  HarrborWallpaperItem? _adjusting;
  String _query = '';
  final _search = TextEditingController();
  final _searchFocus = FocusNode();

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _open(SettingsPage page) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _page = page;
      _adjusting = null;
    });
  }

  bool _back() {
    if (_adjusting != null) {
      setState(() => _adjusting = null);
      return true;
    }
    if (_page != null) {
      setState(() => _page = null);
      return true;
    }
    if (_query.isNotEmpty) {
      _clearSearch();
      return true;
    }
    return false;
  }

  void _clearSearch() {
    _search.clear();
    setState(() => _query = '');
  }

  @override
  Widget build(BuildContext context) {
    return HarrborBackHandler(
      onBack: _back,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
            setState(() => _page = _adjusting = null);
            _searchFocus.requestFocus();
          },
        },
        child: LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 820;
            final content = AnimatedSwitcher(
              duration: HarrborTheme.tokensOf(context).motionFast,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween(
                    begin: Offset(child.key == const ValueKey('settings_home') ? -0.03 : 0.03, 0),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: _page == null
                  ? KeyedSubtree(
                      key: const ValueKey('settings_home'),
                      child: _home(wide),
                    )
                  : HarrborSubpage(
                      key: ValueKey('settings_${_page!.name}_${_adjusting?.id}'),
                      onBack: _back,
                      child: _pageContent(_page!, wide),
                    ),
            );
            if (!wide) return content;
            return Padding(
              padding: HarrborWindow.contentPadding(box.maxWidth),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 300,
                    child: HarrborPage(
                      padding: const EdgeInsets.only(bottom: 36),
                      children: [
                        const HarrborWindowHeader(
                          title: 'Settings',
                          clearCloseButton: false,
                        ),
                        const SizedBox(height: 18),
                        _Profile(
                          runtime: widget.runtime,
                          onOpenSignIn: widget.onOpenSignIn,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 36),
                  Expanded(child: content),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _pageContent(SettingsPage page, bool beside) {
    final runtime = widget.runtime;
    return switch (page) {
      SettingsPage.wallpaper => _adjusting == null
          ? WallpaperPage(
              runtime: runtime,
              beside: beside,
              onAdjust: (item) => setState(() => _adjusting = item),
            )
          : WallpaperAdjustPage(
              manager: runtime.wallpapers,
              item: _adjusting!,
              beside: beside,
              onDone: _back,
            ),
      SettingsPage.themes => ThemesPage(runtime: runtime, beside: beside),
      SettingsPage.apps => AppsPage(
          runtime: runtime,
          beside: beside,
          onLaunchApp: widget.onLaunchApp,
        ),
      SettingsPage.serverApps =>
        ServerAppsPage(runtime: runtime, beside: beside),
      SettingsPage.account => AccountPage(
          runtime: runtime,
          beside: beside,
          onOpenSignIn: widget.onOpenSignIn,
        ),
      SettingsPage.backups => BackupsSheet(runtime: runtime, beside: beside),
      SettingsPage.remoteAccess =>
        McpControlSheet(runtime: runtime, beside: beside),
      SettingsPage.updates => UpdatesPage(runtime: runtime, beside: beside),
      SettingsPage.advanced => AdvancedPage(runtime: runtime, beside: beside),
    };
  }

  Widget _home(bool wide) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.runtime.settings,
        widget.runtime.wallpapers,
        widget.runtime.connection,
        widget.runtime.updater,
      ]),
      builder: (context, _) {
        final search = Padding(
          key: const ValueKey('settings_search'),
          padding: EdgeInsets.only(bottom: 18, right: wide ? 44 : 0),
          child: HarrborSearchField(
            controller: _search,
            focusNode: _searchFocus,
            hintText: 'Search settings',
            onChanged: (v) => setState(() => _query = v),
          ),
        );
        final rows = _query.trim().isEmpty ? _groups() : _results();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!wide)
              const Padding(
                padding: EdgeInsets.fromLTRB(18, 22, 18, 16),
                child: HarrborWindowHeader(title: 'Settings'),
              ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: wide ? 0 : 18),
              child: search,
            ),
            Expanded(
              child: HarrborPage(
                padding: EdgeInsets.fromLTRB(wide ? 0 : 18, 0, wide ? 0 : 18, 40),
                children: [
                  if (!wide && _query.trim().isEmpty) ...[
                    _Profile(
                      runtime: widget.runtime,
                      onOpenSignIn: widget.onOpenSignIn,
                    ),
                    const SizedBox(height: 22),
                  ],
                  ...rows,
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _row(SettingsPage page, String subtitle, {String? value, bool on = false}) =>
      HarrborSettingsRow(
        key: ValueKey('open_${page.name}'),
        icon: page.icon,
        highlighted: on,
        title: page.title,
        subtitle: subtitle,
        value: value,
        opensPage: true,
        onTap: () => _open(page),
      );

  List<Widget> _groups() {
    final runtime = widget.runtime;
    final wp = runtime.wallpapers;
    final look = HomeLook.of(runtime.settings, runtime.defaultDeviceKind);
    final online = runtime.connection.isConnected;
    final minutes = wp.rotationMinutes;
    return [
      SettingsGroup(
        title: 'Look',
        children: [
          _row(
            SettingsPage.wallpaper,
            'Gallery, rotation, framing',
            value: minutes > 0 ? 'Every $minutes min' : wp.activeItem?.name,
          ),
          _row(
            SettingsPage.themes,
            'Themes, day and night, transparency',
            value: look.blurWindows ? 'Soft blur' : 'Dark',
          ),
          HarrborSettingsRow(
            key: const ValueKey('open_home'),
            icon: Icons.dashboard_customize_outlined,
            title: 'Edit home screen',
            subtitle: 'Style and apps, for desktop and phone',
            value: look.layout == HubLauncherLayout.dial ? 'Dock' : 'Menu',
            opensPage: true,
            onTap: widget.onOpenEditor,
          ),
        ],
      ),
      SettingsGroup(
        title: 'Apps and account',
        children: [
          _row(SettingsPage.apps, 'Built-in modules and your own apps'),
          _row(SettingsPage.serverApps, 'Install and manage apps on your server'),
          _row(
            SettingsPage.account,
            'Sign-in, two-factor codes, devices',
            value: online ? 'Signed in' : 'Signed out',
          ),
        ],
      ),
      SettingsGroup(
        title: 'System',
        children: [
          _row(SettingsPage.backups, 'Encrypted copies of your server'),
          _row(SettingsPage.remoteAccess, 'Let Claude manage the server'),
          _row(
            SettingsPage.updates,
            'New versions of Harrbor',
            value: runtime.updater.hasUpdate
                ? 'v${runtime.updater.availableRelease!.version} ready'
                : 'v${runtime.updater.currentVersion}',
            on: runtime.updater.hasUpdate,
          ),
          _row(SettingsPage.advanced, 'Server connection and checks'),
        ],
      ),
    ];
  }

  List<Widget> _results() {
    final words = _query.toLowerCase().trim().split(RegExp(r'\s+'));
    final found = [
      for (final entry in kSettingsIndex)
        if (words.every(
          '${entry.$1} ${entry.$2} ${entry.$3?.title ?? 'home screen'}'.toLowerCase().contains,
        ))
          entry,
    ];
    if (found.isEmpty) {
      return [
        HarrborEmptyState(
          icon: Icons.search_off_outlined,
          title: 'No settings match "${_query.trim()}"',
          message: 'Try a word like wallpaper, theme, backup or update.',
          action: HarrborButton(
            key: const ValueKey('clear_settings_search'),
            label: 'Clear search',
            onPressed: _clearSearch,
          ),
        ),
      ];
    }
    return [
      SettingsGroup(
        children: [
          for (final (title, _, page) in found)
            HarrborSettingsRow(
              icon: page?.icon ?? Icons.dashboard_customize_outlined,
              title: title,
              subtitle: page == null
                  ? 'Home screen editor'
                  : (page.title == title ? null : page.title),
              opensPage: true,
              onTap: page == null ? widget.onOpenEditor : () => _open(page),
            ),
        ],
      ),
    ];
  }
}

/// Small live picture of the home screen, who you are, and server meters.
class _Profile extends StatelessWidget {
  const _Profile({required this.runtime, required this.onOpenSignIn});

  final HarrborRuntime runtime;
  final VoidCallback onOpenSignIn;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListenableBuilder(
          listenable: Listenable.merge([
            runtime.settings,
            runtime.wallpapers,
            runtime.connection,
            runtime.updater,
          ]),
          builder: (context, _) => _card(context),
        ),
        ServerMeters(connection: runtime.connection),
      ],
    );
  }

  Widget _card(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final look = HomeLook.of(runtime.settings, runtime.defaultDeviceKind);
    final wp = runtime.wallpapers;
    final greeting = HubScreen.greetingLine(look);
    final health = runtime.connection.health;
    final name = look.displayName.trim();
    final online = runtime.connection.isConnected;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 170,
          child: Stack(
            children: [
              Positioned.fill(
                bottom: 18,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(t.radiusToast),
                  child: HarrborWallpaperBackdrop(
                    wallpaperId: look.fallbackWallpaperId,
                    photoFile: wp.activePhotoFile,
                    frame: wp.frameFor(wp.activeItem?.id, DeviceKind.desktop),
                    dim: look(LookSliders.wallpaperDim),
                    softVignette: false,
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (look.showLogo)
                            HarrborBrandMark(markId: look.logoId, size: 22),
                          if (greeting != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              greeting,
                              style: TextStyle(
                                color: t.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                shadows: const [
                                  Shadow(color: Colors.black, blurRadius: 8),
                                ],
                              ),
                            ),
                          ],
                        ],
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
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [t.brandLightest, t.accent],
                    ),
                    border: Border.all(color: t.canvas, width: 3),
                  ),
                  child: Text(
                    name.isEmpty ? 'H' : name[0].toUpperCase(),
                    style: TextStyle(
                      color: t.textPrimary,
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text.rich(
          TextSpan(
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.8,
            ),
            children: [
              TextSpan(
                text: "${name.isEmpty ? 'Your' : "$name's"} ",
                style: TextStyle(color: t.textPrimary),
              ),
              TextSpan(text: 'Harrbor', style: TextStyle(color: t.textLabel)),
            ],
          ),
        ),
        const SizedBox(height: 14),
        HarrborCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Column(
            children: [
              for (final (label, value) in [
                ('Running', 'v${runtime.updater.currentVersion}'),
                ('Device', runtime.defaultDeviceKind.label),
                (
                  'Server',
                  health?.ok == true ? 'Online (v${health!.version})' : 'Offline',
                ),
              ])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Text(
                        label,
                        style: TextStyle(color: t.textLabel, fontSize: 13),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          value,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color: t.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        if (!online)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: HarrborButton(
              label: 'Sign in',
              variant: HarrborButtonVariant.primary,
              expand: true,
              onPressed: onOpenSignIn,
            ),
          ),
      ],
    );
  }
}
