import 'dart:math' as math;
import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Widths a [HarrborWindow] comes in. The look never changes, only the size.
enum HarrborWindowSize {
  /// Settings, Files, Portfolio, and windows opened from Settings.
  wide(1320, double.infinity),

  /// Smaller tools such as Live Usage.
  medium(980, 820);

  const HarrborWindowSize(this.maxWidth, this.maxHeight);

  final double maxWidth;
  final double maxHeight;
}

/// The one window every Harrbor menu, module and tool opens in: a card that
/// rises from the bottom edge, with a round close button in its corner.
///
/// The wallpaper around it stays as bright as it was. Do not add a scrim, and
/// do not build a second window style: add a [HarrborWindowSize] instead.
class HarrborWindow extends StatelessWidget {
  const HarrborWindow({
    super.key,
    required this.child,
    required this.onClose,
    this.onTapOutside,
    this.size = HarrborWindowSize.wide,
    this.blurBackground = false,
    this.overWindow = false,
    this.footer,
  });

  /// Space content leaves at the top right for the close button.
  static const double closeButtonSpace = 44;

  /// Padding every window's content starts from.
  static EdgeInsets contentPadding(double width) => width >= 820
      ? const EdgeInsets.fromLTRB(36, 30, 36, 0)
      : const EdgeInsets.fromLTRB(18, 22, 18, 0);

  final Widget child;
  final VoidCallback onClose;

  /// Defaults to [onClose].
  final VoidCallback? onTapOutside;
  final HarrborWindowSize size;
  final bool blurBackground;

  /// True when it opens on top of another window, which must not show through.
  final bool overWindow;

  /// Optional bar below the content, inside the card.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final mq = MediaQuery.of(context);
    final isDesktop = mq.size.width >= HarrborTheme.desktopBreakpoint;
    final minTopGap = isDesktop
        ? 48.0
        : math.max(mq.padding.top, (mq.size.height * 0.025).clamp(14.0, 28.0));
    final topGap = isDesktop
        ? math.max(minTopGap, mq.size.height - size.maxHeight)
        : minTopGap;
    final radius = BorderRadius.vertical(
      top: Radius.circular(isDesktop ? t.radiusSheet : t.radiusWindow),
    );
    final fill = overWindow
        ? t.windowFill.withAlpha(255)
        : (blurBackground ? t.windowFillBlur : t.windowFill);

    final card = Container(
      constraints: BoxConstraints(
        maxWidth: isDesktop ? size.maxWidth : double.infinity,
      ),
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: const [
          BoxShadow(
            color: Color(0x73000000),
            blurRadius: 40,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          children: [
            if (blurBackground && !overWindow)
              Positioned.fill(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                  child: const SizedBox.expand(),
                ),
              ),
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: radius,
                  border: Border.all(color: t.windowBorder, width: 0.8),
                ),
              ),
            ),
            Positioned.fill(
              child: Column(
                children: [
                  Expanded(child: child),
                  if (footer != null)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        12,
                        8,
                        12,
                        mq.padding.bottom + 12,
                      ),
                      child: footer,
                    ),
                ],
              ),
            ),
            Positioned(
              top: isDesktop ? 18 : 12,
              right: isDesktop ? 18 : 12,
              child: _CloseButton(onTap: onClose),
            ),
          ],
        ),
      ),
    );

    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTapOutside ?? onClose,
          ),
        ),
        Positioned.fill(
          top: topGap,
          left: isDesktop ? 32 : 0,
          right: isDesktop ? 32 : 0,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: t.motionNormal,
              curve: const Cubic(0.23, 1, 0.32, 1),
              builder: (context, v, content) => Opacity(
                opacity: (v / 0.45).clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(0, (1 - v) * 36),
                  child: content,
                ),
              ),
              child: card,
            ),
          ),
        ),
      ],
    );
  }
}

/// Title block at the top of every [HarrborWindow].
class HarrborWindowHeader extends StatelessWidget {
  const HarrborWindowHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.trailing,
    this.clearCloseButton = true,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  /// Turn off when the header does not reach the window's right edge.
  final bool clearCloseButton;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          title,
          style: TextStyle(
            color: t.textHeading,
            fontSize: 36,
            fontWeight: FontWeight.w700,
            letterSpacing: -1.0,
            height: 1.0,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 8),
          Text(subtitle!, style: TextStyle(color: t.textMuted, fontSize: 13)),
        ],
      ],
    );
    return Padding(
      padding: EdgeInsets.only(
        right: clearCloseButton ? HarrborWindow.closeButtonSpace : 0,
      ),
      child: trailing == null
          ? text
          : Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: t.spaceMd,
              runSpacing: t.spaceSm,
              children: [text, trailing!],
            ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return Tooltip(
      message: 'Close',
      child: Material(
        color: t.dockButton,
        shape: CircleBorder(side: BorderSide(color: t.borderStrong, width: 0.8)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: const SizedBox(
            width: 32,
            height: 32,
            child: Icon(Icons.close_rounded, color: Colors.white, size: 16),
          ),
        ),
      ),
    );
  }
}
