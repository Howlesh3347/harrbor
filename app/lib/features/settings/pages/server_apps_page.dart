import 'dart:async';

import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../../bootstrap.dart';
import '../../../services/app_launcher.dart';
import '../settings_page.dart';

/// Apps that run on your server: what is installed, and what can be.
class ServerAppsPage extends StatefulWidget {
  const ServerAppsPage({
    super.key,
    required this.runtime,
    this.beside = false,
    this.openAddress = openWebAddress,
  });

  final HarrborRuntime runtime;
  final bool beside;
  final Future<bool> Function(String address) openAddress;

  /// Where the access key is made.
  static const String runtipiAddress = 'https://runtipi.harrbor.com';

  @override
  State<ServerAppsPage> createState() => _ServerAppsPageState();
}

class _ServerAppsPageState extends State<ServerAppsPage> {
  final _search = TextEditingController();
  final _key = TextEditingController();
  Timer? _typing;
  List<ServerAppListing> _found = const [];
  String _cursor = '';
  bool _searching = false;
  bool _connecting = false;
  String? _searchError;
  String? _keyError;

  /// Answers to an older search are dropped.
  int _asked = 0;

  ServerAppsStore get _store => widget.runtime.serverApps;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    await _store.refresh();
    if (mounted && _store.link == ServerAppsLink.connected) await _find();
  }

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _find({bool more = false}) async {
    final ask = ++_asked;
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final result =
          await _store.search(_search.text.trim(), cursor: more ? _cursor : '');
      if (!mounted || ask != _asked) return;
      setState(() {
        _found = [if (more) ..._found, ...result.apps];
        _cursor = result.cursor;
      });
    } on ServerAppsException catch (err) {
      if (mounted && ask == _asked) setState(() => _searchError = err.message);
    } finally {
      if (mounted && ask == _asked) setState(() => _searching = false);
    }
  }

  void _typed(String _) {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 350), _find);
  }

  Future<void> _connect() async {
    setState(() {
      _connecting = true;
      _keyError = null;
    });
    try {
      await _store.connect(_key.text);
      _key.clear();
      if (mounted) await _find();
    } on ServerAppsException catch (err) {
      if (mounted) setState(() => _keyError = err.message);
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  void _say(String title, String message, {bool problem = false}) =>
      widget.runtime.notifications.show(
        title: title,
        message: message,
        icon: problem ? Icons.error_outline : Icons.dns_outlined,
      );

  Future<void> _act(ServerApp app, String action) async {
    if (action == 'uninstall') {
      final sure = await showHarrborDialog<bool>(
        context: context,
        title: 'Remove ${app.name}?',
        message: 'This deletes the app and everything stored in it from your '
            'server.',
        actions: const [
          HarrborDialogAction(label: 'Cancel', result: false),
          HarrborDialogAction(
            label: 'Remove',
            result: true,
            variant: HarrborButtonVariant.destructive,
          ),
        ],
      );
      if (sure != true) return;
    }
    try {
      await _store.act(app.urn, action);
      if (action == 'uninstall') _say(app.name, 'Removed from your server.');
      if (action == 'update') _say(app.name, 'Updated.');
    } on ServerAppsException catch (err) {
      _say(app.name, err.message, problem: true);
    }
  }

  Future<void> _checkUpdate(ServerApp app) async {
    try {
      final details = await _store.details(app.urn);
      if (!mounted) return;
      if (!details.updateAvailable) {
        return _say(app.name, 'You have the newest version.');
      }
      final go = await showHarrborDialog<bool>(
        context: context,
        title: 'Update ${app.name}?',
        message: 'Version ${details.newVersion} is ready. A backup of the app '
            'is made first.',
        actions: const [
          HarrborDialogAction(label: 'Cancel', result: false),
          HarrborDialogAction(
            label: 'Update',
            result: true,
            variant: HarrborButtonVariant.primary,
          ),
        ],
      );
      if (go == true) await _act(app, 'update');
    } on ServerAppsException catch (err) {
      _say(app.name, err.message, problem: true);
    }
  }

  void _menu(ServerApp app, Offset at) => showHarrborMenu(
        context,
        position: at,
        items: [
          if (app.isRunning) ...[
            HarrborMenuItem(
              label: 'Restart',
              icon: Icons.restart_alt_rounded,
              onSelected: () => _act(app, 'restart'),
            ),
            HarrborMenuItem(
              label: 'Stop',
              icon: Icons.stop_circle_outlined,
              onSelected: () => _act(app, 'stop'),
            ),
          ] else
            HarrborMenuItem(
              label: 'Start',
              icon: Icons.play_circle_outline,
              onSelected: () => _act(app, 'start'),
            ),
          HarrborMenuItem(
            label: 'Check for an update',
            icon: Icons.system_update_alt,
            onSelected: () => _checkUpdate(app),
          ),
          HarrborMenuItem(
            label: 'Remove',
            icon: Icons.delete_outline_rounded,
            destructive: true,
            onSelected: () => _act(app, 'uninstall'),
          ),
        ],
      );

  Future<void> _install(ServerAppListing listing) async {
    final ServerAppDetails app;
    try {
      app = await _store.details(listing.urn);
    } on ServerAppsException catch (err) {
      return _say(listing.name, err.message, problem: true);
    }
    if (!mounted) return;
    final form = InstallForm(app);
    final go = await showHarrborDialog<bool>(
      context: context,
      title: 'Install ${app.name}',
      message: app.summary,
      content: InstallFormView(form: form),
      actions: const [
        HarrborDialogAction(label: 'Cancel', result: false),
        HarrborDialogAction(
          label: 'Install',
          result: true,
          variant: HarrborButtonVariant.primary,
        ),
      ],
    );
    final address = form.address.text.trim();
    final values = form.values();
    if (go != true) return;
    try {
      await _store.install(
        app,
        address: address,
        protect: form.protect,
        values: values,
      );
      _say('${app.name} is installed', 'You will find it on the home screen.');
    } on ServerAppsException catch (err) {
      _say('${app.name} was not installed', err.message, problem: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) => SettingsPageBody(
        title: SettingsPage.serverApps.title,
        beside: widget.beside,
        children: switch (_store.link) {
          ServerAppsLink.unknown => const [
              HarrborEmptyState(
                icon: Icons.dns_outlined,
                title: 'Looking at your server',
                message: 'This takes a moment.',
              ),
            ],
          ServerAppsLink.signedOut => const [
              HarrborEmptyState(
                icon: Icons.lock_outline,
                title: 'Sign in first',
                message: 'Server apps need your Harrbor server.',
              ),
            ],
          ServerAppsLink.offline => [
              HarrborEmptyState(
                icon: Icons.cloud_off_outlined,
                title: 'Runtipi is not answering',
                message: _store.problem,
                action: HarrborButton(label: 'Try again', onPressed: _start),
              ),
            ],
          ServerAppsLink.notConnected ||
          ServerAppsLink.keyRejected =>
            [_connectGroup()],
          ServerAppsLink.connected => _connected(),
        },
      ),
    );
  }

  Widget _connectGroup() {
    final t = HarrborTheme.tokensOf(context);
    final expired = _store.link == ServerAppsLink.keyRejected;
    return SettingsGroup(
      title: expired ? 'Connect Runtipi again' : 'Connect Runtipi',
      children: [
        SettingsBlock(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${expired ? '${_store.problem}\n\n' : ''}'
                'Runtipi runs the apps on your server. Harrbor needs an access '
                'key from it:\n\n'
                '1. Open Runtipi and go to Settings, then Security.\n'
                '2. Under Agent access, make a key named Harrbor. Set it to '
                '365 days.\n'
                '3. Copy the key and paste it here.',
                style: TextStyle(color: t.textSecondary, fontSize: 13, height: 1.45),
              ),
              const SizedBox(height: 14),
              HarrborField(
                key: const ValueKey('runtipi_key'),
                controller: _key,
                label: 'Access key',
                obscure: true,
                errorText: _keyError,
                onSubmitted: (_) => _connect(),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  HarrborButton(
                    label: 'Connect',
                    variant: HarrborButtonVariant.primary,
                    busy: _connecting,
                    onPressed: _connecting ? null : _connect,
                  ),
                  HarrborButton(
                    label: 'Open Runtipi',
                    icon: Icons.open_in_new_rounded,
                    onPressed: () =>
                        widget.openAddress(ServerAppsPage.runtipiAddress),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _logo(String urn) => HarrborAppIcon(
        icon: Icons.apps_rounded,
        size: 38,
        round: false,
        image: widget.runtime.serverLogoFor(urn),
      );

  List<Widget> _connected() {
    final apps = _store.apps;
    final have = {for (final a in apps) a.urn};
    return [
      SettingsGroup(
        title: 'Installed',
        children: [
          if (apps.isEmpty && _store.installing.isEmpty)
            const HarrborSettingsRow(
              title: 'No server apps yet.',
              subtitle: 'Pick one below. It opens from your home screen.',
            ),
          for (final app in apps) _installedRow(app),
          for (final e in _store.installing.entries)
            HarrborSettingsRow(
              leading: _logo(e.key),
              title: e.value,
              subtitle: 'Installing. This can take a few minutes.',
            ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: HarrborSearchField(
          key: const ValueKey('server_app_search'),
          controller: _search,
          hintText: 'Search apps to install',
          onChanged: _typed,
        ),
      ),
      SettingsGroup(
        title: 'Available',
        children: [
          if (_searchError != null)
            HarrborSettingsRow(
              title: 'Could not load the apps',
              subtitle: _searchError,
              trailing: HarrborButton(
                label: 'Try again',
                compact: true,
                onPressed: _find,
              ),
            )
          else if (_found.isEmpty)
            HarrborSettingsRow(
              title: _searching ? 'Loading' : 'No apps found.',
              subtitle: _searching ? null : 'Try another word.',
            ),
          for (final a in _found)
            HarrborSettingsRow(
              key: ValueKey('listing_${a.urn}'),
              leading: _logo(a.urn),
              title: a.name,
              subtitle: a.summary,
              trailing: have.contains(a.urn)
                  ? const HarrborStatusBadge(label: 'Installed')
                  : HarrborButton(
                      label: 'Install',
                      compact: true,
                      busy: _store.busyWith(a.urn) != null,
                      tooltip: a.compatible ? null : 'Needs a newer Runtipi',
                      onPressed: a.compatible && _store.busyWith(a.urn) == null
                          ? () => _install(a)
                          : null,
                    ),
            ),
          if (_cursor.isNotEmpty)
            SettingsBlock(
              child: Align(
                alignment: Alignment.centerLeft,
                child: HarrborButton(
                  label: 'Show more',
                  busy: _searching,
                  onPressed: _searching ? null : () => _find(more: true),
                ),
              ),
            ),
        ],
      ),
      SettingsGroup(
        title: 'Runtipi',
        children: [
          HarrborSettingsRow(
            title: 'Connected',
            subtitle: 'Advanced options are in Runtipi itself.',
            trailing: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                HarrborButton(
                  label: 'Open Runtipi',
                  compact: true,
                  onPressed: () =>
                      widget.openAddress(ServerAppsPage.runtipiAddress),
                ),
                HarrborButton(
                  label: 'Disconnect',
                  compact: true,
                  onPressed: () async {
                    try {
                      await _store.disconnect();
                    } on ServerAppsException catch (err) {
                      _say('Runtipi', err.message, problem: true);
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    ];
  }

  Widget _installedRow(ServerApp app) {
    final busy = _store.busyWith(app.urn);
    return HarrborSettingsRow(
      key: ValueKey('installed_${app.urn}'),
      leading: _logo(app.urn),
      title: app.name,
      subtitle: busy ??
          (app.isRunning
              ? (app.url.isEmpty ? 'Running' : Uri.parse(app.url).host)
              : 'Stopped'),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          HarrborButton(
            label: app.isRunning ? 'Open' : 'Start',
            compact: true,
            busy: busy != null,
            onPressed: busy != null || (app.isRunning && app.url.isEmpty)
                ? null
                : () => app.isRunning
                    ? widget.openAddress(app.url)
                    : _act(app, 'start'),
          ),
          Builder(
            builder: (context) => HarrborIconButton(
              icon: Icons.more_vert_rounded,
              label: 'More for ${app.name}',
              onPressed: busy != null
                  ? null
                  : () {
                      final box = context.findRenderObject()! as RenderBox;
                      _menu(app, box.localToGlobal(box.size.bottomLeft(Offset.zero)));
                    },
            ),
          ),
        ],
      ),
    );
  }
}

/// What the install window has been filled in with.
class InstallForm {
  InstallForm(this.app)
      : address = TextEditingController(text: app.address),
        texts = {
          for (final f in app.fields)
            if (f.type != 'boolean' && f.options.isEmpty)
              f.id: TextEditingController(text: '${f.initial ?? ''}'),
        },
        choices = {
          for (final f in app.fields)
            if (f.type == 'boolean')
              f.id: f.initial == true || f.initial == 'true'
            else if (f.options.isNotEmpty)
              f.id: '${f.initial ?? f.options.keys.first}',
        };

  final ServerAppDetails app;
  final TextEditingController address;
  final Map<String, TextEditingController> texts;
  final Map<String, Object> choices;
  bool protect = true;

  Map<String, Object?> values() => {
        for (final e in texts.entries)
          if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
        ...choices,
      };

  void dispose() {
    address.dispose();
    for (final c in texts.values) {
      c.dispose();
    }
  }
}

/// The questions in the install window.
class InstallFormView extends StatefulWidget {
  const InstallFormView({super.key, required this.form});

  final InstallForm form;

  @override
  State<InstallFormView> createState() => _InstallFormViewState();
}

class _InstallFormViewState extends State<InstallFormView> {
  @override
  void dispose() {
    // Here, not when a button is pressed: the closing window still shows it.
    widget.form.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final form = widget.form;
    final app = form.app;
    final t = HarrborTheme.tokensOf(context);
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (app.hasAddress) ...[
            HarrborField(
              key: const ValueKey('install_address'),
              controller: form.address,
              label: 'Address',
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 6),
            Text(
              'Opens at ${form.address.text.trim()}.${app.domain}',
              style: TextStyle(color: t.textMuted, fontSize: 12),
            ),
            const SizedBox(height: 6),
            HarrborSettingsRow(
              title: 'Ask for the Runtipi sign-in first',
              subtitle: 'Keeps strangers out. Turn it off if the app has its '
                  'own phone app.',
              trailing: Switch(
                key: const ValueKey('install_protect'),
                value: form.protect,
                onChanged: (v) => setState(() => form.protect = v),
              ),
            ),
          ],
          for (final f in app.fields) ...[
            const SizedBox(height: 12),
            if (f.type == 'boolean')
              HarrborSettingsRow(
                title: f.label,
                subtitle: f.hint.isEmpty ? null : f.hint,
                trailing: Switch(
                  value: form.choices[f.id] == true,
                  onChanged: (v) => setState(() => form.choices[f.id] = v),
                ),
              )
            else if (f.options.isNotEmpty)
              HarrborSettingsRow(
                title: f.label,
                subtitle: f.hint.isEmpty ? null : f.hint,
                trailing: HarrborSelect<String>(
                  semanticLabel: f.label,
                  value: '${form.choices[f.id]}',
                  options: [
                    for (final o in f.options.entries)
                      HarrborOption(value: o.key, label: o.value),
                  ],
                  onChanged: (v) => setState(() => form.choices[f.id] = v),
                ),
              )
            else
              HarrborField(
                controller: form.texts[f.id],
                label: f.isRequired ? f.label : '${f.label} (optional)',
                hint: f.hint,
                obscure: f.type == 'password',
                keyboardType: switch (f.type) {
                  'number' => TextInputType.number,
                  'email' => TextInputType.emailAddress,
                  'url' => TextInputType.url,
                  _ => null,
                },
              ),
          ],
        ],
      ),
    );
  }
}
