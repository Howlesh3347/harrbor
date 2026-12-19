import 'package:material_ui/material_ui.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';

/// Portfolio tracking, allocation rebalancing, DCA split, and alert rules module.
class PortfolioModule extends HarrborModule {
  const PortfolioModule();

  @override
  String get id => 'mod_portfolio';

  @override
  String get displayName => 'Portfolio';

  @override
  String get description => 'PKR allocation targets, monthly contribution split, alerts, and news.';

  @override
  ModuleCategory get category => ModuleCategory.finance;

  @override
  IconData get icon => Icons.pie_chart_outline;

  @override
  Set<DeviceKind> get supportedDevices => const {DeviceKind.desktop, DeviceKind.android};

  @override
  bool get isCoreProtected => false;

  @override
  Widget buildHome(BuildContext context, ModuleHost host) {
    final t = HarrborTheme.tokensOf(context);
    return ListView(
      padding: EdgeInsets.all(t.spaceLg),
      children: [
        HarrborWindowFrame(
          title: 'Portfolio overview',
          subtitle: 'Read-only tracking with configurable targets and alert bands.',
          leading: Icon(icon, color: t.textPrimary),
          trailing: const HarrborStatusBadge(label: 'Phase 4'),
          child: const Column(
            children: [
              HarrborSettingsRow(
                title: 'Contribution rule',
                subtitle: '80% scheduled allocation / 20% dip reserve across configured sleeves.',
                trailing: HarrborStatusBadge(label: '80 / 20'),
              ),
              HarrborSettingsRow(
                title: 'Alerts & summaries',
                subtitle: 'Rolling drawdown triggers, drift checks, and market news summaries.',
                trailing: HarrborStatusBadge(label: 'Phase 4'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
