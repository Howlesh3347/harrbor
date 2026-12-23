import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_windows/webview_flutter_windows.dart' as win;

import '../../services/app_launcher.dart';

/// Makes the page for an address. Tests pass their own.
typedef WebPageMaker = WebPage Function(Uri home);

/// Pages can be shown inside Harrbor on these systems.
bool get canShowWebPages => Platform.isWindows || Platform.isAndroid;

WebPage makeWebPage(Uri home) =>
    Platform.isWindows ? _WindowsWebPage(home) : _AndroidWebPage(home);

/// True when [url] belongs to the app at [home]. The sign-in page is on the
/// same domain, so it stays inside; links to other sites open in the browser.
bool staysInside(Uri home, Uri url) {
  if (url.scheme == 'about' || url.scheme == 'blob' || url.scheme == 'data') {
    return true;
  }
  if (url.scheme != 'https') return false;
  final parts = home.host.split('.');
  final site = parts.length <= 2 ? home.host : parts.sublist(1).join('.');
  return url.host == site || url.host.endsWith('.$site');
}

/// A web page that stays loaded while its window is open or in the background.
/// Uses the web engine Windows and Android already have.
abstract class WebPage extends ChangeNotifier {
  WebPage(this.home);

  /// Shown until the page draws itself, instead of a white flash.
  static final Color background =
      HarrborThemeTokens.darkDefaults.windowFill.withAlpha(255);

  final Uri home;
  bool loading = true;
  bool canGoBack = false;

  /// Why the page could not open. Null when it did.
  String? problem;
  bool _disposed = false;

  void reload();
  void goBack();

  /// Called when the page leaves the screen or returns, so it can rest.
  void setVisible(bool visible) {}

  Widget build(BuildContext context);

  @protected
  void update(VoidCallback change) {
    if (_disposed) return;
    change();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _WindowsWebPage extends WebPage {
  _WindowsWebPage(super.home) {
    _ready = _inOrder(_start);
  }

  /// Opening and closing pages takes turns: the shared profile, which holds
  /// your sign-ins, can only be set while no page is open.
  static Future<void> _queue = Future.value();
  static int _open = 0;

  static Future<void> _inOrder(Future<void> Function() job) =>
      _queue = _queue.then((_) => job()).catchError((Object _) {});

  static String get _profile =>
      '${Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path}'
      r'\Harrbor\web';

  final _web = win.WebviewController();
  final _listeners = <StreamSubscription<Object?>>[];
  late final Future<void> _ready;

  Future<void> _start() async {
    if (_disposed) return;
    try {
      if (_open == 0) {
        await win.WebviewController.initializeEnvironment(userDataPath: _profile);
      }
      await _web.initialize();
      _open++;
      _listeners.addAll([
        _web.url.listen(_onUrl),
        _web.loadingState.listen((state) => update(() {
              loading = state == win.LoadingState.loading;
              if (loading) problem = null;
            })),
        _web.historyChanged.listen((h) => update(() => canGoBack = h.canGoBack)),
        _web.onLoadError.listen((error) {
          if (error == win.WebErrorStatus.operationCanceled ||
              error == win.WebErrorStatus.connectionAborted) {
            return;
          }
          update(() => problem = 'The page could not be reached.');
        }),
      ]);
      await _web.setBackgroundColor(WebPage.background);
      await _web.setPopupWindowPolicy(win.WebviewPopupWindowPolicy.sameWindow);
      await _web.setDefaultContextMenusEnabled(true);
      await _web.loadUrl('$home');
      update(() {});
    } catch (_) {
      update(() {
        loading = false;
        problem = 'Harrbor needs Microsoft Edge WebView2 to show this page.';
      });
    }
  }

  void _onUrl(String address) {
    final url = Uri.tryParse(address);
    if (url == null || url.scheme != 'https' || staysInside(home, url)) return;
    unawaited(_web.stop());
    unawaited(canGoBack ? _web.goBack() : _web.loadUrl('$home'));
    unawaited(openWebAddress(address));
  }

  @override
  void reload() {
    if (!_web.value.isInitialized) return;
    unawaited(problem == null ? _web.reload() : _web.loadUrl('$home'));
    update(() => problem = null);
  }

  @override
  void goBack() => unawaited(_web.goBack());

  @override
  void setVisible(bool visible) => unawaited(_ready.then((_) async {
        if (_disposed || !_web.value.isInitialized) return;
        await (visible ? _web.resume() : _web.suspend());
      }).catchError((Object _) {}));

  @override
  Widget build(BuildContext context) => win.Webview(_web);

  @override
  void dispose() {
    final wasReady = _ready;
    super.dispose();
    unawaited(_inOrder(() async {
      await wasReady;
      for (final l in _listeners) {
        await l.cancel();
      }
      if (_web.value.isInitialized) _open--;
      await _web.dispose();
    }));
  }
}

class _AndroidWebPage extends WebPage {
  _AndroidWebPage(super.home) {
    _web
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(WebPage.background)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          final url = Uri.tryParse(request.url);
          if (url != null && staysInside(home, url)) {
            return NavigationDecision.navigate;
          }
          if (request.isMainFrame) unawaited(openWebAddress(request.url));
          return NavigationDecision.prevent;
        },
        onPageStarted: (_) => update(() {
          loading = true;
          problem = null;
        }),
        onPageFinished: (_) => unawaited(_finished()),
        onUrlChange: (_) => unawaited(_finished(keepLoading: true)),
        onWebResourceError: (error) {
          if (error.isForMainFrame != true) return;
          update(() {
            loading = false;
            problem = 'The page could not be reached.';
          });
        },
      ))
      ..loadRequest(home);
    final platform = _web.platform;
    if (platform is AndroidWebViewController) {
      platform.setOnShowFileSelector((_) async {
        final picked = await FilePicker.pickFiles();
        return [
          for (final f in picked)
            if (f.path != null) '${Uri.file(f.path!)}',
        ];
      });
    }
  }

  final _web = WebViewController();

  Future<void> _finished({bool keepLoading = false}) async {
    final back = await _web.canGoBack();
    update(() {
      if (!keepLoading) loading = false;
      canGoBack = back;
    });
  }

  @override
  void reload() {
    unawaited(problem == null ? _web.reload() : _web.loadRequest(home));
    update(() => problem = null);
  }

  @override
  void goBack() => unawaited(_web.goBack());

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _web);
}
