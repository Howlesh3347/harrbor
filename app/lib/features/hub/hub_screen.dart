import 'dart:io';

import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

/// Maps a stored icon key to a crisp Material icon for custom app launchers.
IconData iconForAppKey(String key) {
  return switch (key.toLowerCase()) {
    'cloud' => Icons.cloud_outlined,
    'layers' => Icons.layers_outlined,
    'image' => Icons.auto_awesome_outlined,
    'photo' => Icons.photo_library_outlined,
    'folder' => Icons.folder_outlined,
    'terminal' => Icons.terminal_outlined,
    'code' => Icons.code_outlined,
    'music' => Icons.music_note_outlined,
    'video' => Icons.play_circle_outline,
    'chart' => Icons.trending_up_outlined,
    _ => Icons.apps_rounded,
  };
}

/// Authentic UmbrelOS 2.0 dark-glass Hub home screen:
/// full-bleed photo wallpaper, zero top bar, centred mark + bold single-weight
/// greeting, and the signature bottom half-circle fan dial (or Menu grid).
class HubScreen extends StatelessWidget {
  const HubScreen({
    super.key,
    required this.modules,
    required this.customApps,
    required this.deviceKind,
    required this.displayName,
    required this.greetingMode,
    required this.customGreeting,
    required this.brandMarkId,
    required this.wallpaperId,
    required this.photoFile,
    required this.layout,
    required this.isDialOpen,
    required this.showOfflinePill,
    required this.hasUpdateBadge,
    required this.onToggleDial,
    required this.onOpenModule,
    required this.onOpenCustomApp,
    required this.onOpenSettings,
    required this.onRetryConnection,
    this.greetingOffset = 0.14,
    this.dockScale = 1.0,
    this.dockOpacity = 0.90,
    this.onOpenCustomise,
    this.onNextWallpaper,
    this.foregroundVisible = true,
  });

  final List<HarrborModule> modules;
  final List<InstalledAppEntry> customApps;
  final DeviceKind deviceKind;
  final String displayName;
  final HubGreetingMode greetingMode;
  final String customGreeting;
  final String brandMarkId;
  final String wallpaperId;
  final File? photoFile;
  final HubLauncherLayout layout;
  final bool isDialOpen;
  final bool showOfflinePill;
  final bool hasUpdateBadge;
  final VoidCallback onToggleDial;
  final ValueChanged<String> onOpenModule;
  final ValueChanged<InstalledAppEntry> onOpenCustomApp;
  final VoidCallback onOpenSettings;
  final VoidCallback onRetryConnection;
  final double greetingOffset;
  final double dockScale;
  final double dockOpacity;
  final VoidCallback? onOpenCustomise;
  final VoidCallback? onNextWallpaper;

  /// False while a window or sheet covers the home screen: the greeting, dial
  /// and dock fade out so they never show through translucent windows.
  final bool foregroundVisible;

  /// Source of the current time for the greeting. Golden tests pin it so the
  /// screenshot does not change with the time of day.
  static DateTime Function() clock = DateTime.now;

  /// "Good morning," / "Good afternoon," / "Good evening," for the current time.
  /// Shared with the previews in Settings and Customise so they always agree.
  static String greetingPrefix([DateTime? at]) {
    final hour = (at ?? clock()).hour;
    if (hour < 12) return 'Good morning,';
    if (hour < 17) return 'Good afternoon,';
    return 'Good evening,';
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final now = clock();

    return HarrborWallpaperBackdrop(
      wallpaperId: wallpaperId,
      photoFile: photoFile,
      child: IgnorePointer(
        ignoring: !foregroundVisible,
        child: AnimatedOpacity(
          opacity: foregroundVisible ? 1 : 0,
          duration: t.motionFast,
          child: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop =
              constraints.maxWidth >= HarrborTheme.desktopBreakpoint;
          final greetingTop = (constraints.maxHeight * greetingOffset)
              .clamp(40.0, constraints.maxHeight * 0.45);

          final innerIds = const {'mod_files', 'mod_system'};
          final innerItems = <HarrborHalfDialItem>[
            for (final m in modules)
              if (innerIds.contains(m.id))
                HarrborHalfDialItem(
                  id: m.id,
                  label: m.displayName,
                  subtitle: m.description,
                  icon: m.icon,
                  isCore: true,
                ),
            HarrborHalfDialItem(
              id: '_settings',
              label: 'Settings',
              subtitle: 'Appearance, apps, sync, and updates.',
              icon: Icons.settings_outlined,
              isCore: true,
            ),
          ];

          final outerItems = <HarrborHalfDialItem>[
            for (final m in modules)
              if (!innerIds.contains(m.id))
                HarrborHalfDialItem(
                  id: m.id,
                  label: m.displayName,
                  subtitle: m.description,
                  icon: m.icon,
                ),
            for (final app in customApps)
              HarrborHalfDialItem(
                id: 'app:${app.id}',
                label: app.name,
                subtitle: app.description.isEmpty
                    ? app.platformBadgeLabel()
                    : app.description,
                icon: iconForAppKey(app.iconKey),
                isExternal: true,
                isSupportedHere: app.isSupportedOn(deviceKind),
              ),
          ];

          void handleSelect(String id) {
            if (id == '_settings') {
              onOpenSettings();
              return;
            }
            if (id.startsWith('app:')) {
              final appId = id.substring(4);
              for (final app in customApps) {
                if (app.id == appId) {
                  onOpenCustomApp(app);
                  return;
                }
              }
              return;
            }
            onOpenModule(id);
          }

          final greetingBlock = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              HarrborBrandMark(
                markId: brandMarkId,
                size: isDesktop ? 48 : 38,
                color: Colors.white,
              ),
              const SizedBox(height: 16),
              if (greetingMode == HubGreetingMode.custom)
                Text(
                  customGreeting.trim().isEmpty
                      ? 'Harrbor.'
                      : customGreeting.trim(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: isDesktop ? 48 : 22,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.48,
                    height: 1.05,
                    shadows: const [
                      Shadow(color: Color(0x66000000), blurRadius: 18),
                    ],
                  ),
                )
              else if (greetingMode == HubGreetingMode.timeOfDay)
                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${greetingPrefix(now)} ',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: isDesktop ? 48 : 21,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.48,
                        height: 1.05,
                        shadows: const [
                          Shadow(color: Color(0x66000000), blurRadius: 18),
                        ],
                      ),
                    ),
                    HarrborUnderlineMorphText(
                      text: '$displayName.',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: isDesktop ? 48 : 21,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.48,
                        height: 1.05,
                        shadows: const [
                          Shadow(color: Color(0x66000000), blurRadius: 18),
                        ],
                      ),
                    ),
                  ],
                ),
              if (hasUpdateBadge) ...[
                const SizedBox(height: 12),
                GestureDetector(
                  onTap: onOpenSettings,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0x99000000),
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: const Color(0x28FFFFFF),
                        width: 0.8,
                      ),
                    ),
                    child: Text(
                      'An update is ready · Open Settings',
                      style: TextStyle(
                        color: t.brandLightest,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          );

          return GestureDetector(
            behavior: HitTestBehavior.translucent,
            onSecondaryTapUp: (details) => _showWallpaperMenu(context, details.globalPosition),
            onLongPressStart: (details) => _showWallpaperMenu(context, details.globalPosition),
            child: Stack(
            fit: StackFit.expand,
            children: [
              // Greeting & optional Menu-style grid.
              Positioned.fill(
                child: SafeArea(
                  child: Column(
                    children: [
                      SizedBox(height: greetingTop),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24),
                        child: greetingBlock,
                      ),
                      if (layout == HubLauncherLayout.grid) ...[
                        const SizedBox(height: 36),
                        Expanded(
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 760),
                              child: SingleChildScrollView(
                                padding: const EdgeInsets.fromLTRB(24, 0, 24, 120),
                                child: Wrap(
                                  spacing: isDesktop ? 28 : 18,
                                  runSpacing: isDesktop ? 24 : 18,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    for (final m in modules)
                                      _MenuAppTile(
                                        label: m.displayName,
                                        icon: m.icon,
                                        onTap: () => onOpenModule(m.id),
                                      ),
                                    for (final app in customApps)
                                      _MenuAppTile(
                                        label: app.name,
                                        icon: iconForAppKey(app.iconKey),
                                        supported: app.isSupportedOn(deviceKind),
                                        onTap: () => onOpenCustomApp(app),
                                      ),
                                    _MenuAppTile(
                                      label: 'Settings',
                                      icon: Icons.settings_outlined,
                                      onTap: onOpenSettings,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // Quiet floating Offline pill (only shown when offline after configuring).
              if (showOfflinePill)
                Positioned(
                  top: MediaQuery.of(context).padding.top + 16,
                  left: 20,
                  child: GestureDetector(
                    onTap: onRetryConnection,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xB80C0C10),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: const Color(0x28FFFFFF),
                          width: 0.8,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: t.statusWarning,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 7),
                          const Text(
                            'Offline',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // Signature bottom liquid-glass button & half-circle fan dial.
              HarrborHalfDial(
                innerItems: innerItems,
                outerItems: outerItems,
                isOpen: isDialOpen,
                dockButtonSize: (74.0 * dockScale).clamp(60.0, 88.0),
                dockOpacity: dockOpacity,
                onToggleOpen: onToggleDial,
                onSelect: handleSelect,
              ),
            ],
          ),
          );
        },
      ),
        ),
      ),
    );
  }

  Future<void> _showWallpaperMenu(BuildContext context, Offset position) async {
    if (isDialOpen || onOpenCustomise == null) return;
    final choice = await showMenu<String>(
      context: context,
      color: const Color(0xEC0E0F14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0x26FFFFFF)),
      ),
      position: RelativeRect.fromLTRB(
        position.dx,
        position.dy,
        position.dx + 1,
        position.dy + 1,
      ),
      items: const [
        PopupMenuItem(
          value: 'customise',
          child: Row(
            children: [
              Icon(Icons.tune, size: 17, color: Colors.white),
              SizedBox(width: 10),
              Text('Customise'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'next_wp',
          child: Row(
            children: [
              Icon(Icons.wallpaper_outlined, size: 17, color: Colors.white),
              SizedBox(width: 10),
              Text('Next wallpaper'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'settings',
          child: Row(
            children: [
              Icon(Icons.settings_outlined, size: 17, color: Colors.white),
              SizedBox(width: 10),
              Text('Settings'),
            ],
          ),
        ),
      ],
    );
    switch (choice) {
      case 'customise':
        onOpenCustomise?.call();
        break;
      case 'next_wp':
        onNextWallpaper?.call();
        break;
      case 'settings':
        onOpenSettings();
        break;
    }
  }
}

class _MenuAppTile extends StatefulWidget {
  const _MenuAppTile({
    required this.label,
    required this.icon,
    required this.onTap,
    this.supported = true,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool supported;

  @override
  State<_MenuAppTile> createState() => _MenuAppTileState();
}

class _MenuAppTileState extends State<_MenuAppTile> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: SizedBox(
          width: 82,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedScale(
                scale: _hovered ? 1.07 : 1.0,
                duration: const Duration(milliseconds: 120),
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: const Color(0xB80E1015),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: _hovered
                          ? t.brandLightest
                          : const Color(0x26FFFFFF),
                      width: _hovered ? 1.4 : 0.8,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x66000000),
                        blurRadius: 16,
                        offset: Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Icon(
                    widget.icon,
                    size: 28,
                    color: widget.supported
                        ? Colors.white
                        : const Color(0x80FFFFFF),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  shadows: [
                    Shadow(color: Color(0xAA000000), blurRadius: 8),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
