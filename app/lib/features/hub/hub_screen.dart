import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

/// Primary dark-glass Hub home screen hosting the greeting, radial App Dial
/// (or grid layout), top status bar, and floating capsule dock.
class HubScreen extends StatelessWidget {
  const HubScreen({
    super.key,
    required this.modules,
    required this.deviceKind,
    required this.displayName,
    required this.greetingMode,
    required this.customGreeting,
    required this.wallpaperId,
    required this.layout,
    required this.liteMode,
    required this.onOpenModule,
    required this.onOpenSettings,
    required this.onCycleWallpaper,
    required this.onToggleLayout,
  });

  final List<HarrborModule> modules;
  final DeviceKind deviceKind;
  final String displayName;
  final HubGreetingMode greetingMode;
  final String customGreeting;
  final String wallpaperId;
  final HubLauncherLayout layout;
  final bool liteMode;
  final ValueChanged<String> onOpenModule;
  final VoidCallback onOpenSettings;
  final VoidCallback onCycleWallpaper;
  final VoidCallback onToggleLayout;

  String _timePrefix(DateTime now) {
    final hour = now.hour;
    if (hour < 12) return 'Good morning,';
    if (hour < 17) return 'Good afternoon,';
    return 'Good evening,';
  }

  String _formatClock(DateTime now) {
    final h = now.hour.toString().padLeft(2, '0');
    final m = now.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final now = DateTime.now();

    return HarrborWallpaperBackdrop(
      wallpaperId: wallpaperId,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop =
                constraints.maxWidth >= HarrborTheme.desktopBreakpoint;
            final isCompact =
                constraints.maxWidth < HarrborTheme.mobileBreakpoint;

            final pinnedModules = modules.take(3).toList(growable: false);
            final dockActions = <HarrborDockAction>[
              for (final module in pinnedModules)
                HarrborDockAction(
                  id: module.id,
                  label: module.displayName,
                  icon: module.icon,
                  onTap: () => onOpenModule(module.id),
                ),
              HarrborDockAction(
                id: 'dial_toggle',
                label: layout == HubLauncherLayout.dial
                    ? 'Switch to Grid'
                    : 'Switch to Dial',
                icon: layout == HubLauncherLayout.dial
                    ? Icons.grid_view_outlined
                    : Icons.donut_large_outlined,
                isPrimaryTrigger: true,
                onTap: onToggleLayout,
              ),
              HarrborDockAction(
                id: 'settings',
                label: 'Settings',
                icon: Icons.settings_outlined,
                onTap: onOpenSettings,
              ),
            ];

            final topBar = Padding(
              padding: EdgeInsets.symmetric(
                horizontal: isCompact ? t.spaceMd : t.spaceLg,
                vertical: t.spaceSm + 4,
              ),
              child: Row(
                children: [
                  HarrborGlassSurface(
                    liteMode: liteMode,
                    shadowEnabled: false,
                    borderRadius: BorderRadius.circular(999),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.anchor, color: t.accent, size: 16),
                        const SizedBox(width: 6),
                        Text(
                          'Harrbor',
                          style: TextStyle(
                            color: t.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(width: 8),
                        HarrborStatusBadge(
                          label: deviceKind.label,
                          tone: HarrborBadgeTone.neutral,
                        ),
                        if (!isCompact) ...[
                          const SizedBox(width: 6),
                          const HarrborStatusBadge(
                            label: 'Local',
                            tone: HarrborBadgeTone.healthy,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const Spacer(),
                  HarrborGlassSurface(
                    liteMode: liteMode,
                    shadowEnabled: false,
                    borderRadius: BorderRadius.circular(999),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!isCompact)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Text(
                              _formatClock(now),
                              style: TextStyle(
                                color: t.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        IconButton(
                          tooltip: 'Next wallpaper',
                          visualDensity: VisualDensity.compact,
                          onPressed: onCycleWallpaper,
                          icon: Icon(
                            Icons.palette_outlined,
                            size: 18,
                            color: t.textSecondary,
                          ),
                        ),
                        IconButton(
                          tooltip: 'Switch layout',
                          visualDensity: VisualDensity.compact,
                          onPressed: onToggleLayout,
                          icon: Icon(
                            layout == HubLauncherLayout.dial
                                ? Icons.grid_view_outlined
                                : Icons.donut_large_outlined,
                            size: 18,
                            color: t.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );

            final greetingWidget = switch (greetingMode) {
              HubGreetingMode.hidden => const SizedBox.shrink(),
              HubGreetingMode.custom => Padding(
                  padding: EdgeInsets.symmetric(horizontal: t.spaceLg),
                  child: Text(
                    customGreeting.trim().isEmpty
                        ? 'Harrbor'
                        : customGreeting.trim(),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: t.textPrimary,
                      fontSize: isDesktop ? 34 : 26,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              HubGreetingMode.timeOfDay => Padding(
                  padding: EdgeInsets.symmetric(horizontal: t.spaceLg),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      Text(
                        _timePrefix(now),
                        style: TextStyle(
                          color: t.textSecondary,
                          fontSize: isDesktop ? 30 : 22,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      HarrborUnderlineMorphText(
                        text: displayName,
                        style: TextStyle(
                          color: t.textPrimary,
                          fontSize: isDesktop ? 32 : 24,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
            };

            final Widget workspace = modules.isEmpty
                ? HarrborEmptyState(
                    icon: Icons.extension_off_outlined,
                    title: 'No modules enabled',
                    message:
                        'Enable modules in Settings > App & Module Manager.',
                    action: FilledButton(
                      onPressed: onOpenSettings,
                      child: const Text('Open App Manager'),
                    ),
                  )
                : (layout == HubLauncherLayout.dial
                    ? Padding(
                        padding: EdgeInsets.symmetric(
                          horizontal: isCompact ? t.spaceMd : t.spaceXl,
                        ),
                        child: HarrborRadialDial(
                          items: [
                            for (final module in modules)
                              HarrborDialItem(
                                id: module.id,
                                label: module.displayName,
                                subtitle: module.description,
                                categoryLabel: module.category.label,
                                icon: module.icon,
                                isFeatured: module.isCoreProtected,
                              ),
                          ],
                          liteMode: liteMode,
                          onSelect: onOpenModule,
                        ),
                      )
                    : _HubModuleGrid(
                        modules: modules,
                        liteMode: liteMode,
                        onOpenModule: onOpenModule,
                      ));

            return Column(
              children: [
                topBar,
                SizedBox(height: isDesktop ? t.spaceLg : t.spaceMd),
                greetingWidget,
                SizedBox(height: isCompact ? t.spaceSm : t.spaceMd),
                Expanded(child: workspace),
                Padding(
                  padding: EdgeInsets.only(
                    left: t.spaceMd,
                    right: t.spaceMd,
                    bottom: isCompact ? t.spaceMd : t.spaceLg,
                    top: t.spaceSm,
                  ),
                  child: HarrborFloatingDock(
                    actions: dockActions,
                    liteMode: liteMode,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _HubModuleGrid extends StatelessWidget {
  const _HubModuleGrid({
    required this.modules,
    required this.liteMode,
    required this.onOpenModule,
  });

  final List<HarrborModule> modules;
  final bool liteMode;
  final ValueChanged<String> onOpenModule;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1080),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final columns = constraints.maxWidth >= 900
                ? 3
                : constraints.maxWidth >= 560
                    ? 2
                    : 1;
            final spacing = t.spaceMd;
            final horizontalPad = t.spaceLg;
            final available =
                (constraints.maxWidth - (horizontalPad * 2)).clamp(120.0, 2000.0);
            final tileWidth =
                (available - (spacing * (columns - 1))) / columns;

            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: horizontalPad,
                vertical: t.spaceMd,
              ),
              child: Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final module in modules)
                    SizedBox(
                      width: tileWidth,
                      child: HarrborGlassSurface(
                        liteMode: liteMode,
                        accentBorder: module.isCoreProtected,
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
                                HarrborStatusBadge(
                                  label: module.category.label,
                                ),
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
              ),
            );
          },
        ),
      ),
    );
  }
}
