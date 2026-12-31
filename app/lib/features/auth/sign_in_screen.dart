import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../bootstrap.dart';

enum _SignInMode { checking, setup, password, twoFactor, recovery }

/// The way into Harrbor: password, then a 6-digit code when that is turned on,
/// or one of the saved recovery codes.
/// A new server asks for its first password here.
class SignInScreen extends StatefulWidget {
  const SignInScreen({
    super.key,
    required this.runtime,
    required this.brandMarkId,
    required this.wallpaperId,
    this.onSignedIn,
    this.initialForceTwoFactor = false,
  });

  final HarrborRuntime runtime;
  final String brandMarkId;
  final String wallpaperId;
  final VoidCallback? onSignedIn;
  final bool initialForceTwoFactor;

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  _SignInMode _mode = _SignInMode.checking;
  late final TextEditingController _urlController;
  late final TextEditingController _passwordController;
  late final TextEditingController _bootstrapTokenController;
  late final TextEditingController _recoveryController;
  late final List<TextEditingController> _otpControllers;
  late final List<FocusNode> _otpFocusNodes;
  bool _showServerField = false;
  bool _busy = false;
  String? _error;
  String _challengeId = '';

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(
      text: widget.runtime.connection.config.normalizedBaseUrl,
    );
    _passwordController = TextEditingController();
    _bootstrapTokenController = TextEditingController(
      text: widget.runtime.connection.config.apiToken,
    );
    _recoveryController = TextEditingController();
    _otpControllers = List.generate(6, (_) => TextEditingController());
    _otpFocusNodes = List.generate(6, (_) => FocusNode());

    if (widget.initialForceTwoFactor) {
      _mode = _SignInMode.twoFactor;
    } else {
      _checkServerAuthStatus();
    }
  }

  @override
  void dispose() {
    _urlController.dispose();
    _passwordController.dispose();
    _bootstrapTokenController.dispose();
    _recoveryController.dispose();
    for (final c in _otpControllers) {
      c.dispose();
    }
    for (final n in _otpFocusNodes) {
      n.dispose();
    }
    super.dispose();
  }

  /// What the server says is wrong, without the technical part around it.
  static String _said(Object error) {
    if (error is HttpException) {
      final answer = RegExp(r'^HTTP \d+: (\{.*\})$', dotAll: true).firstMatch(error.message);
      try {
        final said = answer == null ? null : jsonDecode(answer[1]!);
        if (said case {'detail': final String detail}) return detail;
      } on FormatException {
        // Not from Harrbor's server.
      }
    }
    return 'The server did not answer. Check your connection and try again.';
  }

  String get _deviceName =>
      widget.runtime.defaultDeviceKind == DeviceKind.android
          ? 'Harrbor Android'
          : 'Harrbor Windows';

  Future<void> _checkServerAuthStatus() async {
    setState(() {
      _mode = _SignInMode.checking;
      _error = null;
    });
    final client = HarrborApiClient(
      config: HarrborServerConfig(baseUrl: _urlController.text.trim()),
    );
    try {
      final status = await client.fetchAuthStatus();
      if (!mounted) return;
      final passwordSet = status['password_set'] == true;
      setState(() {
        _mode = passwordSet ? _SignInMode.password : _SignInMode.setup;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _mode = _SignInMode.password;
        _error = 'The server did not answer. Check your connection and try again.';
      });
    }
  }

  Future<void> _finishAuth(String token) async {
    final config = HarrborServerConfig(
      baseUrl: _urlController.text.trim(),
      apiToken: token,
    );
    await widget.runtime.signIn(config);
    widget.onSignedIn?.call();
  }

  Future<void> _submitSetup() async {
    final pw = _passwordController.text;
    final boot = _bootstrapTokenController.text.trim();
    if (pw.length < 8) {
      setState(() => _error = 'Choose a password of at least 8 characters.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final client = HarrborApiClient(
        config: HarrborServerConfig(
          baseUrl: _urlController.text.trim(),
          apiToken: boot,
        ),
      );
      final res = await client.setupPassword(
        password: pw,
        bootstrapToken: boot,
        deviceName: _deviceName,
      );
      await _finishAuth('${res['token']}');
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _said(err);
      });
    }
  }

  Future<void> _submitPassword() async {
    final pw = _passwordController.text;
    if (pw.isEmpty) {
      setState(() => _error = 'Enter your password.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final client = HarrborApiClient(
        config: HarrborServerConfig(baseUrl: _urlController.text.trim()),
      );
      final res = await client.loginWithPassword(
        password: pw,
        deviceName: _deviceName,
      );
      if (res['requires_2fa'] == true) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _challengeId = '${res['challenge_id'] ?? ''}';
          _mode = _SignInMode.twoFactor;
        });
        _otpFocusNodes.first.requestFocus();
        return;
      }
      await _finishAuth('${res['token']}');
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = _said(err);
      });
    }
  }

  Future<void> _submitOtp() async {
    final code = _otpControllers.map((c) => c.text.trim()).join();
    if (code.length != 6) return;
    await _submitCode(code);
  }

  /// Letters and digits, whatever stands between them.
  Future<void> _submitRecovery() async {
    final code = _recoveryController.text.replaceAll(RegExp('[^A-Za-z0-9]'), '');
    if (code.length != 8) {
      setState(() => _error = 'A recovery code has 8 letters and digits.');
      return;
    }
    await _submitCode(code);
  }

  Future<void> _submitCode(String code) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final client = HarrborApiClient(
        config: HarrborServerConfig(baseUrl: _urlController.text.trim()),
      );
      final res = await client.verifyTwoFactor(
        challengeId: _challengeId,
        code: code,
      );
      await _finishAuth('${res['token']}');
    } catch (err) {
      if (!mounted) return;
      for (final c in _otpControllers) {
        c.clear();
      }
      if (_mode == _SignInMode.twoFactor) _otpFocusNodes.first.requestFocus();
      setState(() {
        _busy = false;
        _error = _said(err);
      });
    }
  }

  void _show(_SignInMode mode) => setState(() {
        _mode = mode;
        _error = null;
      });

  void _onOtpChanged(int index, String value) {
    final digits = value.replaceAll(RegExp(r'\D'), '');
    if (digits.length > 1) {
      // Handle full 6-digit paste.
      for (var i = 0; i < 6; i++) {
        _otpControllers[i].text = i < digits.length ? digits[i] : '';
      }
      if (digits.length >= 6) {
        _submitOtp();
      } else {
        _otpFocusNodes[digits.length].requestFocus();
      }
      return;
    }
    if (digits.length == 1 && index < 5) {
      _otpFocusNodes[index + 1].requestFocus();
    }
    if (_otpControllers.every((c) => c.text.length == 1)) {
      _submitOtp();
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final photoFile = widget.runtime.wallpapers.activePhotoFile;

    return Stack(
      fit: StackFit.expand,
      children: [
        HarrborWallpaperBackdrop(
          wallpaperId: widget.wallpaperId,
          photoFile: photoFile,
          blur: 24,
          dim: 0.6,
          child: const SizedBox.expand(),
        ),
        SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 400),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    HarrborBrandMark(
                      markId: widget.brandMarkId,
                      size: 46,
                      color: Colors.white,
                    ),
                    const SizedBox(height: 18),
                    Text(
                      switch (_mode) {
                        _SignInMode.checking => 'Connecting',
                        _SignInMode.setup => 'Create password',
                        _SignInMode.password => 'Welcome back',
                        _SignInMode.twoFactor => 'Authenticate',
                        _SignInMode.recovery => 'Recovery code',
                      },
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.9,
                        height: 1.05,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      switch (_mode) {
                        _SignInMode.checking => 'Checking sign-in status...',
                        _SignInMode.setup =>
                          'Set a password for signing in on new devices. You can add 2FA afterwards.',
                        _SignInMode.password =>
                          'Enter your password to sign in to Harrbor',
                        _SignInMode.twoFactor =>
                          'Enter the 2FA code displayed in your authenticator app',
                        _SignInMode.recovery =>
                          'Enter one of the codes you saved when you turned 2FA on. Each works once.',
                      },
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: t.textSecondary,
                        fontSize: 13.5,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 26),
                    if (_mode == _SignInMode.checking)
                      const Padding(
                        padding: EdgeInsets.all(20),
                        child: CircularProgressIndicator(),
                      )
                    else if (_mode == _SignInMode.twoFactor)
                      _buildOtpBoxes(t)
                    else if (_mode == _SignInMode.recovery)
                      _buildRecovery()
                    else
                      _buildPasswordForm(t),
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: t.statusError, fontSize: 12.5),
                      ),
                    ],
                    const SizedBox(height: 22),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 8,
                      children: [
                        if (_mode == _SignInMode.twoFactor) ...[
                          HarrborButton(
                            label: 'Back',
                            variant: HarrborButtonVariant.ghost,
                            onPressed: _busy ? null : () => _show(_SignInMode.password),
                          ),
                          HarrborButton(
                            key: const ValueKey('signin_use_recovery'),
                            label: 'Use a recovery code',
                            variant: HarrborButtonVariant.ghost,
                            onPressed: _busy ? null : () => _show(_SignInMode.recovery),
                          ),
                        ] else if (_mode == _SignInMode.recovery)
                          HarrborButton(
                            label: 'Back',
                            variant: HarrborButtonVariant.ghost,
                            onPressed: _busy ? null : () => _show(_SignInMode.twoFactor),
                          )
                        else
                          HarrborButton(
                            label: _showServerField ? 'Hide server' : 'Server address',
                            variant: HarrborButtonVariant.ghost,
                            onPressed: () => setState(
                              () => _showServerField = !_showServerField,
                            ),
                          ),
                      ],
                    ),
                    _UpdateButton(updater: widget.runtime.updater),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPasswordForm(HarrborThemeTokens t) {
    final isSetup = _mode == _SignInMode.setup;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_showServerField || isSetup) ...[
          _PillInput(
            controller: _urlController,
            hintText: 'https://api.harrbor.com',
            obscure: false,
            onSubmitted: (_) => _checkServerAuthStatus(),
          ),
          const SizedBox(height: 10),
        ],
        if (isSetup) ...[
          _PillInput(
            key: const ValueKey('signin_bootstrap_token'),
            controller: _bootstrapTokenController,
            hintText: 'One-time server setup token',
            obscure: true,
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            Expanded(
              child: _PillInput(
                key: const ValueKey('signin_password_field'),
                controller: _passwordController,
                hintText: isSetup ? 'New password (min 8 chars)' : 'Password',
                obscure: true,
                onSubmitted: (_) => isSetup ? _submitSetup() : _submitPassword(),
              ),
            ),
            const SizedBox(width: 10),
            _submitButton(isSetup ? _submitSetup : _submitPassword),
          ],
        ),
      ],
    );
  }

  Widget _buildRecovery() => Row(
        children: [
          Expanded(
            child: _PillInput(
              key: const ValueKey('signin_recovery_field'),
              controller: _recoveryController,
              hintText: 'XXXX-XXXX',
              obscure: false,
              autofocus: true,
              onSubmitted: (_) => _submitRecovery(),
            ),
          ),
          const SizedBox(width: 10),
          _submitButton(_submitRecovery),
        ],
      );

  Widget _submitButton(VoidCallback submit) => Material(
        color: Colors.white,
        shape: const CircleBorder(),
        child: InkWell(
          key: const ValueKey('signin_submit_btn'),
          customBorder: const CircleBorder(),
          onTap: _busy ? null : submit,
          child: SizedBox(
            width: 48,
            height: 48,
            child: _busy
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.black,
                    ),
                  )
                : const Icon(
                    Icons.arrow_forward_rounded,
                    color: Colors.black,
                    size: 22,
                  ),
          ),
        ),
      );

  Widget _buildOtpBoxes(HarrborThemeTokens t) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < 6; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          SizedBox(
            width: 46,
            height: 58,
            child: TextField(
              key: ValueKey('otp_box_$i'),
              controller: _otpControllers[i],
              focusNode: _otpFocusNodes[i],
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              maxLength: 6,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 22,
                fontWeight: FontWeight.w600,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
              decoration: InputDecoration(
                counterText: '',
                filled: true,
                fillColor: const Color(0x1FFFFFFF),
                contentPadding: EdgeInsets.zero,
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: const BorderSide(
                    color: Color(0x28FFFFFF),
                    width: 1,
                  ),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(
                    color: t.brandLightest,
                    width: 1.8,
                  ),
                ),
              ),
              onChanged: (v) => _onOtpChanged(i, v),
            ),
          ),
        ],
      ],
    );
  }
}

/// Settings is behind the sign-in, so an update can be installed from here too.
class _UpdateButton extends StatelessWidget {
  const _UpdateButton({required this.updater});

  final HarrborUpdateController updater;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updater,
      builder: (context, _) {
        if (!updater.hasUpdate) return const SizedBox.shrink();
        final busy = updater.status == HarrborUpdateStatus.downloading ||
            updater.status == HarrborUpdateStatus.installing;
        final note = updater.errorMessage ?? updater.statusMessage;
        final t = HarrborTheme.tokensOf(context);
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            children: [
              HarrborButton(
                key: const ValueKey('signin_update'),
                label: 'Update to v${updater.availableRelease!.version}',
                onPressed: busy ? null : updater.installAvailableUpdate,
              ),
              if (note != null) ...[
                const SizedBox(height: 8),
                Text(
                  note,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: t.textSecondary, fontSize: 12.5),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _PillInput extends StatelessWidget {
  const _PillInput({
    super.key,
    required this.controller,
    required this.hintText,
    required this.obscure,
    this.autofocus = false,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String hintText;
  final bool obscure;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      autofocus: autofocus,
      onSubmitted: onSubmitted,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 14.5,
        letterSpacing: -0.2,
      ),
      decoration: InputDecoration(
        hintText: hintText,
        hintStyle: const TextStyle(color: Color(0x80FFFFFF), fontSize: 14),
        filled: true,
        fillColor: const Color(0x1AFFFFFF),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: const BorderSide(color: Color(0x26FFFFFF), width: 0.9),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(999),
          borderSide: const BorderSide(color: Color(0x99FFFFFF), width: 1.2),
        ),
      ),
    );
  }
}
