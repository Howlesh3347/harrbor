import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Looks a [HarrborCard] comes in.
enum HarrborCardVariant {
  /// The card used directly on a window.
  standard,

  /// A quieter box inside another card.
  inset,

  /// Draws attention with an accent outline.
  accent,
}

/// The base every card in Harrbor is built from: groups of rows, meters, forms
/// and module panels all wrap this, so one change here changes them all.
class HarrborCard extends StatelessWidget {
  const HarrborCard({
    super.key,
    required this.child,
    this.variant = HarrborCardVariant.standard,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
  });

  final Widget child;
  final HarrborCardVariant variant;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final (Color fill, Color border, double width, double corner) =
        switch (variant) {
      HarrborCardVariant.standard => (t.groupFill, t.cardBorder, 0.8, t.radiusWindow),
      HarrborCardVariant.inset => (t.edgeFill, t.cardBorder, 0.8, t.radiusMd),
      HarrborCardVariant.accent => (t.groupFill, t.accentFrameBorder, 1.4, t.radiusWindow),
    };
    final radius = BorderRadius.circular(corner);
    final content = Padding(padding: padding, child: child);
    return DecoratedBox(
      decoration: BoxDecoration(color: fill, borderRadius: radius),
      position: DecorationPosition.background,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(color: border, width: width),
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Material(
            type: MaterialType.transparency,
            child: onTap == null
                ? content
                : InkWell(onTap: onTap, child: content),
          ),
        ),
      ),
    );
  }
}

/// A [HarrborCard] with a title row above its content.
class HarrborSectionCard extends StatelessWidget {
  const HarrborSectionCard({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.trailing,
    this.variant = HarrborCardVariant.standard,
    this.bodyPadding,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  final HarrborCardVariant variant;
  final EdgeInsetsGeometry? bodyPadding;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return HarrborCard(
      variant: variant,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: t.textTitle,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.25,
                        ),
                      ),
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            subtitle!,
                            style: TextStyle(color: t.textMuted, fontSize: 12),
                          ),
                        ),
                    ],
                  ),
                ),
                if (trailing != null) ...[
                  SizedBox(width: t.spaceSm),
                  trailing!,
                ],
              ],
            ),
          ),
          Divider(height: 0.5, thickness: 0.5, color: t.borderSubtle),
          Padding(
            padding: bodyPadding ?? EdgeInsets.all(t.spaceMd),
            child: child,
          ),
        ],
      ),
    );
  }
}
