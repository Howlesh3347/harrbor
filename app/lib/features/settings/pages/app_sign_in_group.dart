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
  AppSignIns? _shown;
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
      final got = await client.appSignIns();
      if (mounted) setState(() => _shown = got);
    } on AppSignInException catch (err) {
      if (mounted) setState(() => _problem = err.message);
    }
  }

  Future<void> _change(AppSignIn app, AppSignInMode mode, {bool? ownPassword}) async {
    final client = widget.runtime.connection.client;
    if (client == null || _busy != null) return;
    setState(() => _busy = app.app);
    try {
      final got = await client.setAppSignIn(app.app, mode, ownPassword: ownPassword);
      if (mounted) setState(() => _shown = got);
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

  /// Immich changes its own sign-in settings only for its owner's key.
  Future<void> _connect(AppSignIn app) async {
    final client = widget.runtime.connection.client;
    if (client == null) return;
    final key = TextEditingController();
    final done = await showHarrborDialog<bool>(
      context: context,
      title: 'Use the Harrbor sign-in for ${app.name}',
      message: 'In ${app.name}, open Account settings, then API keys, and make a '
          'new key with these three permissions: user.read, systemConfig.read '
          'and systemConfig.update.',
      content: HarrborField(
        key: const ValueKey('immich_key'),
        controller: key,
        label: '${app.name} key',
        obscure: true,
        autofocus: true,
      ),
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(
          label: 'Connect',
          result: true,
          variant: HarrborButtonVariant.primary,
        ),
      ],
    );
    final text = key.text;
    key.dispose();
    if (done != true || !mounted) return;
    try {
      await client.connectImmich(text);
    } on AppSignInException catch (err) {
      widget.runtime.notifications.show(
        title: '${app.name} is not connected',
        message: err.message,
        icon: Icons.error_outline,
      );
      return;
    }
    await _change(app, AppSignInMode.both);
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
          for (final app in shown.apps) ..._rows(app),
        ],
      ],
    );
  }

  List<Widget> _rows(AppSignIn app) => [
        HarrborSettingsRow(
          key: ValueKey('sign_in_${app.app}'),
          title: app.name,
          value: app.connected && app.choices.length < 2 ? app.mode.label : null,
          subtitle: app.connected ? null : 'Uses its own password now.',
          trailing: !app.connected
              ? HarrborButton(
                  label: 'Use Harrbor sign-in',
                  onPressed: _busy == null ? () => _connect(app) : null,
                )
              : app.choices.length < 2
                  ? null
                  : HarrborSelect<AppSignInMode>(
                      semanticLabel: 'Sign-in for ${app.name}',
                      value: app.mode,
                      options: [
                        for (final m in app.choices)
                          HarrborOption(value: m, label: m.label),
                      ],
                      onChanged: _busy == null ? (m) => _change(app, m) : null,
                    ),
        ),
        if (app.connected && app.ownPassword != null && app.mode != AppSignInMode.own)
          HarrborSettingsRow(
            title: "Also accept ${app.name}'s own password",
            subtitle: app.worked
                ? null
                : 'Can be turned off after you signed in to ${app.name} with Harrbor once.',
            trailing: Switch(
              key: ValueKey('own_password_${app.app}'),
              value: app.ownPassword!,
              onChanged: _busy == null && (app.worked || !app.ownPassword!)
                  ? (on) => _change(app, app.mode, ownPassword: on)
                  : null,
            ),
          ),
      ];
}
