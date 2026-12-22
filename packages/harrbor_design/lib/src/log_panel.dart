import 'package:material_ui/material_ui.dart';

import 'tokens.dart';

/// Typeface for logs, paths and codes: the system's own monospace font.
const TextStyle kHarrborMonoStyle = TextStyle(
  fontFamily: 'Consolas',
  fontFamilyFallback: ['Cascadia Mono', 'Roboto Mono', 'monospace', 'Inter'],
  fontSize: 12,
  height: 1.4,
);

/// The black box every log in Harrbor is shown in.
///
/// It ignores the scroll wheel until it is clicked, so scrolling a page never
/// gets caught by it. While it is active it has an accent border and scrolls;
/// clicking anywhere else lets go.
class HarrborLogPanel extends StatefulWidget {
  const HarrborLogPanel({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.maxHeight = 240,
    this.emptyMessage = 'Nothing logged yet.',
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final double maxHeight;
  final String emptyMessage;

  @override
  State<HarrborLogPanel> createState() => _HarrborLogPanelState();
}

class _HarrborLogPanelState extends State<HarrborLogPanel> {
  final ScrollController _scroll = ScrollController();
  bool _active = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _setActive(bool value) {
    if (_active != value) setState(() => _active = value);
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return TapRegion(
      onTapInside: (_) => _setActive(true),
      onTapOutside: (_) => _setActive(false),
      child: MouseRegion(
        cursor: _active ? MouseCursor.defer : SystemMouseCursors.click,
        child: Semantics(
          label: 'Log',
          hint: _active ? null : 'Click to scroll',
          child: AnimatedContainer(
            duration: t.motionFast,
            constraints: BoxConstraints(maxHeight: widget.maxHeight),
            decoration: BoxDecoration(
              color: t.logFill,
              borderRadius: BorderRadius.circular(t.radiusMd),
              border: Border.all(
                color: _active ? t.brandLightest : t.borderSubtle,
                width: 1.4,
              ),
            ),
            child: widget.itemCount == 0
                ? Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(
                      widget.emptyMessage,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: t.textMuted, fontSize: 12.5),
                    ),
                  )
                : Scrollbar(
                    controller: _scroll,
                    thumbVisibility: _active,
                    child: ListView.separated(
                      controller: _scroll,
                      primary: false,
                      shrinkWrap: true,
                      // Unclicked, the wheel and touch drags go to the page.
                      physics: _active
                          ? const ClampingScrollPhysics()
                          : const NeverScrollableScrollPhysics(),
                      padding: const EdgeInsets.all(14),
                      itemCount: widget.itemCount,
                      separatorBuilder: (_, __) => const SizedBox(height: 6),
                      itemBuilder: widget.itemBuilder,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}
