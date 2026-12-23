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
        child: HarrborCard(
          variant: HarrborCardVariant.inset,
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
