/// Invested portfolio sleeve identifiers.
enum PortfolioSleeveId {
  psxDividend,
  psxGrowth,
  gold,
  bitcoin;

  String get label => switch (this) {
        PortfolioSleeveId.psxDividend => 'PSX Dividend Core',
        PortfolioSleeveId.psxGrowth => 'PSX Growth & Exporters',
        PortfolioSleeveId.gold => 'Gold (24K)',
        PortfolioSleeveId.bitcoin => 'Bitcoin (Cold Storage)',
      };

  String get shortLabel => switch (this) {
        PortfolioSleeveId.psxDividend => 'PSX Div',
        PortfolioSleeveId.psxGrowth => 'PSX Growth',
        PortfolioSleeveId.gold => 'Gold',
        PortfolioSleeveId.bitcoin => 'BTC',
      };
}

/// Fully adjustable portfolio rule parameters.
class PortfolioConfig {
  const PortfolioConfig({
    this.targetWeights = const {
      PortfolioSleeveId.psxDividend: 0.35,
      PortfolioSleeveId.psxGrowth: 0.25,
      PortfolioSleeveId.gold: 0.20,
      PortfolioSleeveId.bitcoin: 0.20,
    },
    this.dcaRatio = 0.80,
    this.dipReserveRatio = 0.20,
    this.dipReserveCapMin = 0.10,
    this.dipReserveCapMax = 0.15,
    this.driftBand = 0.05,
    this.psxTier1Drop = 0.10,
    this.psxTier2Drop = 0.20,
    this.btcTier1Drop = 0.15,
    this.btcTier2Drop = 0.30,
    this.btcBatchThresholdUsd = 400.0,
  });

  final Map<PortfolioSleeveId, double> targetWeights;
  final double dcaRatio;
  final double dipReserveRatio;
  final double dipReserveCapMin;
  final double dipReserveCapMax;
  final double driftBand;
  final double psxTier1Drop;
  final double psxTier2Drop;
  final double btcTier1Drop;
  final double btcTier2Drop;
  final double btcBatchThresholdUsd;

  PortfolioConfig copyWith({
    Map<PortfolioSleeveId, double>? targetWeights,
    double? dcaRatio,
    double? dipReserveRatio,
    double? dipReserveCapMin,
    double? dipReserveCapMax,
    double? driftBand,
    double? psxTier1Drop,
    double? psxTier2Drop,
    double? btcTier1Drop,
    double? btcTier2Drop,
    double? btcBatchThresholdUsd,
  }) {
    return PortfolioConfig(
      targetWeights: targetWeights ?? this.targetWeights,
      dcaRatio: dcaRatio ?? this.dcaRatio,
      dipReserveRatio: dipReserveRatio ?? this.dipReserveRatio,
      dipReserveCapMin: dipReserveCapMin ?? this.dipReserveCapMin,
      dipReserveCapMax: dipReserveCapMax ?? this.dipReserveCapMax,
      driftBand: driftBand ?? this.driftBand,
      psxTier1Drop: psxTier1Drop ?? this.psxTier1Drop,
      psxTier2Drop: psxTier2Drop ?? this.psxTier2Drop,
      btcTier1Drop: btcTier1Drop ?? this.btcTier1Drop,
      btcTier2Drop: btcTier2Drop ?? this.btcTier2Drop,
      btcBatchThresholdUsd: btcBatchThresholdUsd ?? this.btcBatchThresholdUsd,
    );
  }
}

/// Current portfolio balance snapshot in PKR (zero-custody read-only values).
class PortfolioState {
  const PortfolioState({
    required this.sleeveValuesPkr,
    required this.dipReservePkr,
    required this.binanceBtcUsd,
  });

  final Map<PortfolioSleeveId, double> sleeveValuesPkr;
  final double dipReservePkr;
  final double binanceBtcUsd;

  double get investedTotalPkr =>
      sleeveValuesPkr.values.fold(0.0, (sum, value) => sum + value);

  double get totalNetWorthPkr => investedTotalPkr + dipReservePkr;

  double get dipReserveShare =>
      totalNetWorthPkr == 0 ? 0.0 : dipReservePkr / totalNetWorthPkr;

  double actualWeight(PortfolioSleeveId id) {
    if (investedTotalPkr == 0) return 0.0;
    return (sleeveValuesPkr[id] ?? 0.0) / investedTotalPkr;
  }
}

/// Monthly PKR contribution breakdown.
class MonthlyContributionPlan {
  const MonthlyContributionPlan({
    required this.budgetPkr,
    required this.sleeveAllocationsPkr,
    required this.dipReservePkr,
    required this.dipReserveOverCap,
    required this.excessSweepPkr,
    required this.underweightSleeve,
    required this.btcWithdrawReminder,
  });

  final double budgetPkr;
  final Map<PortfolioSleeveId, double> sleeveAllocationsPkr;
  final double dipReservePkr;
  final bool dipReserveOverCap;
  final double excessSweepPkr;
  final PortfolioSleeveId underweightSleeve;
  final bool btcWithdrawReminder;
}

/// Drift status for one invested sleeve.
class SleeveDriftStatus {
  const SleeveDriftStatus({
    required this.sleeve,
    required this.actualWeight,
    required this.targetWeight,
    required this.delta,
    required this.isDrifting,
  });

  final PortfolioSleeveId sleeve;
  final double actualWeight;
  final double targetWeight;
  final double delta;
  final bool isDrifting;
}

/// Rolling peak price quote used to evaluate drawdown tiers.
class AssetPeakQuote {
  const AssetPeakQuote({
    required this.symbol,
    required this.isCrypto,
    required this.currentPrice,
    required this.rollingPeakPrice,
  });

  final String symbol;
  final bool isCrypto;
  final double currentPrice;
  final double rollingPeakPrice;

  double get drawdownFraction {
    if (rollingPeakPrice <= 0) return 0.0;
    return ((rollingPeakPrice - currentPrice) / rollingPeakPrice)
        .clamp(0.0, 1.0);
  }
}

/// Generated drawdown alert with cooldown tracking.
class DrawdownAlert {
  const DrawdownAlert({
    required this.symbol,
    required this.tier,
    required this.drawdownFraction,
    required this.deployPercentOfReserve,
    required this.message,
  });

  final String symbol;
  final int tier;
  final double drawdownFraction;
  final int deployPercentOfReserve;
  final String message;
}

/// Result of running drawdown checks with cooldown deduplication.
class DrawdownEvaluationResult {
  const DrawdownEvaluationResult({
    required this.newAlerts,
    required this.updatedCooldownTiers,
  });

  final List<DrawdownAlert> newAlerts;
  final Map<String, int> updatedCooldownTiers;
}

/// Dividend recycling recommendation.
class DividendRecommendation {
  const DividendRecommendation({
    required this.amountPkr,
    required this.targetSleeve,
    required this.weightGap,
  });

  final double amountPkr;
  final PortfolioSleeveId targetSleeve;
  final double weightGap;
}

/// Market news summary card item.
class MarketNewsSummary {
  const MarketNewsSummary({
    required this.symbol,
    required this.headline,
    required this.summary,
    required this.dateLabel,
  });

  final String symbol;
  final String headline;
  final String summary;
  final String dateLabel;
}

/// Pure Dart calculation engine for allocation, DCA, drift, dip alerts, and dividends.
class PortfolioEngine {
  const PortfolioEngine(this.config);

  final PortfolioConfig config;

  PortfolioSleeveId mostUnderweightSleeve(PortfolioState state) {
    PortfolioSleeveId best = PortfolioSleeveId.psxDividend;
    double bestGap = double.negativeInfinity;
    for (final id in PortfolioSleeveId.values) {
      final target = config.targetWeights[id] ?? 0.0;
      final actual = state.actualWeight(id);
      final gap = target - actual;
      if (gap > bestGap) {
        bestGap = gap;
        best = id;
      }
    }
    return best;
  }

  MonthlyContributionPlan calculateMonthlyPlan(
    double budgetPkr,
    PortfolioState state,
  ) {
    final safeBudget = budgetPkr < 0 ? 0.0 : budgetPkr;
    final dcaTotal = safeBudget * config.dcaRatio;
    final dipReserveAdd = safeBudget * config.dipReserveRatio;

    final weightSum = PortfolioSleeveId.values
        .fold(0.0, (sum, id) => sum + (config.targetWeights[id] ?? 0.0));
    final norm = weightSum <= 0 ? 1.0 : weightSum;

    final allocations = <PortfolioSleeveId, double>{
      for (final id in PortfolioSleeveId.values)
        id: dcaTotal * ((config.targetWeights[id] ?? 0.0) / norm),
    };

    final projectedReserve = state.dipReservePkr + dipReserveAdd;
    final projectedNetWorth = state.totalNetWorthPkr + safeBudget;
    final projectedCapAmount = projectedNetWorth * config.dipReserveCapMax;
    final overCap = projectedReserve > projectedCapAmount && projectedNetWorth > 0;
    final excessSweep = overCap ? (projectedReserve - projectedCapAmount) : 0.0;

    return MonthlyContributionPlan(
      budgetPkr: safeBudget,
      sleeveAllocationsPkr: allocations,
      dipReservePkr: dipReserveAdd,
      dipReserveOverCap: overCap,
      excessSweepPkr: excessSweep,
      underweightSleeve: mostUnderweightSleeve(state),
      btcWithdrawReminder: state.binanceBtcUsd >= config.btcBatchThresholdUsd,
    );
  }

  List<SleeveDriftStatus> detectDrift(PortfolioState state) {
    return [
      for (final id in PortfolioSleeveId.values)
        () {
          final target = config.targetWeights[id] ?? 0.0;
          final actual = state.actualWeight(id);
          final delta = actual - target;
          return SleeveDriftStatus(
            sleeve: id,
            actualWeight: actual,
            targetWeight: target,
            delta: delta,
            isDrifting: delta.abs() > config.driftBand + 1e-9,
          );
        }(),
    ];
  }

  bool isRebalanceReviewMonth(DateTime date) {
    return date.month == DateTime.june || date.month == DateTime.december;
  }

  DrawdownEvaluationResult evaluateDrawdowns(
    List<AssetPeakQuote> quotes,
    Map<String, int> activeCooldownTier,
  ) {
    final nextCooldown = Map<String, int>.from(activeCooldownTier);
    final alerts = <DrawdownAlert>[];

    for (final quote in quotes) {
      final drop = quote.drawdownFraction;
      final t1 = quote.isCrypto ? config.btcTier1Drop : config.psxTier1Drop;
      final t2 = quote.isCrypto ? config.btcTier2Drop : config.psxTier2Drop;

      final tier = drop >= t2 ? 2 : (drop >= t1 ? 1 : 0);
      final previousTier = nextCooldown[quote.symbol] ?? 0;

      if (tier == 0) {
        nextCooldown.remove(quote.symbol);
        continue;
      }

      if (tier > previousTier) {
        final pct = (drop * 100).toStringAsFixed(1);
        alerts.add(
          DrawdownAlert(
            symbol: quote.symbol,
            tier: tier,
            drawdownFraction: drop,
            deployPercentOfReserve: 50,
            message: tier == 2
                ? '${quote.symbol} is down $pct% from its rolling high. Tier 2 reached: consider deploying the remaining 50% of Dip Reserve.'
                : '${quote.symbol} is down $pct% from its rolling high. Tier 1 reached: consider deploying 50% of Dip Reserve.',
          ),
        );
        nextCooldown[quote.symbol] = tier;
      }
    }

    return DrawdownEvaluationResult(
      newAlerts: alerts,
      updatedCooldownTiers: nextCooldown,
    );
  }

  DividendRecommendation recommendDividendRoute(
    double dividendPkr,
    PortfolioState state,
  ) {
    final target = mostUnderweightSleeve(state);
    final gap =
        (config.targetWeights[target] ?? 0.0) - state.actualWeight(target);
    return DividendRecommendation(
      amountPkr: dividendPkr < 0 ? 0.0 : dividendPkr,
      targetSleeve: target,
      weightGap: gap,
    );
  }
}

/// Preview fixtures rendered until live market feeds are connected via `harrbor-api`.
class PortfolioPreviewFixtures {
  const PortfolioPreviewFixtures._();

  static const PortfolioState sampleState = PortfolioState(
    sleeveValuesPkr: {
      PortfolioSleeveId.psxDividend: 840000,
      PortfolioSleeveId.psxGrowth: 540000,
      PortfolioSleeveId.gold: 460000,
      PortfolioSleeveId.bitcoin: 660000,
    },
    dipReservePkr: 480000,
    binanceBtcUsd: 460,
  );

  static const List<AssetPeakQuote> sampleQuotes = [
    AssetPeakQuote(
      symbol: 'KSE100',
      isCrypto: false,
      currentPrice: 103500,
      rollingPeakPrice: 117000,
    ),
    AssetPeakQuote(
      symbol: 'MEBL',
      isCrypto: false,
      currentPrice: 238,
      rollingPeakPrice: 250,
    ),
    AssetPeakQuote(
      symbol: 'BTC',
      isCrypto: true,
      currentPrice: 79000,
      rollingPeakPrice: 97000,
    ),
  ];

  static const List<MarketNewsSummary> sampleNews = [
    MarketNewsSummary(
      symbol: 'KSE100',
      headline: 'Banking and fertilizer earnings season updates',
      summary: 'Dividend announcements tracked against PSX Dividend Core weight.',
      dateLabel: 'Preview',
    ),
    MarketNewsSummary(
      symbol: 'GOLD',
      headline: 'USD/PKR and XAU/USD conversion ready for Sarafa override',
      summary: 'Gold sleeve converts 1 tola = 11.6638 g with optional premium %.',
      dateLabel: 'Preview',
    ),
    MarketNewsSummary(
      symbol: 'BTC',
      headline: 'Batch withdrawal threshold active',
      summary: 'Reminder triggers once exchange accumulation crosses configured USD cap.',
      dateLabel: 'Preview',
    ),
  ];
}
