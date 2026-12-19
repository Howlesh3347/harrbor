import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Displays text cleanly and plays an underline-drop swap when [text] changes.
class HarrborUnderlineMorphText extends StatefulWidget {
  const HarrborUnderlineMorphText({
    super.key,
    required this.text,
    this.style,
    this.underlineColor,
    this.duration = const Duration(milliseconds: 700),
  });

  final String text;
  final TextStyle? style;
  final Color? underlineColor;
  final Duration duration;

  @override
  State<HarrborUnderlineMorphText> createState() =>
      _HarrborUnderlineMorphTextState();
}

class _HarrborUnderlineMorphTextState extends State<HarrborUnderlineMorphText>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  String? _outgoingText;
  late String _currentText;

  @override
  void initState() {
    super.initState();
    _currentText = widget.text;
    _controller = AnimationController(vsync: this, duration: widget.duration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _outgoingText = null);
        }
      });
  }

  @override
  void didUpdateWidget(covariant HarrborUnderlineMorphText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (widget.text != _currentText) {
      _outgoingText = _currentText;
      _currentText = widget.text;
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final lineColor = widget.underlineColor ?? t.accent;
    final baseStyle = widget.style ??
        TextStyle(
          color: t.textPrimary,
          fontSize: 32,
          fontWeight: FontWeight.w700,
        );

    if (_outgoingText == null) {
      return Text(_currentText, style: baseStyle);
    }

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final progress = _controller.value;

        // 0.00 - 0.25: underline expands
        // 0.20 - 0.55: outgoing slides down into underline
        // 0.45 - 0.80: incoming rises out of underline
        // 0.75 - 1.00: underline retracts
        final lineIn = Curves.easeOutCubic.transform(
          (progress / 0.25).clamp(0.0, 1.0),
        );
        final lineOut = Curves.easeInCubic.transform(
          ((progress - 0.75) / 0.25).clamp(0.0, 1.0),
        );
        final lineFactor = (lineIn * (1.0 - lineOut)).clamp(0.0, 1.0);

        final oldSlide = Curves.easeInCubic.transform(
          ((progress - 0.20) / 0.35).clamp(0.0, 1.0),
        );
        final newSlide = Curves.easeOutCubic.transform(
          ((progress - 0.45) / 0.35).clamp(0.0, 1.0),
        );

        return Stack(
          alignment: Alignment.bottomLeft,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 5),
              child: ClipRect(
                child: Stack(
                  alignment: Alignment.bottomLeft,
                  children: [
                    Opacity(
                      opacity: (1.0 - oldSlide).clamp(0.0, 1.0),
                      child: FractionalTranslation(
                        translation: Offset(0, oldSlide * 1.15),
                        child: Text(_outgoingText!, style: baseStyle),
                      ),
                    ),
                    Opacity(
                      opacity: newSlide.clamp(0.0, 1.0),
                      child: FractionalTranslation(
                        translation: Offset(0, (1.0 - newSlide) * 1.15),
                        child: Text(_currentText, style: baseStyle),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Align(
                alignment: Alignment.centerLeft,
                child: FractionallySizedBox(
                  widthFactor: lineFactor,
                  child: Container(
                    height: 2.5,
                    decoration: BoxDecoration(
                      color: lineColor,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
