import 'package:material_ui/material_ui.dart';

import 'glass.dart';
import 'tokens.dart';

/// Single action slot rendered inside [HarrborFloatingDock].
class HarrborDockAction {
  const HarrborDockAction({
    required this.id,
    required this.label,
    required this.icon,
    required this.onTap,
    this.isActive = false,
    this.isPrimaryTrigger = false,
  });

  final String id;
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool isActive;
  final bool isPrimaryTrigger;
}

/// Centered translucent floating capsule dock for desktop and mobile Hub screens.
class HarrborFloatingDock extends StatelessWidget {
  const HarrborFloatingDock({
    super.key,
    required this.actions,
    this.liteMode = false,
  });

  final List<HarrborDockAction> actions;
  final bool liteMode;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 540),
        child: HarrborGlassSurface(
          liteMode: liteMode,
          borderRadius: BorderRadius.circular(999),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int i = 0; i < actions.length; i++) ...[
                  if (i > 0) SizedBox(width: t.spaceXs + 2),
                  _DockButton(action: actions[i]),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DockButton extends StatefulWidget {
  const _DockButton({required this.action});

  final HarrborDockAction action;

  @override
  State<_DockButton> createState() => _DockButtonState();
}

class _DockButtonState extends State<_DockButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final action = widget.action;
    final size = action.isPrimaryTrigger ? 50.0 : 46.0;

    final Color bg = action.isPrimaryTrigger
        ? t.accent.withAlpha(_hovered ? 70 : 48)
        : (action.isActive
            ? t.surfaceElevated
            : (_hovered ? t.glassHighlight : Colors.transparent));
    final Color fg = (action.isPrimaryTrigger || action.isActive)
        ? t.accent
        : t.textPrimary;
    final Color border = action.isPrimaryTrigger
        ? t.accentFrameBorder
        : (action.isActive ? t.borderStrong : Colors.transparent);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Tooltip(
        message: action.label,
        child: AnimatedScale(
          scale: _hovered ? 1.08 : 1.0,
          duration: t.motionFast,
          curve: Curves.easeOutCubic,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: ValueKey('dock_${action.id}'),
              borderRadius: BorderRadius.circular(999),
              onTap: action.onTap,
              child: AnimatedContainer(
                duration: t.motionFast,
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: bg,
                  shape: BoxShape.circle,
                  border: Border.all(color: border, width: 1.2),
                ),
                child: Icon(
                  action.icon,
                  color: fg,
                  size: action.isPrimaryTrigger ? 24 : 21,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
