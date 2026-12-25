import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/widgets.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_win_floating/webview_win_floating.dart' as win;

import '../../services/app_launcher.dart';
import '../../services/page_holes.dart';

/// Makes the page for an address. Tests pass their own.
typedef WebPageMaker = WebPage Function(Uri home, {Future<Uri>? start});

/// Pages can be shown inside Harrbor on these systems.
bool get canShowWebPages => Platform.isWindows || Platform.isAndroid;

///
/// [start] is where the first visit goes when that is not [home]: a link that is
/// already signed in. It must not fail.
WebPage makeWebPage(Uri home, {Future<Uri>? start}) => Platform.isWindows
    ? _WindowsWebPage(home, start)
    : _AndroidWebPage(home, start);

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

/// Whether a failed visit on Windows gets a message. "Connection aborted" is what
/// a link reports when it turns out to be a download, but also some addresses
/// that cannot be reached. With a page already there it is a download.
bool windowsVisitFailed(int code, {required bool pageShown}) {
  const connectionAborted = 9;
  return code != connectionAborted || !pageShown;
}

/// A web page that stays loaded while its window is open or in the background.
/// Uses the web engine Windows and Android already have.
abstract class WebPage extends ChangeNotifier {
  WebPage(this.home);

  /// Shown until the page draws itself, instead of a white flash.
  static final Color background =
      HarrborThemeTokens.darkDefaults.windowFill.withAlpha(255);

  /// Opens a link to another site. Tests replace it.
  @visibleForTesting
  static Future<bool> Function(String address) openOutside = openWebAddress;

  final Uri home;
  bool loading = true;
  bool canGoBack = false;

  /// Why the page could not open. Null when it did.
  String? problem;
  bool _disposed = false;

  /// True when Windows draws the page over Harrbor's own picture. Harrbor then
  /// shows on top of it only through `PageHoles`.
  bool get drawsOnTop => false;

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

/// Windows shows the page itself, as Edge does. Drawing it into Harrbor's
/// picture instead means filming it frame by frame, which stutters.
class _WindowsWebPage extends WebPage {
  _WindowsWebPage(super.home, this._first) {
    unawaited(_start());
  }

  /// Holds your sign-ins.
  static String get _profile =>
      '${Platform.environment['LOCALAPPDATA'] ?? Directory.systemTemp.path}'
      r'\Harrbor\web';

  final _web = win.WinWebViewController(
    params: win.WindowsWebViewControllerCreationParams(
      userDataFolder: _profile,
    ),
  );
  final Future<Uri>? _first;
  bool _ready = false;
  bool _failed = false;
  bool _pageShown = false;
  Timer? _stillLoading;

  Future<void> _start() async {
    try {
      // The first page on a PC has to set up the web engine.
      await _web
          .setBackgroundColor(WebPage.background)
          .timeout(const Duration(seconds: 60));
      await _web.setDefaultContextMenu(win.WinContextMenuMode.all);
      await _web.setNavigationDelegate(win.WinNavigationDelegate(
        // Not onNavigationRequest: it stops every link and loads it again, and
        // the second load is often lost.
        onPageStarted: (address) {
          _failed = false;
          if (_isOutside(address)) {
            _setLoading(false);
            unawaited(_web.cancelNavigate());
            unawaited(WebPage.openOutside(address));
          } else {
            _setLoading(true);
          }
        },
        onPageFinished: (address) {
          // Also reported after an error. The web engine tries again by itself,
          // so the message stays until a page really arrived.
          if (!_failed) {
            problem = null;
            _pageShown = true;
          }
          _setLoading(false);
          // It was there before it could be stopped.
          if (_isOutside(address)) unawaited(_web.goBack());
        },
        onHttpError: (_) {},
        onHistoryChanged: () => unawaited(_checkBack()),
        onWebResourceError: (error) {
          _failed = true;
          if (!windowsVisitFailed(error.errorCode, pageShown: _pageShown)) return;
          update(() => problem = 'The page could not be reached.');
        },
      ));
      await _web.loadRequest(await _first ?? home);
      update(() => _ready = true);
      // It is a new window to Windows, still without holes.
      PageHoles.refresh();
    } catch (_) {
      update(() {
        loading = false;
        problem = 'Harrbor needs Microsoft Edge WebView2 to show this page.';
      });
    }
  }

  bool _isOutside(String address) {
    final url = Uri.tryParse(address);
    return url != null &&
        (url.scheme == 'https' || url.scheme == 'http') &&
        !staysInside(home, url);
  }

  void _setLoading(bool value) {
    _stillLoading?.cancel();
    // A download never reports that it finished loading.
    if (value) {
      _stillLoading = Timer(
        const Duration(seconds: 20),
        () => update(() => loading = false),
      );
    }
    update(() => loading = value);
  }

  Future<void> _checkBack() async {
    final back = await _web.canGoBack();
    update(() => canGoBack = back);
  }

  @override
  bool get drawsOnTop => true;

  @override
  void reload() {
    if (!_ready) return;
    unawaited(problem == null ? _web.reload() : _web.loadRequest(home));
    update(() => problem = null);
  }

  @override
  void goBack() => unawaited(_web.goBack());

  /// Rests by itself while it is not on screen.
  @override
  Widget build(BuildContext context) => _ready
      ? win.WinWebViewWidget(controller: _web)
      : const SizedBox.expand();

  @override
  void dispose() {
    _stillLoading?.cancel();
    super.dispose();
    unawaited(_web.dispose().catchError((Object _) {}));
  }
}

class _AndroidWebPage extends WebPage {
  _AndroidWebPage(super.home, Future<Uri>? first) {
    _web
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(WebPage.background)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: (request) {
          final url = Uri.tryParse(request.url);
          if (url != null && staysInside(home, url)) {
            return NavigationDecision.navigate;
          }
          if (request.isMainFrame) unawaited(WebPage.openOutside(request.url));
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
      ));
    if (first == null) {
      unawaited(_web.loadRequest(home));
    } else {
      unawaited(first.then(_web.loadRequest));
    }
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

  /// Android draws the page itself. The default copies it into Harrbor's
  /// picture, which Flutter's own guide calls janky for web pages.
  @override
  Widget build(BuildContext context) {
    final platform = _web.platform;
    if (platform is! AndroidWebViewController) {
      return WebViewWidget(controller: _web);
    }
    return WebViewWidget.fromPlatformCreationParams(
      params: AndroidWebViewWidgetCreationParams(
        controller: platform,
        displayWithHybridComposition: true,
      ),
    );
  }
}
