import 'package:material_ui/material_ui.dart';

/// Glides to where the mouse wheel points instead of jumping there in steps.
///
/// Touch and touchpad scrolling is already continuous and is left alone.
class HarrborScrollController extends ScrollController {
  HarrborScrollController({super.initialScrollOffset});

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) =>
      _GlidingPosition(
        physics: physics,
        context: context,
        initialPixels: initialScrollOffset,
        oldPosition: oldPosition,
      );
}

class _GlidingPosition extends ScrollPositionWithSingleContext {
  _GlidingPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.oldPosition,
  });

  double? _target;

  @override
  void pointerScroll(double delta) {
    // Small amounts come from precision devices that are smooth by themselves.
    if (delta.abs() < 24) {
      _target = null;
      super.pointerScroll(delta);
      return;
    }
    final from = _target ?? pixels;
    final to = (from + delta).clamp(minScrollExtent, maxScrollExtent);
    if (to == pixels) return;
    _target = to;
    animateTo(
      to,
      duration: const Duration(milliseconds: 190),
      curve: Curves.easeOutCubic,
    ).whenComplete(() {
      if (_target == to) _target = null;
    });
  }
}

/// The one scrolling page: a list that builds its rows as they come into view
/// and glides on the mouse wheel. Every window's content scrolls in this.
class HarrborPage extends StatefulWidget {
  const HarrborPage({super.key, required this.children, this.padding});

  final List<Widget> children;
  final EdgeInsets? padding;

  @override
  State<HarrborPage> createState() => _HarrborPageState();
}

class _HarrborPageState extends State<HarrborPage> {
  final _controller = HarrborScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      controller: _controller,
      padding: widget.padding ?? EdgeInsets.zero,
      scrollCacheExtent: const ScrollCacheExtent.pixels(500),
      itemCount: widget.children.length,
      itemBuilder: (context, index) => widget.children[index],
    );
  }
}
