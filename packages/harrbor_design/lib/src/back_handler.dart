import 'package:material_ui/material_ui.dart';

/// Remembers what Back should close, newest first.
///
/// The phone's back button, the back arrow and Esc all ask this one list, so
/// they always agree: submenu, then window, then dial, then the app itself.
class HarrborBackStack {
  final List<bool Function()> _handlers = [];

  /// Lets the newest interested handler act. False when nobody did.
  bool handleBack() {
    for (final handler in _handlers.reversed.toList()) {
      if (handler()) return true;
    }
    return false;
  }
}

/// Makes a [HarrborBackStack] available below it.
class HarrborBackScope extends InheritedWidget {
  const HarrborBackScope({super.key, required this.stack, required super.child});

  final HarrborBackStack stack;

  static HarrborBackStack? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<HarrborBackScope>()?.stack;

  @override
  bool updateShouldNotify(HarrborBackScope oldWidget) => stack != oldWidget.stack;
}

/// Handles Back while on screen. [onBack] returns true when it used the press.
class HarrborBackHandler extends StatefulWidget {
  const HarrborBackHandler({super.key, required this.onBack, required this.child});

  final bool Function() onBack;
  final Widget child;

  @override
  State<HarrborBackHandler> createState() => _HarrborBackHandlerState();
}

class _HarrborBackHandlerState extends State<HarrborBackHandler> {
  HarrborBackStack? _stack;

  bool _handle() => widget.onBack();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = HarrborBackScope.maybeOf(context);
    if (next == _stack) return;
    _stack?._handlers.remove(_handle);
    _stack = next?.._handlers.add(_handle);
  }

  @override
  void dispose() {
    _stack?._handlers.remove(_handle);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
