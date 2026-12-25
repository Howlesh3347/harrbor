import 'dart:async';

import 'package:flutter/services.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../services/page_holes.dart';

/// Stands in for the Windows title bar, which is gone. Nothing shows until the
/// mouse reaches the top edge; then a bar with the window buttons slides in,
/// and the window can be dragged by it.
class WindowFrame extends StatefulWidget {
  const WindowFrame({super.key, required this.child});

  final Widget child;

  static const double barHeight = 36;

  /// How close to the top edge the mouse has to be.
  static const double edge = 8;

  /// Handled in `windows/runner/flutter_window.cpp`.
  static const MethodChannel channel =
      MethodChannel('com.harrbor.harrbor_app/window');

  @override
  State<WindowFrame> createState() => _WindowFrameState();
}

class _WindowFrameState extends State<WindowFrame> {
  bool _shown = false;
  bool _maximised = true;
  Timer? _reveal;

  @override
  void initState() {
    super.initState();
    WindowFrame.channel.setMethodCallHandler((call) async {
      if (call.method == 'maximised' && mounted) {
        setState(() => _maximised = call.arguments == true);
      }
    });
    unawaited(_call('state'));
  }

  Future<void> _call(String action) async {
    try {
      final now = await WindowFrame.channel.invokeMethod<bool>(action);
      if (action == 'state' && now != null && mounted) {
        setState(() => _maximised = now);
      }
    } catch (_) {}
  }

  /// An app that fills the screen covers the top edge. It leaves a thin line
  /// there for the mouse to find, and room for the bar once it is out.
  void _hole() => PageHoles.set(
        'frame',
        RRect.fromLTRBR(
          0,
          0,
          MediaQuery.sizeOf(context).width,
          _shown ? WindowFrame.barHeight : 2,
          Radius.zero,
        ),
      );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _hole();
  }

  @override
  void dispose() {
    PageHoles.set('frame', null);
    _reveal?.cancel();
    super.dispose();
  }

  void _show() {
    // A short rest at the edge, so passing by does not flash the bar.
    _reveal ??= Timer(const Duration(milliseconds: 120), () {
      if (!mounted) return;
      setState(() => _shown = true);
      _hole();
    });
  }

  void _hide() {
    _reveal?.cancel();
    _reveal = null;
    if (!_shown) return;
    setState(() => _shown = false);
    _hole();
  }

  /// Moves the window. The buttons are beside it, not on it: waiting for a
  /// second click would slow them down.
  late final Widget _handle = GestureDetector(
    behavior: HitTestBehavior.opaque,
    onPanStart: (_) => _call('drag'),
    onDoubleTap: () => _call('maximise'),
    child: const SizedBox.expand(),
  );

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return Stack(
      children: [
        Positioned.fill(child: widget.child),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: _shown ? WindowFrame.barHeight : WindowFrame.edge,
          child: MouseRegion(
            key: const ValueKey('window_frame'),
            onEnter: (_) => _show(),
            onExit: (_) => _hide(),
            child: !_shown
                ? _handle
                : TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: t.motionFast,
                    builder: (_, v, bar) => Opacity(opacity: v, child: bar),
                    child: Material(
                      color: t.windowFill.withAlpha(240),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: _handle),
                          _FrameButton(
                            label: 'Minimise',
                            icon: Icons.remove_rounded,
                            onTap: () => _call('minimise'),
                          ),
                          _FrameButton(
                            label: _maximised ? 'Restore' : 'Maximise',
                            icon: _maximised
                                ? Icons.filter_none_rounded
                                : Icons.crop_square_rounded,
                            onTap: () => _call('maximise'),
                          ),
                          _FrameButton(
                            label: 'Close',
                            icon: Icons.close_rounded,
                            danger: true,
                            onTap: () => _call('close'),
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
        ),
        if (!_maximised)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 3,
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeUpDown,
              child: Listener(
                key: const ValueKey('window_resize_top'),
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) => _call('resizeTop'),
              ),
            ),
          ),
      ],
    );
  }
}

class _FrameButton extends StatelessWidget {
  const _FrameButton({
    required this.label,
    required this.icon,
    required this.onTap,
    this.danger = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('window_${label.toLowerCase()}'),
        hoverColor: danger ? t.statusError : t.buttonFill,
        onTap: onTap,
        child: SizedBox(width: 46, child: Icon(icon, size: 16, color: t.textHeading)),
      ),
    );
  }
}
