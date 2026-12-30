import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'place_reporter.dart';
import 'surfaces.dart';
import 'tokens.dart';

/// Selectable geometric brand marks mirroring Studio's opening-animation marks.
class HarrborBrandMark extends StatelessWidget {
  const HarrborBrandMark({
    super.key,
    this.markId = 'night',
    this.size = 48,
    this.color = Colors.white,
    this.progress = 1.0,
  });

  final String markId;
  final double size;
  final Color color;
  final double progress;

  static const List<(String id, String label)> options = [
    ('umbrella', 'Umbrella'),
    ('anchor', 'Anchor'),
    ('night', 'Night harbour'),
    ('lighthouse', 'Lighthouse'),
    ('beacon', 'Beacon'),
    ('compass', 'Compass'),
    ('wave', 'Wave'),
    ('sail', 'Sail'),
    ('monogram', 'Monogram H'),
  ];

  /// Paints the app icon for a logo: the mark on the Harrbor gradient. The
  /// Android and .exe icons come from tools/make_icons.py and look the same.
  static void paintAppIcon(Canvas canvas, Size size, String markId) {
    final s = size.width;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(s * 0.22)),
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF17304F), Color(0xFF117C84)],
        ).createShader(Offset.zero & size),
    );
    canvas
      ..save()
      ..translate(0, s * 0.22);
    _BrandMarkPainter(
      markId: markId,
      color: Colors.white,
      progress: 1,
      strokeWidth: s * 0.062,
    ).paint(canvas, Size(s, s * 0.56));
    canvas.restore();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size * 1.65,
      height: size,
      child: CustomPaint(
        painter: _BrandMarkPainter(
          markId: markId,
          color: color,
          progress: progress.clamp(0.0, 1.0),
        ),
      ),
    );
  }
}

class _BrandMarkPainter extends CustomPainter {
  const _BrandMarkPainter({
    required this.markId,
    required this.color,
    required this.progress,
    this.strokeWidth,
  });

  final String markId;
  final Color color;
  final double progress;
  final double? strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final strokeW = strokeWidth ?? math.max(1.6, size.height * 0.11);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeW
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final path = Path();
    final w = size.width;
    final h = size.height;
    final cx = w / 2;

    switch (markId) {
      case 'anchor':
        path.addOval(Rect.fromCircle(center: Offset(cx, h * 0.22), radius: h * 0.11));
        path.moveTo(cx, h * 0.33);
        path.lineTo(cx, h * 0.86);
        path.moveTo(cx - h * 0.22, h * 0.45);
        path.lineTo(cx + h * 0.22, h * 0.45);
        path.moveTo(cx - h * 0.34, h * 0.65);
        path.quadraticBezierTo(cx - h * 0.30, h * 0.90, cx, h * 0.86);
        path.quadraticBezierTo(cx + h * 0.30, h * 0.90, cx + h * 0.34, h * 0.65);
        break;
      case 'lighthouse':
        path.moveTo(cx - h * 0.22, h * 0.88);
        path.lineTo(cx - h * 0.11, h * 0.34);
        path.lineTo(cx + h * 0.11, h * 0.34);
        path.lineTo(cx + h * 0.22, h * 0.88);
        path.close();
        path.moveTo(cx - h * 0.14, h * 0.20);
        path.lineTo(cx, h * 0.10);
        path.lineTo(cx + h * 0.14, h * 0.20);
        path.moveTo(cx - h * 0.38, h * 0.24);
        path.lineTo(cx - h * 0.22, h * 0.26);
        path.moveTo(cx + h * 0.22, h * 0.26);
        path.lineTo(cx + h * 0.38, h * 0.24);
        break;
      case 'beacon':
        path.addOval(Rect.fromCircle(center: Offset(cx, h * 0.50), radius: h * 0.12));
        path.addArc(
          Rect.fromCircle(center: Offset(cx, h * 0.50), radius: h * 0.30),
          math.pi * 0.72,
          math.pi * 0.56,
        );
        path.addArc(
          Rect.fromCircle(center: Offset(cx, h * 0.50), radius: h * 0.30),
          -math.pi * 0.28,
          math.pi * 0.56,
        );
        break;
      case 'compass':
        path.addOval(Rect.fromCircle(center: Offset(cx, h * 0.50), radius: h * 0.38));
        path.moveTo(cx, h * 0.22);
        path.lineTo(cx + h * 0.11, h * 0.50);
        path.lineTo(cx, h * 0.78);
        path.lineTo(cx - h * 0.11, h * 0.50);
        path.close();
        break;
      case 'wave':
        path.moveTo(cx - h * 0.55, h * 0.60);
        path.cubicTo(
          cx - h * 0.30,
          h * 0.22,
          cx - h * 0.05,
          h * 0.85,
          cx + h * 0.20,
          h * 0.45,
        );
        path.quadraticBezierTo(cx + h * 0.38, h * 0.22, cx + h * 0.55, h * 0.50);
        break;
      case 'sail':
        path.moveTo(cx - h * 0.04, h * 0.14);
        path.lineTo(cx - h * 0.04, h * 0.74);
        path.moveTo(cx - h * 0.04, h * 0.16);
        path.quadraticBezierTo(cx + h * 0.32, h * 0.42, cx + h * 0.28, h * 0.68);
        path.lineTo(cx - h * 0.04, h * 0.68);
        path.moveTo(cx - h * 0.36, h * 0.78);
        path.quadraticBezierTo(cx, h * 0.94, cx + h * 0.38, h * 0.78);
        break;
      case 'monogram':
        path.moveTo(cx - h * 0.26, h * 0.16);
        path.lineTo(cx - h * 0.26, h * 0.84);
        path.moveTo(cx + h * 0.26, h * 0.16);
        path.lineTo(cx + h * 0.26, h * 0.84);
        path.moveTo(cx - h * 0.26, h * 0.50);
        path.lineTo(cx + h * 0.26, h * 0.50);
        break;
      case 'night':
        path.addArc(
          Rect.fromCircle(center: Offset(cx, h * 0.66), radius: h * 0.44),
          math.pi,
          math.pi,
        );
        path.moveTo(cx - h * 0.46, h * 0.72);
        path.quadraticBezierTo(cx, h * 0.56, cx + h * 0.46, h * 0.72);
        path.moveTo(cx - h * 0.24, h * 0.86);
        path.lineTo(cx + h * 0.24, h * 0.86);
        break;
      case 'umbrella':
      default:
        // Signature Umbrel scalloped dome arc.
        final left = cx - h * 0.62;
        final right = cx + h * 0.62;
        final baseY = h * 0.80;
        final topY = h * 0.14;
        path.moveTo(left, baseY);
        path.quadraticBezierTo(cx, topY - h * 0.30, right, baseY);
        path.quadraticBezierTo(cx + h * 0.38, h * 0.66, cx + h * 0.20, baseY);
        path.quadraticBezierTo(cx, h * 0.66, cx - h * 0.20, baseY);
        path.quadraticBezierTo(cx - h * 0.38, h * 0.66, left, baseY);
        break;
    }

    if (progress >= 0.999) {
      canvas.drawPath(path, paint);
    } else {
      for (final metric in path.computeMetrics()) {
        final extract = metric.extractPath(0, metric.length * progress);
        canvas.drawPath(extract, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BrandMarkPainter oldDelegate) {
    return oldDelegate.markId != markId ||
        oldDelegate.color != color ||
        oldDelegate.progress != progress;
  }
}

/// A [HarrborCard] holding a list of rows with thin dividers between them.
class HarrborGroupedCard extends StatelessWidget {
  const HarrborGroupedCard({
    super.key,
    required this.children,
  });

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return HarrborCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(height: 0.5, thickness: 0.5, color: t.borderSubtle),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// Outlined 30x30 Settings row icon tile matching umbrelOS.
class HarrborIconTile extends StatelessWidget {
  const HarrborIconTile({
    super.key,
    required this.icon,
    this.highlighted = false,
  });

  final IconData icon;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: highlighted ? t.accent.withAlpha(45) : const Color(0x08FFFFFF),
        borderRadius: BorderRadius.circular(t.radiusIconTile),
        border: Border.all(
          color: highlighted ? t.brandLightest : t.iconTileBorder,
          width: 0.9,
        ),
      ),
      child: Icon(
        icon,
        size: 15,
        color: highlighted ? t.brandLightest : Colors.white,
      ),
    );
  }
}

/// Chip representing one open module inside [HarrborOpenModulesBar].
class HarrborOpenModuleChip {
  const HarrborOpenModuleChip({
    required this.id,
    required this.label,
    required this.icon,
    required this.isActive,
  });

  final String id;
  final String label;
  final IconData icon;
  final bool isActive;
}

/// Floating bottom capsule switching between Home and up to 3 open modules.
class HarrborOpenModulesBar extends StatelessWidget {
  const HarrborOpenModulesBar({
    super.key,
    required this.chips,
    required this.onHome,
    required this.onSelect,
    required this.onClose,
  });

  final List<HarrborOpenModuleChip> chips;
  final VoidCallback onHome;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onClose;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final isDesktop =
        MediaQuery.of(context).size.width >= HarrborTheme.desktopBreakpoint;
    final chipMaxW = isDesktop ? 180.0 : 140.0;

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xE00C0C10),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0x1FFFFFFF), width: 0.8),
        boxShadow: const [
          BoxShadow(
            color: Color(0x8F000000),
            blurRadius: 24,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
            message: 'Home',
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onHome,
              child: const SizedBox(
                width: 40,
                height: 40,
                child: Icon(Icons.home_rounded, color: Colors.white, size: 20),
              ),
            ),
          ),
          for (final chip in chips) ...[
            const SizedBox(width: 4),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: chipMaxW),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => onSelect(chip.id),
                child: Container(
                  height: 40,
                  padding: const EdgeInsets.only(left: 10, right: 4),
                  decoration: BoxDecoration(
                    color: chip.isActive
                        ? t.accent.withAlpha(210)
                        : const Color(0x14FFFFFF),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(chip.icon, color: Colors.white, size: 17),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          chip.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w500,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      InkWell(
                        customBorder: const CircleBorder(),
                        onTap: () => onClose(chip.id),
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: Icon(
                            Icons.close,
                            color: Color(0xCCFFFFFF),
                            size: 14,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Toast entry rendered inside [HarrborNotificationDeck].
@immutable
class HarrborToastMessage {
  const HarrborToastMessage({
    required this.id,
    required this.title,
    required this.message,
    this.icon = Icons.notifications_outlined,
    this.actionLabel,
    this.onAction,
  });

  final String id;
  final String title;
  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;
}

/// Stacked non-overlapping toast notification controller.
class HarrborNotificationController extends ChangeNotifier {
  final List<HarrborToastMessage> _toasts = [];
  final Map<String, Timer> _timers = {};
  int _seq = 0;

  List<HarrborToastMessage> get toasts => List.unmodifiable(_toasts);

  /// While true the deck stays hidden (used during the opening animation).
  bool get suspended => _suspended;
  bool _suspended = false;
  set suspended(bool value) {
    if (_suspended == value) return;
    _suspended = value;
    // Only toasts already waiting need a repaint.
    if (_toasts.isNotEmpty) notifyListeners();
  }

  /// Returns its id, for [dismiss]. With [autoDismiss] zero it stays.
  String show({
    required String title,
    required String message,
    IconData icon = Icons.notifications_outlined,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? autoDismiss,
  }) {
    // Toasts with an action (such as Undo) stay up longer so there is time to use it.
    autoDismiss ??= Duration(seconds: actionLabel == null ? 6 : 10);
    final id = 'toast_${++_seq}';
    _toasts.insert(
      0,
      HarrborToastMessage(
        id: id,
        title: title,
        message: message,
        icon: icon,
        actionLabel: actionLabel,
        onAction: onAction,
      ),
    );
    if (_toasts.length > 5) {
      final removed = _toasts.removeLast();
      _timers.remove(removed.id)?.cancel();
    }
    notifyListeners();
    if (autoDismiss > Duration.zero) {
      _timers[id] = Timer(autoDismiss, () => dismiss(id));
    }
    return id;
  }

  void dismiss(String id) {
    _timers.remove(id)?.cancel();
    final before = _toasts.length;
    _toasts.removeWhere((t) => t.id == id);
    if (_toasts.length != before) {
      notifyListeners();
    }
  }

  void clear() {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    if (_toasts.isEmpty) return;
    _toasts.clear();
    notifyListeners();
  }

  @override
  void dispose() {
    for (final timer in _timers.values) {
      timer.cancel();
    }
    _timers.clear();
    super.dispose();
  }
}

/// Draws the toast deck above [child], including any page, viewer or dialog
/// [child] opens. Use it in `MaterialApp.builder`, around the navigator.
class HarrborToastHost extends StatelessWidget {
  const HarrborToastHost({
    super.key,
    required this.controller,
    required this.child,
    this.onPlace,
  });

  final HarrborNotificationController controller;
  final Widget child;

  /// See [HarrborNotificationDeck.onPlace].
  final ValueChanged<Rect?>? onPlace;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(child: child),
        // Taps outside a toast fall through to the app below.
        Positioned.fill(
          child: Material(
            type: MaterialType.transparency,
            child: Stack(
              children: [
                HarrborNotificationDeck(controller: controller, onPlace: onPlace),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Non-overlapping toast deck anchored top-right on desktop / top-center on phone.
class HarrborNotificationDeck extends StatefulWidget {
  const HarrborNotificationDeck({
    super.key,
    required this.controller,
    this.onPlace,
  });

  final HarrborNotificationController controller;

  /// Where the messages are, for parts of the screen Harrbor does not draw.
  final ValueChanged<Rect?>? onPlace;

  static double _top(BuildContext context) {
    final mq = MediaQuery.of(context);
    final wide = mq.size.width >= HarrborTheme.desktopBreakpoint;
    return mq.padding.top + (wide ? 24 : 12);
  }

  @override
  State<HarrborNotificationDeck> createState() =>
      _HarrborNotificationDeckState();
}

class _HarrborNotificationDeckState extends State<HarrborNotificationDeck> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final mq = MediaQuery.of(context);
    final isDesktop = mq.size.width >= HarrborTheme.desktopBreakpoint;
    final width = isDesktop ? 356.0 : (mq.size.width - 32).clamp(240.0, 420.0);

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final items = widget.controller.toasts;
        if (items.isEmpty || widget.controller.suspended) {
          return const SizedBox.shrink();
        }

        final visible = _expanded ? items : items.take(3).toList();
        return Positioned(
          top: HarrborNotificationDeck._top(context),
          right: isDesktop ? 32 : null,
          left: isDesktop ? null : (mq.size.width - width) / 2,
          width: width,
          child: HarrborPlaceReporter(
            onPlace: widget.onPlace,
            child: MouseRegion(
            onEnter: (_) => setState(() => _expanded = true),
            onExit: (_) => setState(() => _expanded = false),
            child: _expanded
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < visible.length; i++) ...[
                        if (i > 0) const SizedBox(height: 8),
                        _PushAway(
                          key: ValueKey(visible[i].id),
                          id: visible[i].id,
                          onDismiss: () => widget.controller.dismiss(visible[i].id),
                          child: _ToastCard(
                            toast: visible[i],
                            tokens: t,
                            onDismiss: () =>
                                widget.controller.dismiss(visible[i].id),
                          ),
                        ),
                      ],
                    ],
                  )
                : SizedBox(
                    height: 76.0 + (math.max(0, visible.length - 1) * 10.0),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        for (var i = visible.length - 1; i >= 0; i--)
                          Positioned(
                            key: ValueKey(visible[i].id),
                            top: i * 10.0,
                            left: 0,
                            right: 0,
                            child: _PushAway(
                              id: visible[i].id,
                              onDismiss: () => widget.controller.dismiss(visible[i].id),
                              child: Transform.scale(
                              scale: 1.0 - (i * 0.04),
                              alignment: Alignment.topCenter,
                              child: Opacity(
                                opacity: i == 0 ? 1.0 : (0.55 - (i * 0.15)).clamp(0.25, 1.0),
                                child: _ToastCard(
                                  toast: visible[i],
                                  tokens: t,
                                  showContent: i == 0,
                                  countBadge:
                                      i == 0 && items.length > 1 ? items.length : null,
                                  onTap: items.length > 1
                                      ? () => setState(() => _expanded = true)
                                      : null,
                                  onDismiss: () =>
                                      widget.controller.dismiss(visible[i].id),
                                ),
                              ),
                            ),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
          ),
        );
      },
    );
  }
}

/// Lets a finger or the mouse push a toast away: to either side, or up.
class _PushAway extends StatelessWidget {
  const _PushAway({super.key, required this.id, required this.onDismiss, required this.child});

  final String id;
  final VoidCallback onDismiss;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Widget towards(DismissDirection direction, Widget child) => Dismissible(
          key: ValueKey('$id ${direction.name}'),
          direction: direction,
          resizeDuration: null,
          dismissThresholds: const {
            DismissDirection.startToEnd: 0.25,
            DismissDirection.endToStart: 0.25,
            DismissDirection.up: 0.3,
          },
          onDismissed: (_) => onDismiss(),
          child: child,
        );
    return towards(
      DismissDirection.horizontal,
      towards(DismissDirection.up, child),
    );
  }
}

class _ToastCard extends StatelessWidget {
  const _ToastCard({
    required this.toast,
    required this.tokens,
    required this.onDismiss,
    this.showContent = true,
    this.countBadge,
    this.onTap,
  });

  final HarrborToastMessage toast;
  final HarrborThemeTokens tokens;
  final VoidCallback onDismiss;
  final bool showContent;
  final int? countBadge;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 66),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xEB0E0F14),
          borderRadius: BorderRadius.circular(tokens.radiusToast),
          border: Border.all(color: const Color(0x24FFFFFF), width: 0.8),
          boxShadow: const [
            BoxShadow(
              color: Color(0x99000000),
              blurRadius: 24,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: showContent
            ? Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: tokens.buttonFill,
                      borderRadius: BorderRadius.circular(11),
                      border: Border.all(
                        color: const Color(0x26FFFFFF),
                        width: 0.8,
                      ),
                    ),
                    child: Icon(toast.icon, color: Colors.white, size: 18),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                toast.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.2,
                                ),
                              ),
                            ),
                            if (countBadge != null) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: tokens.accent,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  '$countBadge',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          toast.message,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: tokens.textLabel,
                            fontSize: 12,
                            letterSpacing: -0.15,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (toast.actionLabel != null && toast.onAction != null)
                    TextButton(
                      style: TextButton.styleFrom(
                        backgroundColor: tokens.buttonFill,
                        foregroundColor: Colors.white,
                        shape: const StadiumBorder(),
                        minimumSize: const Size(0, 30),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                      ),
                      onPressed: () {
                        toast.onAction?.call();
                        onDismiss();
                      },
                      child: Text(
                        toast.actionLabel!,
                        style: const TextStyle(fontSize: 12),
                      ),
                    )
                  else
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      onPressed: onDismiss,
                      icon: Icon(
                        Icons.close,
                        size: 16,
                        color: tokens.textLabel,
                      ),
                    ),
                ],
              )
            : const SizedBox(height: 44),
      ),
    );
  }
}
