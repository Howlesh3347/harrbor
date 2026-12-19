import 'package:flutter_test/flutter_test.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mod_portfolio/mod_portfolio.dart';

void main() {
  group('PortfolioEngine', () {
    const engine = PortfolioEngine(PortfolioConfig());

    test('calculates 80/20 monthly split across 35/25/20/20 targets', () {
      const state = PortfolioState(
        sleeveValuesPkr: {
          PortfolioSleeveId.psxDividend: 350000,
          PortfolioSleeveId.psxGrowth: 250000,
          PortfolioSleeveId.gold: 200000,
          PortfolioSleeveId.bitcoin: 200000,
        },
        dipReservePkr: 50000,
        binanceBtcUsd: 500,
      );

      final plan = engine.calculateMonthlyPlan(100000, state);
      expect(plan.sleeveAllocationsPkr[PortfolioSleeveId.psxDividend], closeTo(28000, 0.01));
      expect(plan.sleeveAllocationsPkr[PortfolioSleeveId.psxGrowth], closeTo(20000, 0.01));
      expect(plan.sleeveAllocationsPkr[PortfolioSleeveId.gold], closeTo(16000, 0.01));
      expect(plan.sleeveAllocationsPkr[PortfolioSleeveId.bitcoin], closeTo(16000, 0.01));
      expect(plan.dipReservePkr, closeTo(20000, 0.01));
      expect(plan.dipReserveOverCap, isFalse);
      expect(plan.btcWithdrawReminder, isTrue);
    });

    test('flags dip reserve over 15% cap and recommends sweep sleeve', () {
      const state = PortfolioState(
        sleeveValuesPkr: {
          PortfolioSleeveId.psxDividend: 400000,
          PortfolioSleeveId.psxGrowth: 150000,
          PortfolioSleeveId.gold: 200000,
          PortfolioSleeveId.bitcoin: 250000,
        },
        dipReservePkr: 250000,
        binanceBtcUsd: 100,
      );

      final plan = engine.calculateMonthlyPlan(50000, state);
      expect(plan.dipReserveOverCap, isTrue);
      expect(plan.excessSweepPkr, greaterThan(0));
      expect(plan.underweightSleeve, PortfolioSleeveId.psxGrowth);
    });

    test('evaluates Tier 1 / Tier 2 drawdowns with cooldown deduplication', () {
      const quotes = [
        AssetPeakQuote(
          symbol: 'KSE100',
          isCrypto: false,
          currentPrice: 88,
          rollingPeakPrice: 100,
        ),
        AssetPeakQuote(
          symbol: 'BTC',
          isCrypto: true,
          currentPrice: 68,
          rollingPeakPrice: 100,
        ),
      ];

      final first = engine.evaluateDrawdowns(quotes, {});
      expect(first.newAlerts.length, 2);
      expect(first.newAlerts.first.tier, 1);
      expect(first.newAlerts.last.tier, 2);

      // Repeat check with same prices: cooldown suppresses duplicates.
      final second = engine.evaluateDrawdowns(quotes, first.updatedCooldownTiers);
      expect(second.newAlerts, isEmpty);

      // Recovery clears cooldown.
      final recovered = engine.evaluateDrawdowns(
        const [
          AssetPeakQuote(
            symbol: 'KSE100',
            isCrypto: false,
            currentPrice: 99,
            rollingPeakPrice: 100,
          ),
        ],
        first.updatedCooldownTiers,
      );
      expect(recovered.updatedCooldownTiers.containsKey('KSE100'), isFalse);
    });

    test('detects 5% drift and routes dividends to most underweight sleeve', () {
      const state = PortfolioState(
        sleeveValuesPkr: {
          PortfolioSleeveId.psxDividend: 340000,
          PortfolioSleeveId.psxGrowth: 190000,
          PortfolioSleeveId.gold: 200000,
          PortfolioSleeveId.bitcoin: 270000,
        },
        dipReservePkr: 100000,
        binanceBtcUsd: 0,
      );

      final drifts = engine.detectDrift(state);
      final btc = drifts.firstWhere((d) => d.sleeve == PortfolioSleeveId.bitcoin);
      final growth = drifts.firstWhere((d) => d.sleeve == PortfolioSleeveId.psxGrowth);
      expect(btc.isDrifting, isTrue);
      expect(growth.isDrifting, isTrue);

      final rec = engine.recommendDividendRoute(15000, state);
      expect(rec.targetSleeve, PortfolioSleeveId.psxGrowth);
      expect(rec.amountPkr, 15000);

      expect(engine.isRebalanceReviewMonth(DateTime(2026, 6, 15)), isTrue);
      expect(engine.isRebalanceReviewMonth(DateTime(2026, 12, 1)), isTrue);
      expect(engine.isRebalanceReviewMonth(DateTime(2026, 9, 1)), isFalse);
    });
  });

  testWidgets('PortfolioModule renders cleanly on desktop and mobile',
      (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const module = PortfolioModule();
    final host = ModuleHost(
      deviceKind: DeviceKind.desktop,
      settings: SettingsStore(),
      storage: const SystemFallbackStorageProvider(),
      openModule: (_) {},
    );

    await tester.pumpWidget(
      MaterialApp(
        theme: HarrborTheme.dark(),
        home: Scaffold(body: Builder(builder: (c) => module.buildHome(c, host))),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Portfolio overview'), findsOneWidget);
    expect(find.text('Monthly contribution calculator'), findsOneWidget);

    await tester.enterText(
      find.byKey(const ValueKey('portfolio_deposit_field')),
      '200000',
    );
    await tester.pumpAndSettle();
    expect(find.text('PKR 56,000'), findsOneWidget);

    // Narrow mobile check.
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpAndSettle();
    expect(find.text('Portfolio overview'), findsOneWidget);
  });
}
