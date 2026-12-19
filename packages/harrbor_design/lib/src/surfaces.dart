import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Semantic surface roles shared across all Harrbor screens and modules.
enum HarrborSurfaceVariant {
  standard,
  elevated,
  subtle,
  framedAccent,
}

/// Reusable typed container enforcing consistent border, fill, and radius rules.
class HarrborSurface extends StatelessWidget {
  const HarrborSurface({
    super.key,
    required this.child,
    this.variant = HarrborSurfaceVariant.standard,
    this.padding,
    this.onTap,
  });

  final Widget child;
  final HarrborSurfaceVariant variant;
  final EdgeInsetsGeometry? padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final (Color fill, Color border, double borderWidth) = switch (variant) {
      HarrborSurfaceVariant.standard => (t.surface, t.borderSubtle, 1.0),
      HarrborSurfaceVariant.elevated => (t.surfaceElevated, t.borderStrong, 1.0),
      HarrborSurfaceVariant.subtle => (t.surfaceSubtle, t.borderSubtle, 1.0),
      HarrborSurfaceVariant.framedAccent => (t.canvas, t.accentFrameBorder, 1.5),
    };

    final radius = BorderRadius.circular(t.radiusMd);
    final content = AnimatedContainer(
      duration: t.motionFast,
      padding: padding ?? EdgeInsets.all(t.spaceMd),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: radius,
        border: Border.all(color: border, width: borderWidth),
      ),
      child: child,
    );

    if (onTap == null) return content;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: content,
      ),
    );
  }
}

/// Reusable framed window/panel primitive for modules and featured containers.
class HarrborWindowFrame extends StatelessWidget {
  const HarrborWindowFrame({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.leading,
    this.trailing,
    this.variant = HarrborSurfaceVariant.standard,
    this.bodyPadding,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;
  final Widget child;
  final HarrborSurfaceVariant variant;
  final EdgeInsetsGeometry? bodyPadding;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);

    return HarrborSurface(
      variant: variant,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: t.spaceMd,
              vertical: t.spaceSm + 4,
            ),
            child: Row(
              children: [
                if (leading != null) ...[
                  leading!,
                  SizedBox(width: t.spaceSm),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: t.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            subtitle!,
                            style: TextStyle(
                              color: t.textMuted,
                              fontSize: 12,
                            ),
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
          Divider(height: 1, color: t.borderSubtle),
          Padding(
            padding: bodyPadding ?? EdgeInsets.all(t.spaceMd),
            child: child,
          ),
        ],
      ),
    );
  }
}
