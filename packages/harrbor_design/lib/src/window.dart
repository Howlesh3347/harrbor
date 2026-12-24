import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'tokens.dart';

/// Widths a [HarrborWindow] comes in. The look never changes, only the size.
enum HarrborWindowSize {
  /// Server apps, which bring a whole page of their own.
  large(1800, double.infinity),

  /// Settings, Files, and windows opened from Settings.
  wide(1320, double.infinity),

  /// Smaller tools such as Live Usage.
  medium(980, 820);

  const HarrborWindowSize(this.maxWidth, this.maxHeight);

  final double maxWidth;
  final double maxHeight;
}

/// The one window every Harrbor menu, module and tool opens in: a card that
/// rises from the bottom edge, with round buttons in its corner. With [full] it
/// fills the screen instead, and the corner also leads back home.
///
/// The wallpaper around it stays as bright as it was. Do not add a scrim, and
/// do not build a second window style: add a [HarrborWindowSize] instead.
class HarrborWindow extends StatefulWidget {
  const HarrborWindow({
    super.key,
    required this.child,
    required this.onClose,
    this.onTapOutside,
    this.size = HarrborWindowSize.wide,
    this.backdrop,
    this.overWindow = false,
    this.footer,
    this.full = false,
    this.onToggleFull,
  });

  /// Height of the bar an app shows at the top of a [full] window. The corner
  /// buttons are centred on it.
  static const double slimBar = 48;

  static const double _button = 32;
  static const double _buttonGap = 8;

  static _WindowScope? _scope(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_WindowScope>();

  /// Space content leaves at the top right for the corner buttons.
  static double cornerSpace(BuildContext context) {
    final buttons = _scope(context)?.buttons ?? 1;
    return buttons * (_button + _buttonGap) + 4;
  }

  /// Whether the window around [context] fills the screen.
  static bool isFull(BuildContext context) => _scope(context)?.full ?? false;

  /// False while the window is still moving into place.
  static bool isInPlace(BuildContext context) =>
      _scope(context)?.inPlace ?? true;

  /// Padding every window's content starts from.
  static EdgeInsets contentPadding(double width) => width >= 820
      ? const EdgeInsets.fromLTRB(36, 30, 36, 0)
      : const EdgeInsets.fromLTRB(18, 22, 18, 0);

  final Widget child;
  final VoidCallback onClose;

  /// Defaults to [onClose]. In a [full] window, where nothing is outside, the
  /// Home button does the same.
  final VoidCallback? onTapOutside;
  final HarrborWindowSize size;

  /// Screen-sized picture seen through the card, normally the wallpaper with a
  /// blur baked in. It lines up with the real wallpaper around the card, and
  /// costs nothing extra while scrolling, unlike a live blur.
  final Widget? backdrop;

  /// True when it opens on top of another window, which must not show through.
  final bool overWindow;

  /// Optional bar below the content, inside the card.
  final Widget? footer;

  /// Fills the whole screen.
  final bool full;

  /// Shows a button that switches [full]. Null for windows that have one size.
  final VoidCallback? onToggleFull;

  @override
  State<HarrborWindow> createState() => _HarrborWindowState();
}

class _WindowScope extends InheritedWidget {
  const _WindowScope({
    required this.full,
    required this.inPlace,
    required this.buttons,
    required super.child,
  });

  final bool full;
  final bool inPlace;
  final int buttons;

  @override
  bool updateShouldNotify(_WindowScope old) =>
      full != old.full || inPlace != old.inPlace || buttons != old.buttons;
}

class _HarrborWindowState extends State<HarrborWindow> {
  bool _inPlace = false;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final mq = MediaQuery.of(context);
    final full = widget.full;
    final size = widget.size;
    final isDesktop = mq.size.width >= HarrborTheme.desktopBreakpoint;
    final minTopGap = isDesktop
        ? 48.0
        : math.max(mq.padding.top, (mq.size.height * 0.025).clamp(14.0, 28.0));
    final topGap = full
        ? 0.0
        : isDesktop
            ? math.max(minTopGap, mq.size.height - size.maxHeight)
            : minTopGap;
    final radius = full
        ? BorderRadius.zero
        : BorderRadius.vertical(
            top: Radius.circular(isDesktop ? t.radiusSheet : t.radiusWindow),
          );
    final fill = widget.overWindow || full
        ? t.windowFill.withAlpha(255)
        : t.windowFill;
    final sideGap = isDesktop && !full ? 32.0 : 0.0;
    final maxWidth = isDesktop && !full ? size.maxWidth : double.infinity;
    final cardWidth = math.min(maxWidth, mq.size.width - 2 * sideGap);
    // Below the status bar of a phone.
    final inset = full ? mq.padding.top : 0.0;
    final corner = full
        ? (HarrborWindow.slimBar - HarrborWindow._button) / 2
        : isDesktop
            ? 18.0
            : 12.0;
    final home = widget.onTapOutside ?? widget.onClose;
    final buttons = [
      if (full)
        _CornerButton(
          key: const ValueKey('card_home'),
          label: 'Home',
          icon: Icons.home_rounded,
          onTap: home,
        ),
      if (widget.onToggleFull != null)
        _CornerButton(
          key: const ValueKey('card_full'),
          label: full ? 'Show in a window' : 'Fill the screen',
          icon: full
              ? Icons.close_fullscreen_rounded
              : Icons.open_in_full_rounded,
          onTap: widget.onToggleFull!,
        ),
      _CornerButton(
        label: 'Close',
        icon: Icons.close_rounded,
        onTap: widget.onClose,
      ),
    ];

    // The same parts in the same order in both forms, so switching between
    // them keeps the content as it is.
    final card = Container(
      constraints: BoxConstraints(maxWidth: maxWidth),
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          if (!full)
            const BoxShadow(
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
            if (widget.backdrop != null && !widget.overWindow && !full)
              Positioned(
                key: const ValueKey('card_backdrop'),
                left: (cardWidth - mq.size.width) / 2,
                top: -topGap,
                width: mq.size.width,
                height: mq.size.height,
                child: IgnorePointer(child: widget.backdrop),
              ),
            Positioned.fill(
              key: const ValueKey('card_fill'),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: fill,
                  borderRadius: radius,
                  border: full
                      ? null
                      : Border.all(color: t.windowBorder, width: 0.8),
                ),
              ),
            ),
            Positioned.fill(
              key: const ValueKey('card_content'),
              top: inset,
              child: Column(
                children: [
                  Expanded(
                    child: _WindowScope(
                      full: full,
                      inPlace: _inPlace,
                      buttons: buttons.length,
                      child: widget.child,
                    ),
                  ),
                  if (widget.footer != null)
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        12,
                        8,
                        12,
                        mq.padding.bottom + 12,
                      ),
                      child: widget.footer,
                    ),
                ],
              ),
            ),
            Positioned(
              key: const ValueKey('card_corner'),
              top: inset + corner,
              right: math.max(corner, 10),
              child: Row(
                spacing: HarrborWindow._buttonGap,
                children: buttons,
              ),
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
            onTap: home,
          ),
        ),
        Positioned.fill(
          top: topGap,
          left: sideGap,
          right: sideGap,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: t.motionNormal,
              curve: const Cubic(0.23, 1, 0.32, 1),
              onEnd: () {
                if (mounted && !_inPlace) setState(() => _inPlace = true);
              },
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

/// Marks its content as a page inside a window. [HarrborWindowHeader] then
/// shows a back arrow that calls [onBack].
class HarrborSubpage extends InheritedWidget {
  const HarrborSubpage({super.key, required this.onBack, required super.child});

  final VoidCallback onBack;

  static HarrborSubpage? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HarrborSubpage>();

  @override
  bool updateShouldNotify(HarrborSubpage oldWidget) => false;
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
    final page = HarrborSubpage.maybeOf(context);
    final heading = Text(
      title,
      style: TextStyle(
        color: t.textHeading,
        fontSize: page == null ? 36 : 26,
        fontWeight: FontWeight.w700,
        letterSpacing: page == null ? -1.0 : -0.6,
        height: 1.0,
      ),
    );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (page == null)
          heading
        else
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              HarrborIconButton(
                key: const ValueKey('page_back'),
                icon: Icons.arrow_back_rounded,
                label: 'Back',
                variant: HarrborButtonVariant.secondary,
                onPressed: page.onBack,
              ),
              const SizedBox(width: 12),
              Flexible(child: heading),
            ],
          ),
        if (subtitle != null) ...[
          const SizedBox(height: 8),
          Text(subtitle!, style: TextStyle(color: t.textMuted, fontSize: 13)),
        ],
      ],
    );
    return Padding(
      padding: EdgeInsets.only(
        right: clearCloseButton ? HarrborWindow.cornerSpace(context) : 0,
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

class _CornerButton extends StatelessWidget {
  const _CornerButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return Tooltip(
      message: label,
      child: Material(
        color: t.dockButton,
        shape: CircleBorder(side: BorderSide(color: t.borderStrong, width: 0.8)),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.square(
            dimension: HarrborWindow._button,
            child: Icon(icon, color: Colors.white, size: 16),
          ),
        ),
      ),
    );
  }
}
