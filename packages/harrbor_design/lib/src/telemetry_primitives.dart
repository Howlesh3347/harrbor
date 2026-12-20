import 'package:material_ui/material_ui.dart';

import 'components.dart';
import 'surfaces.dart';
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

/// Dark telemetry KPI card with tabular numeral, progress bar, and threshold tone.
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
  });

  final String title;
  final String value;
  final String subtitle;
  final double progress;
  final IconData? icon;
  final String? secondaryLine;
  final double warningThreshold;
  final double errorThreshold;
  final bool showThresholdStatus;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final clamped = progress.clamp(0.0, 1.0);
    final Color barColor = !showThresholdStatus
        ? t.accent
        : (clamped >= errorThreshold
            ? t.statusError
            : (clamped >= warningThreshold ? t.statusWarning : t.statusHealthy));

    return HarrborSurface(
      variant: HarrborSurfaceVariant.standard,
      padding: EdgeInsets.all(t.spaceMd),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (icon != null) ...[
                Icon(icon, size: 17, color: t.textSecondary),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: t.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (showThresholdStatus)
                HarrborStatusBadge(
                  label: clamped >= errorThreshold
                      ? 'High'
                      : (clamped >= warningThreshold ? 'Elevated' : 'Nominal'),
                  tone: clamped >= errorThreshold
                      ? HarrborBadgeTone.error
                      : (clamped >= warningThreshold
                          ? HarrborBadgeTone.warning
                          : HarrborBadgeTone.healthy),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            value,
            style: TextStyle(
              color: t.textPrimary,
              fontSize: 26,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: t.textMuted, fontSize: 12),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: clamped,
              minHeight: 6,
              backgroundColor: t.surfaceSubtle,
              valueColor: AlwaysStoppedAnimation<Color>(barColor),
            ),
          ),
          if (secondaryLine != null) ...[
            const SizedBox(height: 8),
            Text(
              secondaryLine!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: t.textSecondary, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }
}

/// Filterable monospace log viewer with copy action.
class HarrborLogConsole extends StatefulWidget {
  const HarrborLogConsole({
    super.key,
    required this.entries,
    required this.onCopyLog,
    this.title = 'System logs',
  });

  final List<HarrborConsoleLogEntry> entries;
  final ValueChanged<String> onCopyLog;
  final String title;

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

    return HarrborWindowFrame(
      title: widget.title,
      subtitle: '${visible.length} of ${widget.entries.length} entries shown',
      trailing: OutlinedButton.icon(
        key: const ValueKey('copy_logs_button'),
        onPressed: () {
          final text = visible.map((e) => e.toPlainLine()).join('\n');
          widget.onCopyLog(text);
        },
        icon: const Icon(Icons.copy, size: 15),
        label: const Text('Copy log'),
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
              ChoiceChip(
                label: const Text('All'),
                selected: _filter == null,
                onSelected: (_) => setState(() => _filter = null),
              ),
              for (final sev in HarrborLogSeverity.values)
                ChoiceChip(
                  label: Text(sev.label),
                  selected: _filter == sev,
                  onSelected: (_) => setState(() => _filter = sev),
                ),
              SizedBox(
                width: 210,
                child: TextField(
                  key: const ValueKey('log_search_field'),
                  onChanged: (v) => setState(() => _query = v),
                  style: TextStyle(color: t.textPrimary, fontSize: 12),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'Filter logs',
                    prefixIcon: Icon(Icons.search, size: 16),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            constraints: const BoxConstraints(maxHeight: 240),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: t.canvas,
              borderRadius: BorderRadius.circular(t.radiusSm),
              border: Border.all(color: t.borderSubtle),
            ),
            child: visible.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        'No log entries match the current filter.',
                        style: TextStyle(color: t.textMuted, fontSize: 12),
                      ),
                    ),
                  )
                : ListView.separated(
                    shrinkWrap: true,
                    itemCount: visible.length,
                    separatorBuilder: (context, index) =>
                        const SizedBox(height: 6),
                    itemBuilder: (context, index) {
                      final entry = visible[index];
                      final sevColor = switch (entry.severity) {
                        HarrborLogSeverity.info => t.textSecondary,
                        HarrborLogSeverity.warn => t.statusWarning,
                        HarrborLogSeverity.error => t.statusError,
                      };
                      return Text(
                        entry.toPlainLine(),
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11.5,
                          color: sevColor,
                          height: 1.35,
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
