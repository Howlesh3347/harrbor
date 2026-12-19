import 'package:material_ui/material_ui.dart';

import 'surfaces.dart';
import 'tokens.dart';

/// Semantic tones for [HarrborStatusBadge].
enum HarrborBadgeTone {
  neutral,
  healthy,
  warning,
  error,
}

/// Compact pill badge communicating state in neutral terms.
class HarrborStatusBadge extends StatelessWidget {
  const HarrborStatusBadge({
    super.key,
    required this.label,
    this.tone = HarrborBadgeTone.neutral,
  });

  final String label;
  final HarrborBadgeTone tone;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final Color color = switch (tone) {
      HarrborBadgeTone.neutral => t.textSecondary,
      HarrborBadgeTone.healthy => t.statusHealthy,
      HarrborBadgeTone.warning => t.statusWarning,
      HarrborBadgeTone.error => t.statusError,
    };

    return Container(
      padding: EdgeInsets.symmetric(horizontal: t.spaceSm, vertical: 3),
      decoration: BoxDecoration(
        color: color.withAlpha(32),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withAlpha(90)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// Standard row layout for settings and module management screens.
class HarrborSettingsRow extends StatelessWidget {
  const HarrborSettingsRow({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.badge,
    this.trailing,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? badge;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);

    final row = Padding(
      padding: EdgeInsets.symmetric(vertical: t.spaceSm, horizontal: t.spaceMd),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (leading != null) ...[
            leading!,
            SizedBox(width: t.spaceMd),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: t.spaceSm,
                  runSpacing: t.spaceXs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: t.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (badge != null) badge!,
                  ],
                ),
                if (subtitle != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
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
    );

    if (onTap == null) return row;

    return InkWell(
      onTap: onTap,
      child: row,
    );
  }
}

/// Calm neutral empty/placeholder state used across starter and empty views.
class HarrborEmptyState extends StatelessWidget {
  const HarrborEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: HarrborSurface(
          variant: HarrborSurfaceVariant.subtle,
          padding: EdgeInsets.all(t.spaceLg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 36, color: t.textSecondary),
              SizedBox(height: t.spaceMd),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: t.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              SizedBox(height: t.spaceSm),
              Text(
                message,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: t.textSecondary,
                  fontSize: 13,
                ),
              ),
              if (action != null) ...[
                SizedBox(height: t.spaceMd),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}
