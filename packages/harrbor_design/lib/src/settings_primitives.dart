import 'package:material_ui/material_ui.dart';

import 'tokens.dart';
import 'wallpaper.dart';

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

/// Compact sidebar navigation item with elevated active fill.
class HarrborSidebarNavItem extends StatelessWidget {
  const HarrborSidebarNavItem({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.badgeCount,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int? badgeCount;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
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
              Icon(
                icon,
                size: 18,
                color: selected ? t.brandLightest : t.textSecondary,
              ),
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

/// Visual thumbnail swatch representing a [HarrborWallpaperPreset].
class HarrborWallpaperSwatchCard extends StatelessWidget {
  const HarrborWallpaperSwatchCard({
    super.key,
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  final HarrborWallpaperPreset preset;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final radius = BorderRadius.circular(t.radiusMd);

    return InkWell(
      key: ValueKey('swatch_${preset.id}'),
      borderRadius: radius,
      onTap: onTap,
      child: AnimatedContainer(
        duration: t.motionFast,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: selected ? t.accentFrameBorder : t.borderSubtle,
            width: selected ? 1.8 : 1.0,
          ),
          color: t.surfaceSubtle,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(t.radiusMd - 2),
              ),
              child: SizedBox(
                height: 62,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: preset.gradientColors,
                    ),
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: preset.orbPrimaryAlignment,
                            radius: 1.0,
                            colors: [preset.orbPrimary, Colors.transparent],
                          ),
                        ),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: RadialGradient(
                            center: preset.orbSecondaryAlignment,
                            radius: 0.9,
                            colors: [preset.orbSecondary, Colors.transparent],
                          ),
                        ),
                      ),
                      if (selected)
                        Positioned(
                          right: 6,
                          top: 6,
                          child: Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              color: t.accent,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.check,
                              size: 13,
                              color: t.canvas,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Text(
                preset.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? t.textPrimary : t.textSecondary,
                  fontSize: 12,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
