import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'surfaces.dart';
import 'components.dart';
import 'controls.dart';
import 'log_panel.dart';
import 'tokens.dart';

/// Log severity level for [HarrborLogConsole].
enum HarrborLogSeverity {
  info,
  warn,
  error;

  String get label => switch (this) {
        HarrborLogSeverity.info => 'INFO',
        HarrborLogSeverity.warn => 'WARN',
        HarrborLogSeverity.error => 'ERROR',
      };
}

/// Immutable log line rendered inside [HarrborLogConsole].
@immutable
class HarrborConsoleLogEntry {
  const HarrborConsoleLogEntry({
    required this.timestamp,
    required this.source,
    required this.severity,
    required this.message,
  });

  final String timestamp;
  final String source;
  final HarrborLogSeverity severity;
  final String message;

  String toPlainLine() => '[$timestamp] ${severity.label} $source: $message';
}

/// How a [HarrborMetricGaugeCard] draws its amount.
enum HarrborMeterVisual { bar, ring, trend }

/// The one meter card: a label, a number, and a drawing of how much is used.
/// Storage reads best as a ring, load as a trend, the rest as a bar.
class HarrborMetricGaugeCard extends StatelessWidget {
  const HarrborMetricGaugeCard({
    super.key,
    required this.title,
    required this.value,
    required this.subtitle,
    required this.progress,
    this.icon,
    this.secondaryLine,
    this.warningThreshold = 0.72,
    this.errorThreshold = 0.90,
    this.showThresholdStatus = true,
    this.visual = HarrborMeterVisual.bar,
    this.history = const [],
  }) : dense = false;

  /// One line and a thin bar, for lists of meters in a side column.
  const HarrborMetricGaugeCard.dense({
    super.key,
    required this.title,
    required this.value,
    required this.progress,
  })  : dense = true,
        subtitle = '',
        icon = null,
        secondaryLine = null,
        warningThreshold = 1,
        errorThreshold = 1,
        showThresholdStatus = false,
        visual = HarrborMeterVisual.bar,
        history = const [];

  final String title;
  final String value;
  final String subtitle;
  final double progress;
  final IconData? icon;
  final String? secondaryLine;
  final double warningThreshold;
  final double errorThreshold;
  final bool showThresholdStatus;
  final HarrborMeterVisual visual;

  /// Recent values, oldest first, for [HarrborMeterVisual.trend].
  final List<double> history;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final amount = progress.isFinite ? progress.clamp(0.0, 1.0) : 0.0;
    final color = !showThresholdStatus || amount < warningThreshold
        ? t.brandLightest
        : (amount >= errorThreshold ? t.statusError : t.statusWarning);
    final label = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: t.textLabel,
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
      ),
    );
    final bar = ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: LinearProgressIndicator(
        value: amount,
        minHeight: 4,
        backgroundColor: t.meterTrack,
        valueColor: AlwaysStoppedAnimation<Color>(color),
      ),
    );

    if (dense) {
      return HarrborCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Side by side in a wide card, stacked in a narrow one.
            LayoutBuilder(
              builder: (context, box) {
                final stacked = box.maxWidth < 200;
                final figure = Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: stacked ? TextAlign.left : TextAlign.right,
                  style: TextStyle(
                    color: t.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                );
                return stacked
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [label, const SizedBox(height: 5), figure],
                      )
                    : Row(
                        children: [
                          label,
                          const SizedBox(width: 8),
                          Expanded(child: figure),
                        ],
                      );
              },
            ),
            const SizedBox(height: 8),
            bar,
          ],
        ),
      );
    }

    final numbers = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            if (icon != null) ...[
              Icon(icon, size: 16, color: t.textLabel),
              const SizedBox(width: 7),
            ],
            Expanded(child: label),
            if (showThresholdStatus && amount >= warningThreshold)
              HarrborStatusBadge(
                label: amount >= errorThreshold ? 'High' : 'Elevated',
                tone: amount >= errorThreshold
                    ? HarrborBadgeTone.error
                    : HarrborBadgeTone.warning,
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: t.textPrimary,
            fontSize: 22,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: t.textMuted, fontSize: 12),
        ),
      ],
    );

    final drawn = switch (visual) {
      HarrborMeterVisual.ring => SizedBox.square(
          dimension: 58,
          child: CustomPaint(
            painter: _RingPainter(amount: amount, color: color, track: t.meterTrack),
            child: Center(
              child: Text(
                amount > 0 && amount < 0.01 ? '<1%' : '${(amount * 100).round()}%',
                style: TextStyle(
                  color: t.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      HarrborMeterVisual.trend => SizedBox(
          width: 84,
          height: 40,
          child: CustomPaint(
            painter: _TrendPainter(values: history, color: color, base: t.meterTrack),
          ),
        ),
      HarrborMeterVisual.bar => null,
    };

    return HarrborCard(
      // Same height whatever is drawn, so a row of meters lines up.
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 84),
        child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (drawn == null)
            numbers
          else
            Row(
              children: [
                Expanded(child: numbers),
                const SizedBox(width: 12),
                drawn,
              ],
            ),
          if (visual == HarrborMeterVisual.bar) ...[
            const SizedBox(height: 12),
            bar,
          ],
          if (secondaryLine != null) ...[
            const SizedBox(height: 8),
            Text(
              secondaryLine!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: t.textSecondary, fontSize: 11.5),
            ),
          ],
        ],
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.amount,
    required this.color,
    required this.track,
  });

  final double amount;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 6.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, math.pi * 2, false, paint..color = track);
    if (amount <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * amount,
      false,
      paint..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.amount != amount || old.color != color || old.track != track;
}

class _TrendPainter extends CustomPainter {
  const _TrendPainter({
    required this.values,
    required this.color,
    required this.base,
  });

  final List<double> values;
  final Color color;
  final Color base;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawLine(
      Offset(0, size.height - 1),
      Offset(size.width, size.height - 1),
      line
        ..color = base
        ..strokeWidth = 1,
    );
    if (values.length < 2) return;
    final top = values.reduce(math.max).clamp(10.0, 100.0);
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = i / (values.length - 1) * size.width;
      final y = 2 + (1 - (values[i] / top).clamp(0.0, 1.0)) * (size.height - 4);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      line
        ..color = color
        ..strokeWidth = 1.8,
    );
  }

  @override
  bool shouldRepaint(_TrendPainter old) =>
      old.values != values || old.color != color || old.base != base;
}

/// Every log in Harrbor: title, filter and copy above a [HarrborLogPanel].
class HarrborLogConsole extends StatefulWidget {
  const HarrborLogConsole({
    super.key,
    required this.entries,
    required this.onCopyLog,
    this.title = 'System logs',
    this.maxHeight = 240,
  });

  final List<HarrborConsoleLogEntry> entries;
  final ValueChanged<String> onCopyLog;
  final String title;
  final double maxHeight;

  @override
  State<HarrborLogConsole> createState() => _HarrborLogConsoleState();
}

class _HarrborLogConsoleState extends State<HarrborLogConsole> {
  HarrborLogSeverity? _filter;
  String _query = '';

  List<HarrborConsoleLogEntry> get _visibleEntries {
    final q = _query.trim().toLowerCase();
    return widget.entries.where((entry) {
      if (_filter != null && entry.severity != _filter) return false;
      if (q.isEmpty) return true;
      return entry.toPlainLine().toLowerCase().contains(q);
    }).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final visible = _visibleEntries;

    return HarrborSectionCard(
      title: widget.title,
      subtitle: '${visible.length} of ${widget.entries.length} entries shown',
      trailing: HarrborButton(
        key: const ValueKey('copy_logs_button'),
        label: 'Copy',
        icon: Icons.copy_rounded,
        onPressed: () {
          final text = visible.map((e) => e.toPlainLine()).join('\n');
          widget.onCopyLog(text);
        },
      ),
      bodyPadding: EdgeInsets.all(t.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              HarrborSegmented<HarrborLogSeverity?>(
                options: [
                  const HarrborOption(value: null, label: 'All'),
                  for (final sev in HarrborLogSeverity.values)
                    HarrborOption(value: sev, label: sev.label),
                ],
                value: _filter,
                onChanged: (v) => setState(() => _filter = v),
              ),
              SizedBox(
                width: 210,
                child: HarrborField(
                  key: const ValueKey('log_search_field'),
                  hint: 'Filter logs',
                  onChanged: (v) => setState(() => _query = v),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          HarrborLogPanel(
            maxHeight: widget.maxHeight,
            emptyMessage: widget.entries.isEmpty
                ? 'Nothing logged yet.'
                : 'No log entries match the current filter.',
            itemCount: visible.length,
            itemBuilder: (context, index) {
              final entry = visible[index];
              return Text(
                entry.toPlainLine(),
                style: kHarrborMonoStyle.copyWith(
                  color: switch (entry.severity) {
                    HarrborLogSeverity.info => t.textSecondary,
                    HarrborLogSeverity.warn => t.statusWarning,
                    HarrborLogSeverity.error => t.statusError,
                  },
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
