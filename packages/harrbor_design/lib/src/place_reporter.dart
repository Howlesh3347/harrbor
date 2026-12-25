import 'package:material_ui/material_ui.dart';

/// Tells where its child is on screen each time it is built, and null once it
/// is gone. For parts that something outside Flutter has to make room for.
class HarrborPlaceReporter extends StatefulWidget {
  const HarrborPlaceReporter({
    super.key,
    required this.onPlace,
    required this.child,
  });

  final ValueChanged<Rect?>? onPlace;
  final Widget child;

  @override
  State<HarrborPlaceReporter> createState() => _HarrborPlaceReporterState();
}

class _HarrborPlaceReporterState extends State<HarrborPlaceReporter> {
  void _report(Duration _) {
    final box = mounted ? context.findRenderObject() : null;
    if (box is RenderBox && box.hasSize && box.attached) {
      widget.onPlace?.call(box.localToGlobal(Offset.zero) & box.size);
    }
  }

  @override
  void dispose() {
    widget.onPlace?.call(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Follows the size of the screen as well.
    MediaQuery.sizeOf(context);
    if (widget.onPlace != null) {
      WidgetsBinding.instance.addPostFrameCallback(_report);
    }
    return widget.child;
  }
}
