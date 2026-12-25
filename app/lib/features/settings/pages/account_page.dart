import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bootstrap.dart';
import '../settings_page.dart';

/// Sign-in, two-factor codes and signed-in devices.
class AccountPage extends StatefulWidget {
  const AccountPage({
    super.key,
    required this.runtime,
    required this.onReconnect,
    this.beside = false,
  });

  final HarrborRuntime runtime;
  final VoidCallback onReconnect;
  final bool beside;

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  bool? _totpEnabled;
  bool? _passwordSet;

  @override
  void initState() {
    super.initState();
    if (widget.runtime.connection.lastKnown.get<Map<String, dynamic>>('auth_status')
        case final status?) {
      _show(status);
    }
    _load();
  }

  Future<void> _load() async {
    if (!widget.runtime.connection.isConnected) return;
    try {
      final status = await HarrborApiClient(
        config: HarrborServerConfig(
          baseUrl: widget.runtime.connection.config.normalizedBaseUrl,
        ),
      ).fetchAuthStatus();
      widget.runtime.connection.lastKnown.keep('auth_status', status);
      if (mounted) setState(() => _show(status));
    } catch (_) {
      // Shown as unknown until the server answers.
    }
  }

  void _show(Map<String, dynamic> status) {
    _passwordSet = status['password_set'] == true;
    _totpEnabled = status['totp_enabled'] == true;
  }

  Future<void> _signOut() async {
    final client = widget.runtime.connection.client;
    if (client != null) {
      try {
        await client.logout();
      } catch (_) {}
    }
    // Harrbor closes everything and asks to sign in.
    await widget.runtime.forgetSession();
  }

  Future<void> _toggleTwoFactor(bool enable) async {
    final client = widget.runtime.connection.client;
    if (client == null) {
      widget.onReconnect();
      return;
    }
    if (enable) {
      try {
        final enroll = await client.enrollTwoFactor();
        final secret = '${enroll['secret'] ?? ''}';
        final uri = '${enroll['otpauth_uri'] ?? ''}';
        if (!mounted) return;
        final codeCtrl = TextEditingController();
        final confirmed = await showHarrborDialog<bool>(
          context: context,
          title: 'Turn on two-factor sign-in',
          message:
              'Add this key to your authenticator app (Google Authenticator, Aegis, Bitwarden), then enter the 6-digit code it shows.',
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SelectableText(
                secret,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: HarrborButton(
                  label: 'Copy setup link',
                  icon: Icons.copy_rounded,
                  variant: HarrborButtonVariant.ghost,
                  compact: true,
                  onPressed: () => Clipboard.setData(
                    ClipboardData(text: uri.isNotEmpty ? uri : secret),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              HarrborField(
                controller: codeCtrl,
                label: '6-digit code',
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                autofocus: true,
              ),
            ],
          ),
          actions: const [
            HarrborDialogAction(label: 'Cancel', result: false),
            HarrborDialogAction(
              label: 'Turn on',
              result: true,
              variant: HarrborButtonVariant.primary,
            ),
          ],
        );
        if (confirmed == true) {
          final enableRes = await client.enableTwoFactor(codeCtrl.text.trim());
          final recovery = (enableRes['recovery_codes'] is List)
              ? (enableRes['recovery_codes'] as List)
                  .map((e) => '$e')
                  .toList(growable: false)
              : const <String>[];
          if (!mounted) return;
          setState(() => _totpEnabled = true);
          widget.runtime.notifications.show(
            title: '2FA enabled',
            message: 'New device sign-ins now require a 6-digit code.',
            icon: Icons.security_outlined,
          );
          if (recovery.isNotEmpty) {
            await showHarrborDialog<void>(
              context: context,
              barrierDismissible: false,
              title: 'Save your recovery codes',
              message:
                  'Each code signs you in once if you lose your authenticator app. Store them in your password manager.',
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: HarrborTheme.tokensOf(context).groupFill,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: SelectableText(
                      recovery.join('\n'),
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 14,
                        height: 1.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: HarrborButton(
                      label: 'Copy codes',
                      icon: Icons.copy_rounded,
                      variant: HarrborButtonVariant.ghost,
                      compact: true,
                      onPressed: () => Clipboard.setData(
                        ClipboardData(text: recovery.join('\n')),
                      ),
                    ),
                  ),
                ],
              ),
              actions: const [
                HarrborDialogAction(
                  label: 'Done',
                  result: null,
                  variant: HarrborButtonVariant.primary,
                ),
              ],
            );
          }
        }
        codeCtrl.dispose();
      } catch (err) {
        widget.runtime.notifications.show(
          title: '2FA setup failed',
          message: '$err',
          icon: Icons.error_outline,
        );
      }
      return;
    }

    final pwCtrl = TextEditingController();
    final offCode = TextEditingController();
    final confirmed = await showHarrborDialog<bool>(
      context: context,
      title: 'Turn off two-factor sign-in',
      message: 'Harrbor and the apps on your server will ask for the password only.',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HarrborField(
            controller: pwCtrl,
            label: 'Password',
            obscure: true,
            autofocus: true,
          ),
          const SizedBox(height: 12),
          HarrborField(
            key: const ValueKey('two_factor_off_code'),
            controller: offCode,
            label: 'Current 6-digit code',
          ),
        ],
      ),
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(
          label: 'Turn off',
          result: true,
          variant: HarrborButtonVariant.destructive,
        ),
      ],
    );
    if (confirmed == true) {
      try {
        await client.disableTwoFactor(pwCtrl.text, offCode.text.trim());
        if (!mounted) return;
        setState(() => _totpEnabled = false);
        widget.runtime.notifications.show(
          title: '2FA disabled',
          message: 'Sign-in now uses password only.',
          icon: Icons.lock_open_outlined,
        );
      } catch (err) {
        widget.runtime.notifications.show(
          title: 'Could not disable 2FA',
          message: '$err',
          icon: Icons.error_outline,
        );
      }
    }
    pwCtrl.dispose();
    offCode.dispose();
  }

  Future<void> _showSessionsDialog() async {
    final client = widget.runtime.connection.client;
    if (client == null) return;
    try {
      var sessions = await client.fetchSessions();
      if (!mounted) return;
      await showHarrborDialog<void>(
        context: context,
        title: 'Signed-in devices',
        content: StatefulBuilder(
          builder: (context, setDlg) {
            final t = HarrborTheme.tokensOf(context);
            if (sessions.isEmpty) {
              return Text(
                'No other devices are signed in.',
                style: TextStyle(color: t.textSecondary, fontSize: 14),
              );
            }
            return ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 360),
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    for (final s in sessions)
                      HarrborSettingsRow(
                        title: '${s['device_name'] ?? 'Harrbor'}',
                        subtitle:
                            'Last active ${'${s['last_used_at'] ?? ''}'.split('T').first}',
                        trailing: HarrborButton(
                          label: 'Sign out',
                          compact: true,
                          variant: HarrborButtonVariant.destructive,
                          onPressed: () async {
                            await client.revokeSession('${s['id'] ?? ''}');
                            sessions = await client.fetchSessions();
                            setDlg(() {});
                          },
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
        actions: const [
          HarrborDialogAction(label: 'Close', result: null),
        ],
      );
    } catch (err) {
      widget.runtime.notifications.show(
        title: 'Could not load devices',
        message: '$err',
        icon: Icons.error_outline,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.runtime.connection,
      builder: (context, _) {
        final online = widget.runtime.connection.isConnected;
        return SettingsPageBody(
          title: SettingsPage.account.title,
          beside: widget.beside,
          children: [
            SettingsGroup(
              children: [
                HarrborSettingsRow(
                  icon: Icons.lock_outline,
                  highlighted: online,
                  title: online ? 'Signed in' : 'Offline',
                  subtitle: online
                      ? (_passwordSet == false
                          ? 'Create a password to sign in on other devices.'
                          : 'Connected to your server.')
                      : 'Files, wallpapers and settings sync again once connected.',
                  trailing: online
                      ? HarrborButton(label: 'Sign out', onPressed: _signOut)
                      : HarrborButton(
                          key: const ValueKey('connect_again'),
                          label: 'Connect again',
                          variant: HarrborButtonVariant.primary,
                          onPressed: widget.onReconnect,
                        ),
                ),
                if (online)
                  HarrborSettingsRow(
                    icon: Icons.security_outlined,
                    title: 'Two-factor authentication',
                    subtitle: 'Ask for a 6-digit code on a new device, and in a browser for your server apps.',
                    trailing: Switch(
                      value: _totpEnabled == true,
                      onChanged: _totpEnabled == null ? null : _toggleTwoFactor,
                    ),
                  ),
                if (online)
                  HarrborSettingsRow(
                    icon: Icons.devices_outlined,
                    title: 'Signed-in devices',
                    subtitle: 'See where you are signed in and sign out a device.',
                    opensPage: true,
                    onTap: _showSessionsDialog,
                  ),
              ],
            ),
          ],
        );
      },
    );
  }
}
