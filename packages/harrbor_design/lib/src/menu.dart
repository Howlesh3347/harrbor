import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// One line of a [showHarrborMenu].
class HarrborMenuItem {
  const HarrborMenuItem({
    required this.label,
    required this.icon,
    required this.onSelected,
    this.destructive = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onSelected;
  final bool destructive;
}

/// The one right-click / press-and-hold menu, opened at [position].
Future<void> showHarrborMenu(
  BuildContext context, {
  required Offset position,
  required List<HarrborMenuItem> items,
}) async {
  final t = HarrborTheme.tokensOf(context);
  final chosen = await showMenu<HarrborMenuItem>(
    context: context,
    color: t.menuFill,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(t.radiusToast),
      side: BorderSide(color: t.glassBorder),
    ),
    position: RelativeRect.fromLTRB(
      position.dx,
      position.dy,
      position.dx + 1,
      position.dy + 1,
    ),
    items: [
      for (final item in items)
        PopupMenuItem(
          value: item,
          height: 42,
          child: Row(
            children: [
              Icon(
                item.icon,
                size: 17,
                color: item.destructive ? t.statusError : t.textSecondary,
              ),
              const SizedBox(width: 12),
              // Large text sizes must not push the label out of the menu.
              Flexible(
                child: Text(
                  item.label,
                  style: TextStyle(
                    color: item.destructive ? t.statusError : t.textPrimary,
                    fontSize: 13.5,
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
  );
  chosen?.onSelected();
}

/// Small floating card with the controls for one thing, opened beside it.
/// Shares the menu's colour so the two read as one family, but stays solid:
/// its labels and sliders sit over the very thing being changed.
class HarrborPanel extends StatelessWidget {
  const HarrborPanel({
    super.key,
    required this.title,
    required this.child,
    this.onClose,
    this.onReset,
  });

  final String title;
  final Widget child;
  final VoidCallback? onClose;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    Widget action(String label, IconData icon, VoidCallback onTap) => IconButton(
          tooltip: label,
          visualDensity: VisualDensity.compact,
          onPressed: onTap,
          icon: Icon(icon, size: 18, color: t.textSecondary),
        );
    return Material(
      color: t.menuFill.withAlpha(255),
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(t.radiusWindow),
        side: BorderSide(color: t.glassBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 8, 8, 0),
            child: Row(
              children: [
                // The same height with or without buttons.
                const SizedBox(height: 40),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: t.textTitle,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (onReset != null)
                  action('Reset', Icons.restart_alt_rounded, onReset!),
                if (onClose != null)
                  action('Close panel', Icons.close_rounded, onClose!),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
              child: child,
            ),
          ),
        ],
      ),
    );
  }
}
