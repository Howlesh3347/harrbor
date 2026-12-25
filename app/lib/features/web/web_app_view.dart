import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/app_launcher.dart';
import 'web_page.dart';

/// A server app inside its Harrbor window: a bar, then the app's own page up to
/// the edges. A full window has no bar; `HarrborEdgePanel` does its work there.
class WebAppView extends StatefulWidget {
  const WebAppView({
    super.key,
    required this.name,
    required this.page,
    this.logo,
    this.openAddress = openWebAddress,
  });

  final String name;
  final WebPage page;
  final ImageProvider? logo;
  final Future<bool> Function(String address) openAddress;

  @override
  State<WebAppView> createState() => _WebAppViewState();
}

class _WebAppViewState extends State<WebAppView> {
  @override
  void initState() {
    super.initState();
    widget.page.setVisible(true);
  }

  @override
  void dispose() {
    widget.page.setVisible(false);
    super.dispose();
  }

  void _openOutside() => widget.openAddress('${widget.page.home}');

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final wide = MediaQuery.sizeOf(context).width >= HarrborTheme.desktopBreakpoint;
    final full = HarrborWindow.isFull(context);
    final inPlace = HarrborWindow.isInPlace(context);
    final corner = HarrborWindow.cornerSpace(context);
    final page = widget.page;
    return HarrborBackHandler(
      onBack: () {
        if (!page.canGoBack) return false;
        page.goBack();
        return true;
      },
      child: ListenableBuilder(
        listenable: page,
        builder: (context, _) => Column(
          children: [
            if (!full) SizedBox(
              // Lines up with the window's close button.
              height: wide ? 68 : 56,
              child: Padding(
                padding: EdgeInsets.only(
                  left: wide ? 24 : 16,
                  right: (wide ? 18 : 12) + corner,
                ),
                child: Row(
                  children: [
                    if (page.canGoBack)
                      HarrborIconButton(
                        key: const ValueKey('web_back'),
                        icon: Icons.arrow_back_rounded,
                        label: 'Back',
                        onPressed: page.goBack,
                      ),
                    if (widget.logo != null) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(7),
                        child: Image(
                          image: widget.logo!,
                          width: 28,
                          height: 28,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: Text(
                        widget.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: t.textHeading,
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    HarrborIconButton(
                      key: const ValueKey('web_reload'),
                      icon: Icons.refresh_rounded,
                      label: 'Reload',
                      onPressed: page.reload,
                    ),
                    HarrborIconButton(
                      key: const ValueKey('web_outside'),
                      icon: Icons.open_in_new_rounded,
                      label: 'Open in browser',
                      onPressed: _openOutside,
                    ),
                  ],
                ),
              ),
            ),
            // Beside the page, not on it: Windows draws the page on top.
            if (!full) SizedBox(
              height: 2,
              child: page.loading && page.problem == null
                  ? LinearProgressIndicator(
                      minHeight: 2,
                      color: t.accent,
                      backgroundColor: Colors.transparent,
                    )
                  : null,
            ),
            Expanded(
              key: const ValueKey('web_page'),
              child: page.problem != null
                  ? _Problem(
                      message: page.problem!,
                      onRetry: page.reload,
                      onOutside: _openOutside,
                    )
                  : ColoredBox(
                      color: WebPage.background,
                      // The page cannot follow the window while it slides in.
                      child: inPlace
                          ? page.build(context)
                          : const SizedBox.expand(),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Problem extends StatelessWidget {
  const _Problem({
    required this.message,
    required this.onRetry,
    required this.onOutside,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback onOutside;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(color: t.textSecondary, fontSize: 15),
            ),
            const SizedBox(height: 18),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 10,
              runSpacing: 10,
              children: [
                HarrborButton(label: 'Try again', onPressed: onRetry),
                HarrborButton(
                  label: 'Open in browser',
                  variant: HarrborButtonVariant.secondary,
                  onPressed: onOutside,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
