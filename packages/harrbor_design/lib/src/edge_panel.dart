import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'back_handler.dart';
import 'half_dial.dart';
import 'place_reporter.dart';
import 'tokens.dart';

/// Which edge the tab sits on, and how far down (0 top, 1 bottom).
@immutable
class HarrborEdgePlace {
  const HarrborEdgePlace({this.left = false, this.at = 0.4});

  /// Reads what [toString] wrote. Anything else is the usual place.
  factory HarrborEdgePlace.parse(String text) {
    final parts = text.split(':');
    final at = parts.length == 2 ? double.tryParse(parts[1]) : null;
    if (at == null || !at.isFinite) return const HarrborEdgePlace();
    return HarrborEdgePlace(left: parts[0] == 'left', at: at.clamp(0.0, 1.0));
  }

  final bool left;
  final double at;

  @override
  String toString() => '${left ? 'left' : 'right'}:${at.toStringAsFixed(3)}';
}

/// An app in the panel.
class HarrborEdgeApp {
  const HarrborEdgeApp({
    required this.id,
    required this.label,
    required this.icon,
    this.image,
    this.color,
    this.isOpen = false,
    this.isActive = false,
  });

  final String id;
  final String label;
  final IconData icon;
  final ImageProvider? image;
  final Color? color;
  final bool isOpen;
  final bool isActive;
}

/// Something to do with the app on screen.
class HarrborEdgeAction {
  const HarrborEdgeAction({
    required this.id,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String id;
  final String label;
  final IconData icon;

  /// Null shows it greyed out.
  final VoidCallback? onTap;
}

/// The controls of an app that fills the screen: a small tab on the edge that
/// can be dragged anywhere along either side. Tapped, it opens a slim panel
/// with Home, your apps and what can be done with the current one.
class HarrborEdgePanel extends StatefulWidget {
  const HarrborEdgePanel({
    super.key,
    required this.place,
    required this.onMoved,
    required this.apps,
    required this.actions,
    required this.onHome,
    required this.onSelect,
    required this.onCloseApp,
    this.busy = false,
    this.onShape,
    this.onTabPlace,
  });

  final HarrborEdgePlace place;
  final ValueChanged<HarrborEdgePlace> onMoved;
  final List<HarrborEdgeApp> apps;
  final List<HarrborEdgeAction> actions;
  final VoidCallback onHome;
  final ValueChanged<String> onSelect;
  final ValueChanged<String> onCloseApp;

  /// Shows on the tab that the app is loading.
  final bool busy;

  /// Set where the system draws the app over Harrbor and has to leave a hole.
  /// The panel is solid then, as nothing can be seen through it.
  final ValueChanged<RRect?>? onShape;

  /// Where the tab can be touched, and null while it is not there.
  final ValueChanged<Rect?>? onTabPlace;

  static const double tabWidth = 14;
  static const double tabHeight = 76;

  /// A finger needs more than the tab itself.
  static const double tabTouch = 30;
  static const double width = 104;

  @override
  State<HarrborEdgePanel> createState() => _HarrborEdgePanelState();
}

class _HarrborEdgePanelState extends State<HarrborEdgePanel> {
  bool _open = false;
  bool _hovered = false;
  HarrborEdgePlace? _dragged;
  Timer? _leaving;

  HarrborEdgePlace get _place => _dragged ?? widget.place;
  bool get _solid => widget.onShape != null;

  @override
  void dispose() {
    _leaving?.cancel();
    widget.onShape?.call(null);
    super.dispose();
  }

  void _set(bool open) {
    _leaving?.cancel();
    if (mounted && _open != open) setState(() => _open = open);
  }

  void _then(VoidCallback action) {
    _set(false);
    action();
  }

  void _shape(Rect? place, {required bool tab}) {
    final report = widget.onShape;
    if (report == null || place == null) return;
    if (!tab) {
      report(RRect.fromRectAndRadius(place, const Radius.circular(20)));
      return;
    }
    // Reaches past the edge, so only the inner corners are round.
    const radius = 8.0;
    final left = _place.left;
    report(RRect.fromLTRBR(
      left ? place.left - radius : place.left,
      place.top,
      left ? place.right : place.right + radius,
      place.bottom,
      const Radius.circular(radius),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final safe = MediaQuery.paddingOf(context);
    return Positioned.fill(
      child: LayoutBuilder(
        builder: (context, box) {
          final top = safe.top + 10;
          final bottom = box.maxHeight - safe.bottom - 10;
          return Stack(
            children: [
              if (_open) ...[
                Positioned.fill(
                  child: GestureDetector(
                    key: const ValueKey('edge_outside'),
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _set(false),
                  ),
                ),
                Positioned(
                  top: top,
                  height: math.max(0, bottom - top),
                  left: _place.left ? 8 : null,
                  right: _place.left ? null : 8,
                  width: HarrborEdgePanel.width,
                  child: Align(
                    alignment: Alignment(0, _place.at * 2 - 1),
                    child: _panel(context),
                  ),
                ),
              ] else
                _tab(context, box.biggest, top, bottom),
            ],
          );
        },
      ),
    );
  }

  Widget _tab(BuildContext context, Size screen, double top, double bottom) {
    final t = HarrborTheme.tokensOf(context);
    final left = _place.left;
    final room = math.max(1.0, bottom - top - HarrborEdgePanel.tabHeight);
    final touch = _solid ? HarrborEdgePanel.tabWidth : HarrborEdgePanel.tabTouch;
    final strong = _hovered || _dragged != null;
    final fill = t.windowFill.withAlpha(_solid ? 255 : (strong ? 235 : 150));

    void move(Offset at) => setState(() {
          _dragged = HarrborEdgePlace(
            left: at.dx < screen.width / 2,
            at: ((at.dy - top - HarrborEdgePanel.tabHeight / 2) / room)
                .clamp(0.0, 1.0),
          );
        });

    void drop() {
      final to = _dragged;
      if (to == null) return;
      widget.onMoved(to);
      setState(() => _dragged = null);
    }

    return Positioned(
      top: top + room * _place.at,
      left: left ? 0 : null,
      right: left ? null : 0,
      width: touch,
      height: HarrborEdgePanel.tabHeight,
      child: Semantics(
        button: true,
        label: 'Home and apps',
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: HarrborPlaceReporter(
            onPlace: widget.onTabPlace,
            child: GestureDetector(
            key: const ValueKey('edge_tab'),
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onTap: () => _set(true),
            onPanUpdate: (d) => move(d.globalPosition),
            onPanEnd: (_) => drop(),
            onPanCancel: drop,
            child: Align(
              alignment: left ? Alignment.centerLeft : Alignment.centerRight,
              child: HarrborPlaceReporter(
                onPlace: _solid ? (r) => _shape(r, tab: true) : null,
                child: AnimatedContainer(
                  duration: t.motionFast,
                  width: HarrborEdgePanel.tabWidth,
                  height: HarrborEdgePanel.tabHeight,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: fill,
                    borderRadius: BorderRadius.horizontal(
                      left: Radius.circular(left ? 0 : 8),
                      right: Radius.circular(left ? 8 : 0),
                    ),
                    border: _solid ? null : Border.all(color: t.glassBorder, width: 0.8),
                  ),
                  child: AnimatedContainer(
                    key: const ValueKey('edge_grip'),
                    duration: t.motionFast,
                    width: 3,
                    height: strong ? 36 : 28,
                    decoration: BoxDecoration(
                      color: widget.busy
                          ? t.accent
                          : t.textPrimary.withAlpha(strong ? 230 : 130),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),
          ),
          ),
        ),
      ),
    );
  }

  Widget _panel(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return HarrborBackHandler(
      onBack: () {
        _set(false);
        return true;
      },
      child: MouseRegion(
        onEnter: (_) => _leaving?.cancel(),
        // The app takes the mouse outside, so a click there cannot close it.
        onExit: (_) {
          _leaving?.cancel();
          _leaving = Timer(
            const Duration(milliseconds: 700),
            () => _set(false),
          );
        },
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: t.motionFast,
          curve: Curves.easeOutCubic,
          builder: (_, v, child) => Transform.translate(
            offset: Offset(_solid ? 0 : (1 - v) * (_place.left ? -24 : 24), 0),
            child: Opacity(opacity: v, child: child),
          ),
          child: HarrborPlaceReporter(
            onPlace: _solid ? (r) => _shape(r, tab: false) : null,
            child: Material(
              key: const ValueKey('edge_panel'),
              color: t.windowFill.withAlpha(_solid ? 255 : 240),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
                side: BorderSide(color: t.windowBorder, width: 0.8),
              ),
              clipBehavior: Clip.antiAlias,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 8),
                  _EdgeButton(
                    id: 'home',
                    label: 'Home',
                    icon: Icons.home_rounded,
                    onTap: () => _then(widget.onHome),
                  ),
                  _line(t),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        children: [
                          for (final app in widget.apps) _app(t, app),
                        ],
                      ),
                    ),
                  ),
                  _line(t),
                  Wrap(
                    children: [
                      for (final a in widget.actions)
                        _EdgeButton(
                          id: a.id,
                          label: a.label,
                          icon: a.icon,
                          onTap: a.onTap == null ? null : () => _then(a.onTap!),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _line(HarrborThemeTokens t) => Container(
        height: 0.8,
        margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        color: t.windowBorder,
      );

  Widget _app(HarrborThemeTokens t, HarrborEdgeApp app) {
    return Semantics(
      button: true,
      selected: app.isActive,
      label: app.label,
      child: InkWell(
        key: ValueKey('edge_app_${app.id}'),
        onTap: () => app.isActive ? _set(false) : _then(() => widget.onSelect(app.id)),
        child: SizedBox(
          width: HarrborEdgePanel.width,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              children: [
                SizedBox(
                  width: 62,
                  height: 46,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Center(
                        child: HarrborAppIcon(
                          icon: app.icon,
                          size: 44,
                          color: app.color,
                          image: app.image,
                          highlighted: app.isActive,
                        ),
                      ),
                      if (app.isOpen)
                        Positioned(
                          top: -4,
                          right: -2,
                          child: InkResponse(
                            key: ValueKey('edge_close_${app.id}'),
                            radius: 14,
                            onTap: () => _then(() => widget.onCloseApp(app.id)),
                            child: Container(
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                color: t.windowFill.withAlpha(255),
                                shape: BoxShape.circle,
                                border: Border.all(color: t.borderStrong, width: 0.8),
                              ),
                              child: Icon(
                                Icons.close_rounded,
                                size: 13,
                                color: t.textPrimary,
                                semanticLabel: 'Close ${app.label}',
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    app.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: app.isActive ? t.textPrimary : t.textSecondary,
                      fontSize: 11,
                      fontWeight: app.isOpen ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A symbol with its name below, half as wide as the panel.
class _EdgeButton extends StatelessWidget {
  const _EdgeButton({
    required this.id,
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String id;
  final String label;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final color = t.textPrimary.withAlpha(onTap == null ? 90 : 255);
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('edge_$id'),
        onTap: onTap,
        child: SizedBox(
          width: HarrborEdgePanel.width / 2,
          height: 50,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: color.withAlpha(onTap == null ? 90 : 190), fontSize: 10.5),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
