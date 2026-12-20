import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import 'src/engine.dart';

export 'src/engine.dart';

/// Portfolio tracking, allocation rebalancing, DCA split, and alert rules module.
class PortfolioModule extends HarrborModule {
  const PortfolioModule();

  @override
  String get id => 'mod_portfolio';

  @override
  String get displayName => 'Portfolio';

  @override
  String get description =>
      'PKR allocation targets, monthly contribution split, alerts, and news.';

  @override
  ModuleCategory get category => ModuleCategory.finance;

  @override
  IconData get icon => Icons.pie_chart_outline;

  @override
  Set<DeviceKind> get supportedDevices =>
      const {DeviceKind.desktop, DeviceKind.android};

  @override
  bool get isCoreProtected => false;

  @override
  Widget buildHome(BuildContext context, ModuleHost host) {
    return _PortfolioDashboardView(connection: host.connection);
  }
}

class _PortfolioDashboardView extends StatefulWidget {
  const _PortfolioDashboardView({required this.connection});

  final HarrborConnectionController connection;

  @override
  State<_PortfolioDashboardView> createState() =>
      _PortfolioDashboardViewState();
}

class _PortfolioDashboardViewState extends State<_PortfolioDashboardView> {
  PortfolioConfig _config = const PortfolioConfig();
  final PortfolioState _state = PortfolioPreviewFixtures.sampleState;
  late final TextEditingController _depositController;
  late final TextEditingController _dividendController;
  double _monthlyDepositPkr = 100000;
  double _dividendPkr = 25000;
  bool _rulesExpanded = false;
  Map<String, dynamic>? _liveQuotes;

  @override
  void initState() {
    super.initState();
    _depositController = TextEditingController(text: '100000');
    _dividendController = TextEditingController(text: '25000');
    widget.connection.addListener(_refreshQuotes);
    _refreshQuotes();
  }

  @override
  void dispose() {
    widget.connection.removeListener(_refreshQuotes);
    _depositController.dispose();
    _dividendController.dispose();
    super.dispose();
  }

  Future<void> _refreshQuotes() async {
    final client = widget.connection.client;
    if (client == null) return;
    try {
      final quotes = await client.fetchPortfolioQuotes();
      if (mounted) setState(() => _liveQuotes = quotes);
    } catch (_) {
      // Keep local preview snapshot intact when offline.
    }
  }

  String _formatNumber(Object? raw) {
    final n = raw is num ? raw.toDouble() : double.tryParse('$raw');
    if (n == null) return '—';
    final rounded = n.round().toString();
    final buf = StringBuffer();
    for (int i = 0; i < rounded.length; i++) {
      final posFromEnd = rounded.length - i;
      buf.write(rounded[i]);
      if (posFromEnd > 1 && posFromEnd % 3 == 1) {
        buf.write(',');
      }
    }
    return '$buf';
  }

  String _formatPkr(double value) => 'PKR ${_formatNumber(value)}';

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final engine = PortfolioEngine(_config);
    final plan = engine.calculateMonthlyPlan(_monthlyDepositPkr, _state);
    final drifts = engine.detectDrift(_state);
    final drawdowns =
        engine.evaluateDrawdowns(PortfolioPreviewFixtures.sampleQuotes, {});
    final dividendRec = engine.recommendDividendRoute(_dividendPkr, _state);
    final reserveSharePct = _state.dipReserveShare * 100;
    final reserveOverCap = _state.dipReserveShare > _config.dipReserveCapMax;

    return ListView(
      padding: EdgeInsets.all(t.spaceLg),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: t.spaceMd,
          runSpacing: t.spaceSm,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Portfolio overview',
                  style: TextStyle(
                    color: t.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _liveQuotes != null
                      ? 'Live BTC \$${_formatNumber(_liveQuotes!['btc_usd'])} · USD/PKR ${_formatNumber(_liveQuotes!['usd_pkr'])} · Gold PKR ${_formatNumber(_liveQuotes!['gold_pkr_per_tola'])}/tola'
                      : 'Zero-custody read-only tracking · Preview market feed',
                  style: TextStyle(color: t.textMuted, fontSize: 13),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                const HarrborStatusBadge(
                  label: 'Sample data',
                  tone: HarrborBadgeTone.warning,
                ),
                HarrborStatusBadge(
                  label:
                      '${(_config.dcaRatio * 100).round()} / ${(_config.dipReserveRatio * 100).round()} rule',
                  tone: HarrborBadgeTone.healthy,
                ),
              ],
            ),
          ],
        ),
        SizedBox(height: t.spaceLg),

        // KPI strip.
        LayoutBuilder(
          builder: (context, constraints) {
            final cols = constraints.maxWidth >= 960
                ? 4
                : constraints.maxWidth >= 560
                    ? 2
                    : 1;
            const gap = 14.0;
            final width = (constraints.maxWidth - gap * (cols - 1)) / cols;
            final cards = [
              HarrborMetricGaugeCard(
                title: 'Total net worth',
                value: _formatPkr(_state.totalNetWorthPkr),
                subtitle: 'Invested + Dip Reserve',
                progress: 1.0,
                icon: Icons.account_balance_wallet_outlined,
                showThresholdStatus: false,
              ),
              HarrborMetricGaugeCard(
                title: 'Invested capital',
                value: _formatPkr(_state.investedTotalPkr),
                subtitle: 'Across 4 target sleeves',
                progress: _state.totalNetWorthPkr == 0
                    ? 0
                    : _state.investedTotalPkr / _state.totalNetWorthPkr,
                icon: Icons.pie_chart_outline,
                showThresholdStatus: false,
              ),
              HarrborMetricGaugeCard(
                title: 'Dip reserve',
                value: '${reserveSharePct.toStringAsFixed(1)}%',
                subtitle:
                    '${_formatPkr(_state.dipReservePkr)} (cap ${(_config.dipReserveCapMax * 100).round()}%)',
                progress: (_state.dipReserveShare / _config.dipReserveCapMax)
                    .clamp(0.0, 1.0),
                warningThreshold: 0.85,
                errorThreshold: 0.99,
                icon: Icons.savings_outlined,
                secondaryLine: reserveOverCap
                    ? 'Above cap: sweep excess to ${plan.underweightSleeve.shortLabel}'
                    : 'Within reserve cap band',
              ),
              HarrborMetricGaugeCard(
                title: 'Active alerts',
                value: '${drawdowns.newAlerts.length}',
                subtitle: 'Rolling drawdown checks',
                progress: drawdowns.newAlerts.isEmpty ? 0.1 : 0.75,
                icon: Icons.notifications_outlined,
                showThresholdStatus: false,
              ),
            ];
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final card in cards) SizedBox(width: width, child: card),
              ],
            );
          },
        ),
        SizedBox(height: t.spaceLg),

        // Interactive Monthly Deposit Calculator.
        HarrborWindowFrame(
          title: 'Monthly contribution calculator',
          subtitle:
              'Enter your PKR deposit to split across target sleeves and Dip Reserve.',
          trailing: plan.btcWithdrawReminder
              ? HarrborStatusBadge(
                  label:
                      'BTC withdraw >= \$${_config.btcBatchThresholdUsd.round()}',
                  tone: HarrborBadgeTone.warning,
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('portfolio_deposit_field'),
                controller: _depositController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Monthly deposit (PKR)',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) {
                  final parsed =
                      double.tryParse(value.replaceAll(',', '').trim());
                  if (parsed != null && parsed >= 0) {
                    setState(() => _monthlyDepositPkr = parsed);
                  }
                },
              ),
              const SizedBox(height: 12),
              for (final id in PortfolioSleeveId.values)
                HarrborSettingsRow(
                  title: id.label,
                  subtitle:
                      '${((_config.targetWeights[id] ?? 0) * _config.dcaRatio * 100).toStringAsFixed(0)}% of deposit',
                  trailing: Text(
                    _formatPkr(plan.sleeveAllocationsPkr[id] ?? 0),
                    style: TextStyle(
                      color: t.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              Divider(height: 1, color: t.borderSubtle),
              HarrborSettingsRow(
                title: 'Dip Reserve (Cash Fund)',
                subtitle:
                    '${(_config.dipReserveRatio * 100).toStringAsFixed(0)}% of deposit',
                trailing: Text(
                  _formatPkr(plan.dipReservePkr),
                  style: TextStyle(
                    color: t.accent,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              if (plan.dipReserveOverCap) ...[
                const SizedBox(height: 8),
                HarrborSurface(
                  variant: HarrborSurfaceVariant.subtle,
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'Dip Reserve exceeds the ${(_config.dipReserveCapMax * 100).round()}% cap. '
                    'Consider sweeping ${_formatPkr(plan.excessSweepPkr)} into ${plan.underweightSleeve.label}.',
                    style: TextStyle(color: t.statusWarning, fontSize: 12),
                  ),
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: t.spaceLg),

        // Allocation Target vs Actual + Editable Rules.
        HarrborWindowFrame(
          title: 'Target vs. actual allocation',
          subtitle:
              'Flags sleeves drifting beyond ±${(_config.driftBand * 100).round()}%.',
          trailing: TextButton(
            onPressed: () => setState(() => _rulesExpanded = !_rulesExpanded),
            child: Text(_rulesExpanded ? 'Hide rules' : 'Edit rules'),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final d in drifts) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            d.sleeve.label,
                            style: TextStyle(
                              color: t.textPrimary,
                              fontWeight: FontWeight.w600,
                              fontSize: 13.5,
                            ),
                          ),
                          Text(
                            'Actual ${(d.actualWeight * 100).toStringAsFixed(1)}% · Target ${(d.targetWeight * 100).toStringAsFixed(1)}%',
                            style: TextStyle(color: t.textMuted, fontSize: 12),
                          ),
                          if (d.isDrifting)
                            HarrborStatusBadge(
                              label:
                                  'Drift ${d.delta >= 0 ? '+' : ''}${(d.delta * 100).toStringAsFixed(1)}%',
                              tone: HarrborBadgeTone.warning,
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: d.actualWeight.clamp(0.0, 1.0),
                          minHeight: 6,
                          backgroundColor: t.surfaceSubtle,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            d.isDrifting ? t.statusWarning : t.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (_rulesExpanded) ...[
                const SizedBox(height: 12),
                Divider(height: 1, color: t.borderSubtle),
                const SizedBox(height: 12),
                Text(
                  'Adjustable thresholds',
                  style: TextStyle(
                    color: t.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                HarrborSettingsRow(
                  title: 'Drift alert band',
                  subtitle: '±${(_config.driftBand * 100).round()}%',
                  trailing: SizedBox(
                    width: 140,
                    child: Slider(
                      value: _config.driftBand,
                      min: 0.02,
                      max: 0.12,
                      divisions: 10,
                      onChanged: (v) =>
                          setState(() => _config = _config.copyWith(driftBand: v)),
                    ),
                  ),
                ),
                HarrborSettingsRow(
                  title: 'Dip Reserve cap ceiling',
                  subtitle: '${(_config.dipReserveCapMax * 100).round()}%',
                  trailing: SizedBox(
                    width: 140,
                    child: Slider(
                      value: _config.dipReserveCapMax,
                      min: 0.10,
                      max: 0.25,
                      divisions: 15,
                      onChanged: (v) => setState(
                        () => _config = _config.copyWith(dipReserveCapMax: v),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: t.spaceLg),

        // Alerts, Dividend Recycler, and Market News.
        LayoutBuilder(
          builder: (context, constraints) {
            final sideBySide = constraints.maxWidth >= 820;

            final alertsCard = HarrborWindowFrame(
              title: 'Drawdown alerts',
              subtitle: 'Deduplicated until recovery or higher tier.',
              bodyPadding: EdgeInsets.zero,
              child: drawdowns.newAlerts.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No active drawdown triggers.'),
                    )
                  : Column(
                      children: [
                        for (int i = 0; i < drawdowns.newAlerts.length; i++) ...[
                          if (i > 0) Divider(height: 1, color: t.borderSubtle),
                          HarrborSettingsRow(
                            title: drawdowns.newAlerts[i].symbol,
                            subtitle: drawdowns.newAlerts[i].message,
                            badge: HarrborStatusBadge(
                              label: 'Tier ${drawdowns.newAlerts[i].tier}',
                              tone: drawdowns.newAlerts[i].tier == 2
                                  ? HarrborBadgeTone.error
                                  : HarrborBadgeTone.warning,
                            ),
                          ),
                        ],
                      ],
                    ),
            );

            final dividendCard = HarrborWindowFrame(
              title: 'Dividend recycler',
              subtitle: 'Routes dividends to the most underweight sleeve.',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _dividendController,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Dividend amount (PKR)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) {
                      final parsed =
                          double.tryParse(v.replaceAll(',', '').trim());
                      if (parsed != null && parsed >= 0) {
                        setState(() => _dividendPkr = parsed);
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Route ${_formatPkr(dividendRec.amountPkr)} into ${dividendRec.targetSleeve.label}.',
                    style: TextStyle(
                      color: t.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            );

            if (sideBySide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: alertsCard),
                  SizedBox(width: t.spaceMd),
                  Expanded(child: dividendCard),
                ],
              );
            }
            return Column(
              children: [
                alertsCard,
                SizedBox(height: t.spaceMd),
                dividendCard,
              ],
            );
          },
        ),
        SizedBox(height: t.spaceLg),

        HarrborWindowFrame(
          title: 'Market news & summaries',
          subtitle: 'Asset-level feed preview for PSX, Gold, and Bitcoin.',
          bodyPadding: EdgeInsets.zero,
          child: Column(
            children: [
              for (int i = 0;
                  i < PortfolioPreviewFixtures.sampleNews.length;
                  i++) ...[
                if (i > 0) Divider(height: 1, color: t.borderSubtle),
                HarrborSettingsRow(
                  title: PortfolioPreviewFixtures.sampleNews[i].headline,
                  subtitle: PortfolioPreviewFixtures.sampleNews[i].summary,
                  badge: HarrborStatusBadge(
                    label: PortfolioPreviewFixtures.sampleNews[i].symbol,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}
