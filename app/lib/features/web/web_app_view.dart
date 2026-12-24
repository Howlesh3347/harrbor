import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/app_launcher.dart';
import 'web_page.dart';

/// A server app inside its Harrbor window: a bar, then the app's own page up to
/// the edges. In a full window the bar is as slim as it can be.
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
    final barHeight = full
        ? HarrborWindow.slimBar
        : wide
            ? 68.0
            : 56.0;
    final logoSize = full ? 22.0 : 28.0;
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
            SizedBox(
              // Lines up with the window's close button.
              height: barHeight,
              child: Padding(
                padding: EdgeInsets.only(
                  left: full ? 12 : (wide ? 24 : 16),
                  right: (full ? 10 : (wide ? 18 : 12)) + corner,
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
                          width: logoSize,
                          height: logoSize,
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
                          fontSize: full ? 14 : 17,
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
            SizedBox(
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
              child: page.problem != null
                  ? _Problem(
                      message: page.problem!,
                      onRetry: page.reload,
                      onOutside: _openOutside,
                    )
                  : _RoomForMessages(
                      needed: page.drawsOnTop,
                      child: ColoredBox(
                        color: WebPage.background,
                        // The page cannot follow the window while it slides in.
                        child: inPlace
                            ? page.build(context)
                            : const SizedBox.expand(),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Moves the page down while a message shows, where it would cover it.
class _RoomForMessages extends StatefulWidget {
  const _RoomForMessages({required this.needed, required this.child});

  final bool needed;
  final Widget child;

  @override
  State<_RoomForMessages> createState() => _RoomForMessagesState();
}

class _RoomForMessagesState extends State<_RoomForMessages> {
  @override
  Widget build(BuildContext context) {
    final messages = HarrborToastScope.maybeOf(context);
    if (!widget.needed || messages == null) return widget.child;
    return ListenableBuilder(
      listenable: messages,
      builder: (context, page) {
        var room = 0.0;
        if (messages.toasts.isNotEmpty && !messages.suspended) {
          final box = context.findRenderObject();
          final top = box is RenderBox && box.hasSize
              ? box.localToGlobal(Offset.zero).dy
              : 0.0;
          room = (HarrborNotificationDeck.bottom(context) - top)
              .clamp(0.0, double.infinity);
        }
        return Padding(padding: EdgeInsets.only(top: room), child: page);
      },
      child: widget.child,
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
