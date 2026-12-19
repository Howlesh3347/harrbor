import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Instant local boot animation that reveals the Harrbor emblem and dismisses cleanly.
class HarrborBootOverlay extends StatefulWidget {
  const HarrborBootOverlay({
    super.key,
    required this.onCompleted,
    this.duration = const Duration(milliseconds: 650),
    this.label = 'Harrbor',
  });

  final VoidCallback onCompleted;
  final Duration duration;
  final String label;

  @override
  State<HarrborBootOverlay> createState() => _HarrborBootOverlayState();
}

class _HarrborBootOverlayState extends State<HarrborBootOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _notified = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _finish();
        }
      })
      ..forward();
  }

  void _finish() {
    if (_notified) return;
    _notified = true;
    widget.onCompleted();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _finish,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final v = _controller.value;
          final emblemIn = Curves.easeOutCubic.transform(
            (v / 0.45).clamp(0.0, 1.0),
          );
          final fadeOut = Curves.easeInOut.transform(
            ((v - 0.65) / 0.35).clamp(0.0, 1.0),
          );
          final overlayOpacity = (1.0 - fadeOut).clamp(0.0, 1.0);
          final scale = 0.88 + (0.12 * emblemIn);

          return Opacity(
            opacity: overlayOpacity,
            child: ColoredBox(
              color: t.canvas,
              child: Center(
                child: Opacity(
                  opacity: emblemIn,
                  child: Transform.scale(
                    scale: scale,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: t.surface,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: t.accentFrameBorder,
                              width: 1.5,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x88000000),
                                blurRadius: 28,
                                offset: Offset(0, 10),
                              ),
                            ],
                          ),
                          child: Icon(Icons.anchor, color: t.accent, size: 34),
                        ),
                        SizedBox(height: t.spaceMd),
                        Text(
                          widget.label,
                          style: TextStyle(
                            color: t.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
