import 'package:material_ui/material_ui.dart';

import 'tokens.dart';
import 'umbrel_primitives.dart';

/// Small tracked uppercase label placed above grouped settings cards.
class HarrborSectionHeader extends StatelessWidget {
  const HarrborSectionHeader({
    super.key,
    required this.title,
    this.trailing,
  });

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return Padding(
      padding: EdgeInsets.only(bottom: t.spaceSm, left: 4, right: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title.toUpperCase(),
              style: TextStyle(
                color: t.textMuted,
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.9,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Inset dark search field modeled on modern desktop utility interfaces.
class HarrborSearchField extends StatelessWidget {
  const HarrborSearchField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.focusNode,
    this.hintText = 'Search',
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final FocusNode? focusNode;
  final String hintText;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return SizedBox(
      height: 40,
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        onChanged: onChanged,
        textAlignVertical: TextAlignVertical.center,
        style: TextStyle(color: t.textPrimary, fontSize: 13),
        decoration: InputDecoration(
          hintText: hintText,
          hintStyle: TextStyle(color: t.textLabel, fontSize: 13),
          prefixIcon: Icon(Icons.search, size: 17, color: t.textLabel),
          suffixIcon: ListenableBuilder(
            listenable: controller,
            builder: (context, _) => controller.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: () {
                      controller.clear();
                      onChanged('');
                    },
                    icon: Icon(Icons.close_rounded, size: 16, color: t.textLabel),
                  ),
          ),
          filled: true,
          fillColor: t.tabBarFill,
          contentPadding: EdgeInsets.zero,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(999),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(999),
            borderSide: BorderSide(color: t.brandLightest, width: 1.2),
          ),
        ),
      ),
    );
  }
}

/// A group of rows in one card, with an optional name above it.
class HarrborGroup extends StatelessWidget {
  const HarrborGroup({super.key, this.title, required this.children, this.trailing});

  final String? title;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) HarrborSectionHeader(title: title!, trailing: trailing),
          HarrborGroupedCard(children: children),
        ],
      ),
    );
  }
}

/// Compact sidebar navigation item with elevated active fill.
class HarrborSidebarNavItem extends StatelessWidget {
  const HarrborSidebarNavItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount,
    this.compact = false,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? badgeCount;

  /// Only the icon, for a folded sidebar. The name shows under the mouse.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final picture = Icon(icon, size: 18, color: selected ? t.brandLightest : t.textSecondary);
    if (compact) {
      return Tooltip(
        message: label,
        child: Semantics(
          button: true,
          selected: selected,
          label: label,
          excludeSemantics: true,
          child: Material(
            color: selected ? t.buttonFill : Colors.transparent,
            borderRadius: BorderRadius.circular(t.radiusMd),
            child: InkWell(
              borderRadius: BorderRadius.circular(t.radiusMd),
              onTap: onTap,
              child: SizedBox.square(
                dimension: 42,
                child: Badge(
                  isLabelVisible: (badgeCount ?? 0) > 0,
                  backgroundColor: t.accent,
                  smallSize: 7,
                  alignment: const Alignment(0.55, -0.55),
                  child: Center(child: picture),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(t.radiusMd),
        onTap: onTap,
        child: AnimatedContainer(
          duration: t.motionFast,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: selected ? t.buttonFill : Colors.transparent,
            borderRadius: BorderRadius.circular(t.radiusMd),
          ),
          child: Row(
            children: [
              picture,
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? t.textPrimary : t.textSecondary,
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
              if (badgeCount != null && badgeCount! > 0)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: t.surface,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: t.borderSubtle),
                  ),
                  child: Text(
                    '$badgeCount',
                    style: TextStyle(color: t.textMuted, fontSize: 11),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
