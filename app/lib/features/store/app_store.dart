import 'dart:async';

import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../bootstrap.dart';
import '../../services/app_launcher.dart';
import '../settings/settings_page.dart' show SettingsBlock, SettingsGroup;

/// Name to category, in the order they are shown. The first shows everything.
const Map<String, String> kStoreCategories = {
  'All': '',
  'Finance': 'finance',
  'Media': 'media',
  'Photos': 'photography',
  'Music': 'music',
  'Books': 'books',
  'Social': 'social',
  'Tools': 'utilities',
  'Automation': 'automation',
  'AI': 'ai',
  'Data': 'data',
  'Security': 'security',
  'Network': 'network',
  'Games': 'gaming',
  'Development': 'development',
};

/// The app store window: apps on your server, and every app you can add.
class AppStoreView extends StatefulWidget {
  const AppStoreView({
    super.key,
    required this.runtime,
    this.openAddress = openWebAddress,
    this.openApp,
    this.openWebVersion,
    this.phoneAppInstalled = isPhoneAppInstalled,
  });

  final HarrborRuntime runtime;
  final Future<bool> Function(String address) openAddress;

  /// Opens an app in a Harrbor window. Null opens its address instead.
  final ValueChanged<ServerApp>? openApp;

  /// Opens it in a Harrbor window even when its phone app is installed.
  final ValueChanged<ServerApp>? openWebVersion;
  final Future<bool> Function(String package) phoneAppInstalled;

  void open(ServerApp app) =>
      openApp == null ? openAddress(app.url) : openApp!(app);

  /// Where the access key is made.
  static const ServerApp runtipi = ServerApp(
    urn: '_runtipi',
    name: 'Runtipi',
    url: 'https://runtipi.harrbor.com',
  );

  @override
  State<AppStoreView> createState() => _AppStoreViewState();
}

class _AppStoreViewState extends State<AppStoreView>
    with WidgetsBindingObserver {
  final _search = TextEditingController();
  final _key = TextEditingController();
  Timer? _typing;
  List<ServerAppListing> _found = const [];
  String _cursor = '';
  String _category = '';
  bool _searching = false;

  /// The app whose page is open, and what the server says about it.
  ServerAppListing? _app;
  ServerAppDetails? _details;
  String? _detailsError;

  /// The open app's own Android app is on this phone.
  bool _hasPhoneApp = false;
  bool _connecting = false;
  String? _searchError;
  String? _keyError;

  /// Answers to an older search are dropped.
  int _asked = 0;

  ServerAppsStore get _store => widget.runtime.serverApps;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_start());
  }

  /// Back from Google Play: the app may be installed now.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_checkPhoneApp());
  }

  Future<void> _checkPhoneApp() async {
    final urn = _app?.urn;
    final package = urn == null ? null : phoneAppFor(urn);
    final has = package != null && await widget.phoneAppInstalled(package);
    if (mounted && _app?.urn == urn && has != _hasPhoneApp) {
      setState(() => _hasPhoneApp = has);
    }
  }

  Future<void> _start() async {
    await _store.refresh();
    if (mounted && _store.link == ServerAppsLink.connected) await _find();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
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
          await _store.search(
        _search.text.trim(),
        cursor: more ? _cursor : '',
        category: _category,
      );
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

  void _pick(String category) {
    _category = category;
    _found = const [];
    _find();
  }

  Future<void> _openApp(ServerAppListing app) async {
    setState(() {
      if (_app?.urn != app.urn) _hasPhoneApp = false;
      _app = app;
      _details = null;
      _detailsError = null;
    });
    unawaited(_checkPhoneApp());
    try {
      final details = await _store.details(app.urn);
      if (mounted && _app?.urn == app.urn) setState(() => _details = details);
    } on ServerAppsException catch (err) {
      if (mounted && _app?.urn == app.urn) {
        setState(() => _detailsError = err.message);
      }
    }
  }

  /// Back to the list. False when it is already showing.
  bool _back() {
    if (_app == null) return false;
    setState(() => _app = null);
    return true;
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
      if (mounted && _app?.urn == app.urn) await _openApp(_app!);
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

  Future<void> _install(ServerAppDetails app) async {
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
    return HarrborBackHandler(
      onBack: _back,
      child: ListenableBuilder(
        listenable: _store,
        builder: (context, _) => LayoutBuilder(
          builder: (context, box) {
            final pad = HarrborWindow.contentPadding(box.maxWidth);
            final width = box.maxWidth - pad.horizontal;
            return AnimatedSwitcher(
              duration: HarrborTheme.tokensOf(context).motionFast,
              child: _app == null
                  ? KeyedSubtree(
                      key: const ValueKey('store_home'),
                      child: _home(pad, width),
                    )
                  : HarrborSubpage(
                      key: ValueKey('store_${_app!.urn}'),
                      onBack: _back,
                      child: _page(_app!, pad, width),
                    ),
            );
          },
        ),
      ),
    );
  }

  Widget _frame(EdgeInsets pad, Widget header, List<Widget> children) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(padding: pad.copyWith(bottom: 16), child: header),
          Expanded(
            child: HarrborPage(
              padding: EdgeInsets.fromLTRB(pad.left, 0, pad.right, 40),
              children: children,
            ),
          ),
        ],
      );

  Widget _home(EdgeInsets pad, double width) {
    final connected = _store.link == ServerAppsLink.connected;
    final search = HarrborSearchField(
      key: const ValueKey('server_app_search'),
      controller: _search,
      hintText: 'Search apps',
      onChanged: _typed,
    );
    final wide = width >= 640;
    return _frame(
      pad,
      HarrborWindowHeader(
        title: 'App store',
        subtitle: 'Apps that run on your own server',
        trailing: connected && wide ? SizedBox(width: 280, child: search) : null,
      ),
      switch (_store.link) {
        ServerAppsLink.unknown => const [
            HarrborEmptyState(
              icon: Icons.storefront_outlined,
              title: 'Opening the store',
              message: 'This takes a moment.',
            ),
          ],
        ServerAppsLink.signedOut => const [
            HarrborEmptyState(
              icon: Icons.lock_outline,
              title: 'Sign in first',
              message: 'The store needs your Harrbor server.',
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
        ServerAppsLink.notConnected || ServerAppsLink.keyRejected => [_connectGroup()],
        ServerAppsLink.connected => [
            if (!wide) ...[search, const SizedBox(height: 14)],
            ..._shelves(width),
          ],
      },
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
                        widget.open(AppStoreView.runtipi),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _logo(String urn, double size) => HarrborAppIcon(
        icon: Icons.apps_rounded,
        size: size,
        round: false,
        image: widget.runtime.serverLogoFor(urn),
      );

  /// Cards side by side, as many as fit. Each row is built when scrolled to.
  List<Widget> _rows(double width, List<Widget> cards) {
    const gap = 12.0;
    final across = (width / 310).floor().clamp(1, 4);
    return [
      for (var i = 0; i < cards.length; i += across)
        Padding(
          padding: const EdgeInsets.only(bottom: gap),
          child: Row(
            children: [
              for (var j = i; j < i + across; j++) ...[
                if (j > i) const SizedBox(width: gap),
                Expanded(child: j < cards.length ? cards[j] : const SizedBox()),
              ],
            ],
          ),
        ),
    ];
  }

  Widget _card({
    required Key key,
    required ServerAppListing app,
    required String line,
    Widget? trailing,
  }) {
    final t = HarrborTheme.tokensOf(context);
    return HarrborCard(
      key: key,
      padding: const EdgeInsets.all(14),
      onTap: () => _openApp(app),
      child: SizedBox(
        height: 56,
        child: Row(
          children: [
            _logo(app.urn, 52),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    app.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: t.textTitle,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.25,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Flexible(
                    child: Text(
                      line,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: t.textMuted, fontSize: 12, height: 1.25),
                    ),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 10), trailing],
          ],
        ),
      ),
    );
  }

  String _state(ServerApp app) =>
      _store.busyWith(app.urn) ??
      (app.isRunning
          ? (app.url.isEmpty ? 'Running' : Uri.parse(app.url).host)
          : 'Stopped');

  List<Widget> _shelves(double width) {
    final apps = _store.apps;
    final have = {for (final a in apps) a.urn};
    final browsing = _search.text.trim().isEmpty && _category.isEmpty;
    return [
      if (browsing && (apps.isNotEmpty || _store.installing.isNotEmpty)) ...[
        const HarrborSectionHeader(title: 'On your server'),
        ..._rows(width, [
          for (final app in apps)
            _card(
              key: ValueKey('installed_${app.urn}'),
              app: ServerAppListing(urn: app.urn, name: app.name),
              line: app.update.isEmpty || _store.busyWith(app.urn) != null
                  ? _state(app)
                  : 'Update available',
              trailing: app.update.isEmpty ? _mainButton(app) : _updateButton(app),
            ),
          for (final e in _store.installing.entries)
            _card(
              key: ValueKey('installing_${e.key}'),
              app: ServerAppListing(urn: e.key, name: e.value),
              line: 'Installing. This can take a few minutes.',
            ),
        ]),
        const SizedBox(height: 14),
      ],
      _categories(width),
      const SizedBox(height: 14),
      if (_searchError != null)
        HarrborEmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Could not load the apps',
          message: _searchError!,
          action: HarrborButton(label: 'Try again', onPressed: _find),
        )
      else if (_found.isEmpty)
        HarrborEmptyState(
          icon: Icons.search_rounded,
          title: _searching ? 'Loading' : 'No apps found',
          message: _searching ? 'This takes a moment.' : 'Try another word or category.',
        ),
      ..._rows(width, [
        for (final a in _found)
          _card(
            key: ValueKey('listing_${a.urn}'),
            app: a,
            line: a.summary,
            trailing: have.contains(a.urn)
                ? const HarrborStatusBadge(label: 'Installed')
                : null,
          ),
      ]),
      if (_search.text.trim().isNotEmpty && !_searching)
        Align(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: HarrborButton(
              key: const ValueKey('search_play'),
              label: 'Look for a phone app on Google Play',
              icon: Icons.phone_android_rounded,
              variant: HarrborButtonVariant.ghost,
              onPressed: () =>
                  widget.openAddress(playStoreSearch(_search.text.trim())),
            ),
          ),
        ),
      if (_cursor.isNotEmpty)
        Align(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: HarrborButton(
              label: 'Show more',
              busy: _searching,
              onPressed: _searching ? null : () => _find(more: true),
            ),
          ),
        ),
      if (browsing)
        Padding(
          padding: const EdgeInsets.only(top: 18),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              HarrborButton(
                label: 'Open Runtipi',
                icon: Icons.open_in_new_rounded,
                compact: true,
                variant: HarrborButtonVariant.ghost,
                onPressed: () => widget.open(AppStoreView.runtipi),
              ),
              HarrborButton(
                label: 'Disconnect the store',
                compact: true,
                variant: HarrborButtonVariant.ghost,
                onPressed: () async {
                  try {
                    await _store.disconnect();
                  } on ServerAppsException catch (err) {
                    _say('App store', err.message, problem: true);
                  }
                },
              ),
            ],
          ),
        ),
    ];
  }

  /// All categories at once where there is room, one sideways strip on a phone.
  Widget _categories(double width) {
    final buttons = [
      for (final c in kStoreCategories.entries)
        HarrborButton(
          key: ValueKey('category_${c.value}'),
          label: c.key,
          compact: true,
          variant: c.value == _category
              ? HarrborButtonVariant.secondary
              : HarrborButtonVariant.ghost,
          onPressed: () => _pick(c.value),
        ),
    ];
    return width >= 640
        ? Wrap(spacing: 4, runSpacing: 4, children: buttons)
        : SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(spacing: 4, children: buttons),
          );
  }

  /// On the card itself, so an update is never something to look for. The app
  /// still opens from the home screen and from its own page.
  Widget _updateButton(ServerApp app, {bool compact = true}) {
    final busy = _store.busyWith(app.urn) != null;
    return HarrborButton(
      key: ValueKey('update_${app.urn}'),
      label: 'Update',
      compact: compact,
      variant: HarrborButtonVariant.primary,
      busy: busy,
      onPressed: busy ? null : () => _checkUpdate(app),
    );
  }

  /// Open, or Start when it is stopped.
  Widget _mainButton(ServerApp app, {bool compact = true}) {
    final busy = _store.busyWith(app.urn) != null;
    return HarrborButton(
      label: app.isRunning ? 'Open' : 'Start',
      compact: compact,
      variant: compact ? HarrborButtonVariant.secondary : HarrborButtonVariant.primary,
      busy: busy,
      onPressed: busy || (app.isRunning && app.url.isEmpty)
          ? null
          : () => app.isRunning ? widget.open(app) : _act(app, 'start'),
    );
  }

  /// One app: what it is, and everything you can do with it.
  Widget _page(ServerAppListing listing, EdgeInsets pad, double width) {
    final t = HarrborTheme.tokensOf(context);
    final details = _details;
    final app = _store.byUrn(listing.urn);
    final busy = _store.busyWith(listing.urn);
    final by = [
      if (details != null && details.author.isNotEmpty) 'By ${details.author}',
      if (details != null && details.version.isNotEmpty) 'version ${details.version}',
    ].join(', ');
    return _frame(
      pad,
      HarrborWindowHeader(title: listing.name),
      [
        HarrborCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _logo(listing.urn, width >= 640 ? 84 : 64),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          details?.summary ?? listing.summary,
                          style: TextStyle(
                            color: t.textPrimary,
                            fontSize: 15,
                            height: 1.35,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          app == null ? by : (busy ?? _state(app)),
                          style: TextStyle(color: t.textMuted, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (app == null)
                    HarrborButton(
                      key: const ValueKey('store_install'),
                      label: busy ?? 'Install',
                      variant: HarrborButtonVariant.primary,
                      busy: busy != null,
                      onPressed: busy == null && details != null && details.compatible
                          ? () => _install(details)
                          : null,
                    )
                  else ...[
                    _mainButton(app, compact: false),
                    if (app.isRunning) ...[
                      _action(app, busy, 'Restart', () => _act(app, 'restart')),
                      _action(app, busy, 'Stop', () => _act(app, 'stop')),
                    ],
                    if (app.update.isEmpty)
                      _action(app, busy, 'Check for an update', () => _checkUpdate(app))
                    else
                      _updateButton(app, compact: false),
                    _action(
                      app,
                      busy,
                      'Remove',
                      () => _act(app, 'uninstall'),
                      variant: HarrborButtonVariant.destructive,
                    ),
                  ],
                  ..._phoneButtons(listing, app),
                  if (details != null && details.website.isNotEmpty)
                    HarrborButton(
                      label: 'Website',
                      icon: Icons.open_in_new_rounded,
                      variant: HarrborButtonVariant.ghost,
                      onPressed: () => widget.openAddress(details.website),
                    ),
                ],
              ),
              if (details != null && !details.compatible) ...[
                const SizedBox(height: 12),
                Text(
                  'This app needs a newer Runtipi.',
                  style: TextStyle(color: t.statusWarning, fontSize: 13),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 22),
        if (_detailsError != null)
          HarrborEmptyState(
            icon: Icons.cloud_off_outlined,
            title: 'Could not load this app',
            message: _detailsError!,
            action: HarrborButton(
              label: 'Try again',
              onPressed: () => _openApp(listing),
            ),
          )
        else if (details != null)
          Align(
            alignment: Alignment.centerLeft,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: _description(details.description),
            ),
          ),
      ],
    );
  }

  /// Its Android app: get it from Google Play, or the web version once it is
  /// installed, because Open then opens the phone app.
  List<Widget> _phoneButtons(ServerAppListing listing, ServerApp? app) {
    final package = phoneAppFor(listing.urn);
    if (package == null) return const [];
    final web = widget.openWebVersion;
    if (_hasPhoneApp) {
      return [
        if (web != null && app != null && app.isRunning && app.url.isNotEmpty)
          HarrborButton(
            key: const ValueKey('open_web_version'),
            label: 'Open web version',
            onPressed: () => web(app),
          ),
      ];
    }
    return [
      HarrborButton(
        key: const ValueKey('get_phone_app'),
        label: 'Phone app on Google Play',
        icon: Icons.phone_android_rounded,
        onPressed: () => widget.openAddress(playStorePage(package)),
      ),
    ];
  }

  Widget _description(String text) {
    final t = HarrborTheme.tokensOf(context);
    final body = Theme.of(context).textTheme.bodyMedium!
        .copyWith(color: t.textSecondary, fontSize: 14, height: 1.5);
    TextStyle heading(double size) => body.copyWith(
          color: t.textTitle,
          fontSize: size,
          fontWeight: FontWeight.w600,
        );
    return MarkdownBody(
      data: text,
      onTapLink: (_, href, __) => widget.openAddress(href ?? ''),
      // Pictures would be fetched from anywhere on the internet.
      imageBuilder: (_, __, ___) => const SizedBox.shrink(),
      styleSheet: MarkdownStyleSheet(
        p: body,
        listBullet: body,
        em: body.copyWith(fontStyle: FontStyle.italic),
        strong: body.copyWith(fontWeight: FontWeight.w600),
        h1: heading(19),
        h2: heading(16.5),
        h3: heading(15),
        h4: heading(14),
        code: body.copyWith(color: t.textPrimary),
        blockquote: body,
        blockSpacing: 10,
        a: body.copyWith(color: t.brandLightest),
      ),
    );
  }

  Widget _action(
    ServerApp app,
    String? busy,
    String label,
    VoidCallback onPressed, {
    HarrborButtonVariant variant = HarrborButtonVariant.secondary,
  }) =>
      HarrborButton(
        label: label,
        variant: variant,
        onPressed: busy == null ? onPressed : null,
      );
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
            if (!app.mustProtect) const SizedBox(height: 6),
            if (!app.mustProtect)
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
