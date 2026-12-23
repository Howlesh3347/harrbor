import 'dart:async';

import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

/// Live server meters. Refreshes itself while it is on screen, so nothing
/// around it has to rebuild.
class ServerMeters extends StatefulWidget {
  const ServerMeters({super.key, required this.connection});

  final HarrborConnectionController connection;

  @override
  State<ServerMeters> createState() => _ServerMetersState();
}

class _ServerMetersState extends State<ServerMeters> {
  late final _poll = HarrborPoller(
    every: const Duration(seconds: 3),
    run: _load,
  );
  Map<String, dynamic> _data = const {};
  double? _driveUsed;
  double? _driveTotal;
  bool _quotaAsked = false;

  @override
  void initState() {
    super.initState();
    widget.connection.addListener(_poll.now);
    _poll.start();
  }

  @override
  void dispose() {
    widget.connection.removeListener(_poll.now);
    _poll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final client = widget.connection.client;
    if (client == null) return;
    if (!_quotaAsked) {
      _quotaAsked = true;
      // Google's own numbers, once: they hardly move.
      unawaited(client.fetchDriveQuota().then((q) {
        if (!mounted) return;
        setState(() {
          _driveUsed = (q['used_tb'] as num?)?.toDouble();
          _driveTotal = (q['total_tb'] as num?)?.toDouble();
        });
      }).catchError((Object _) {
        _quotaAsked = false;
      }));
    }
    final data = await client.fetchTelemetry();
    if (mounted) setState(() => _data = data);
  }

  double? _number(String key) => (_data[key] as num?)?.toDouble();

  Widget _meter(
    String title,
    double? used,
    double? total,
    String Function(double used, double total) format,
  ) =>
      Expanded(
        child: HarrborMetricGaugeCard.dense(
          title: title,
          value: used == null || total == null
              ? (widget.connection.isConnected ? 'Loading' : 'Offline')
              : format(used, total),
          progress: used == null || total == null || total <= 0
              ? 0
              : (used / total).clamp(0.0, 1.0),
        ),
      );

  @override
  Widget build(BuildContext context) {
    String gb(double u, double t) =>
        '${u.toStringAsFixed(u < 100 ? 1 : 0)} of ${t.toStringAsFixed(t < 100 ? 1 : 0)} GB';
    const gap = SizedBox(width: 10);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        children: [
          Row(
            children: [
              _meter(
                'Google Drive',
                _driveUsed,
                _driveTotal,
                (u, t) =>
                    '${u >= 1 ? '${u.toStringAsFixed(2)} TB' : '${(u * 1024).round()} GB'} of ${t.toStringAsFixed(1)} TB',
              ),
              gap,
              _meter('Disk', _number('disk_used_gb'), _number('disk_total_gb'), gb),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _meter('Memory', _number('memory_used_gb'), _number('memory_total_gb'), gb),
              gap,
              _meter(
                'CPU',
                _number('cpu_percent'),
                _data.isEmpty ? null : 100,
                (u, _) => '${u.toStringAsFixed(0)}%',
              ),
            ],
          ),
        ],
      ),
    );
  }
}
