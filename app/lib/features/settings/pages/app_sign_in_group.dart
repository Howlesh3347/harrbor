import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bootstrap.dart';
import '../settings_page.dart';

/// What each app on the server asks for when it is opened in a browser.
class AppSignInGroup extends StatefulWidget {
  const AppSignInGroup({super.key, required this.runtime});

  final HarrborRuntime runtime;

  @override
  State<AppSignInGroup> createState() => _AppSignInGroupState();
}

class _AppSignInGroupState extends State<AppSignInGroup> {
  AppSignIns? get _shown => widget.runtime.connection.lastKnown.get('sign_ins');
  void _keep(AppSignIns got) {
    widget.runtime.connection.lastKnown.keep('sign_ins', got);
    if (mounted) setState(() {});
  }

  String? _problem;

  /// The app being changed.
  String? _busy;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final client = widget.runtime.connection.client;
    if (client == null) return;
    setState(() => _problem = null);
    try {
      _keep(await client.appSignIns());
    } on AppSignInException catch (err) {
      if (mounted) setState(() => _problem = err.message);
    }
  }

  Future<void> _change(AppSignIn app, AppSignInMode mode) async {
    final client = widget.runtime.connection.client;
    if (client == null || _busy != null) return;
    setState(() => _busy = app.app);
    try {
      _keep(await client.setAppSignIn(app.app, mode));
    } on AppSignInException catch (err) {
      widget.runtime.notifications.show(
        title: 'Sign-in not changed',
        message: err.message,
        icon: Icons.error_outline,
      );
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    if (shown == null && _problem == null) return const SizedBox.shrink();
    return SettingsGroup(
      title: 'Sign-in in a browser',
      children: [
        if (shown == null)
          HarrborSettingsRow(
            title: 'Could not load this',
            subtitle: _problem,
            trailing: HarrborButton(label: 'Try again', onPressed: _load),
          )
        else ...[
          HarrborSettingsRow(
            title: 'One password for every app',
            subtitle: shown.twoFactor
                ? 'Apps opened in Harrbor do not ask again. In a browser they ask for this.'
                : 'Codes are off in Account, so apps ask for the password only.',
          ),
          for (final app in shown.apps) _row(app),
        ],
      ],
    );
  }

  Widget _row(AppSignIn app) => HarrborSettingsRow(
        key: ValueKey('sign_in_${app.app}'),
        title: app.name,
        trailing: HarrborSelect<AppSignInMode>(
          semanticLabel: 'Sign-in for ${app.name}',
          value: app.mode,
          options: [
            for (final m in app.choices) HarrborOption(value: m, label: m.label),
          ],
          onChanged: _busy == null ? (m) => _change(app, m) : null,
        ),
      );
}
