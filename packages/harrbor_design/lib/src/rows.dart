import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'controls.dart';
import 'tokens.dart';
import 'umbrel_primitives.dart';

/// The row used in every list of settings, files and dialogs.
///
/// The control on the right moves below the text when there is not enough room
/// beside it, so text never gets squeezed into a narrow column.
class HarrborSettingsRow extends StatelessWidget {
  const HarrborSettingsRow({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.highlighted = false,
    this.leading,
    this.badge,
    this.value,
    this.trailing,
    this.onTap,
    this.opensPage = false,
  });

  final String title;
  final String? subtitle;

  /// Outlined icon tile. Also gives the row its roomier Settings spacing.
  final IconData? icon;
  final bool highlighted;

  /// Used instead of [icon] for something other than an icon tile.
  final Widget? leading;
  final Widget? badge;

  /// Short current value shown before the arrow of a row that [opensPage].
  final String? value;
  final Widget? trailing;
  final VoidCallback? onTap;

  /// Shows an arrow: tapping the row opens a page.
  final bool opensPage;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final roomy = icon != null;
    final lead = icon != null
        ? HarrborIconTile(icon: icon!, highlighted: highlighted)
        : leading;

    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: t.spaceSm,
          runSpacing: t.spaceXs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              title,
              style: TextStyle(
                color: t.textTitle,
                fontSize: 14,
                fontWeight: FontWeight.w500,
                letterSpacing: -0.25,
              ),
            ),
            if (badge != null) badge!,
          ],
        ),
        if (subtitle != null)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              subtitle!,
              style: TextStyle(color: t.textMuted, fontSize: 12, height: 1.3),
            ),
          ),
      ],
    );

    final row = Padding(
      padding: roomy
          ? const EdgeInsets.symmetric(horizontal: 18, vertical: 14)
          : EdgeInsets.symmetric(horizontal: 18, vertical: t.spaceSm),
      child: Row(
        children: [
          if (lead != null) ...[lead, const SizedBox(width: 14)],
          Expanded(
            child: trailing == null
                ? text
                : HarrborTextAndControl(text: text, control: trailing!),
          ),
          if (value != null)
            Flexible(
              flex: 0,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 170),
                child: Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Text(
                    value!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: t.textLabel, fontSize: 13),
                  ),
                ),
              ),
            ),
          if (opensPage) ...[
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, size: 20, color: t.textLabel),
          ],
        ],
      ),
    );

    return onTap == null
        ? row
        : Semantics(button: true, child: InkWell(onTap: onTap, child: row));
  }
}

/// Tells a control that it sits in a row. On a phone a dropdown then shows its
/// value as plain text at the right edge, so every row of a list lines up.
class HarrborInRow extends InheritedWidget {
  const HarrborInRow({super.key, required super.child});

  static bool onPhone(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<HarrborInRow>() != null &&
      MediaQuery.sizeOf(context).width < 600;

  @override
  bool updateShouldNotify(HarrborInRow old) => false;
}

/// Lays [control] beside [text], or below it when the text would get less than
/// about 170 px.
class HarrborTextAndControl extends MultiChildRenderObjectWidget {
  HarrborTextAndControl({
    super.key,
    required Widget text,
    required Widget control,
  })  : _isDropdown = control is HarrborSelect,
        super(children: [text, HarrborInRow(child: control)]);

  /// A dropdown on a phone may shorten its value to stay beside the text.
  final bool _isDropdown;

  bool _shrinks(BuildContext context) =>
      _isDropdown && MediaQuery.sizeOf(context).width < 600;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTextAndControl(_shrinks(context));

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _RenderTextAndControl).shrinks = _shrinks(context);
}

class _TextAndControlData extends ContainerBoxParentData<RenderBox> {}

class _RenderTextAndControl extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _TextAndControlData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _TextAndControlData> {
  _RenderTextAndControl(this._shrinksNow);

  bool _shrinksNow;
  set shrinks(bool value) {
    if (value == _shrinksNow) return;
    _shrinksNow = value;
    markNeedsLayout();
  }

  static const double _gap = 14;
  static const double _below = 10;
  static const double _leastControl = 90;
  static const double _comfortable = 170;

  RenderBox get _text => firstChild!;
  RenderBox get _control => lastChild!;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _TextAndControlData) {
      child.parentData = _TextAndControlData();
    }
  }

  /// Returns the row's size and where the control goes.
  (Size, Offset text, Offset control) _arrange(
    double width,
    Size Function(RenderBox child, BoxConstraints constraints) measure,
  ) {
    // Text beside a dropdown may wrap sooner, so the value stays readable.
    final wanted = math.min(
      _shrinksNow ? 125.0 : _comfortable,
      _text.getMaxIntrinsicWidth(double.infinity),
    );
    final left = width - wanted - _gap;
    final control = measure(
      _control,
      BoxConstraints(
        maxWidth: _shrinksNow && left >= _leastControl ? left : width,
      ),
    );
    final beside = width - control.width - _gap;
    if (beside >= wanted) {
      final text = measure(_text, BoxConstraints.tightFor(width: beside));
      final height = math.max(text.height, control.height);
      return (
        Size(width, height),
        Offset(0, (height - text.height) / 2),
        Offset(width - control.width, (height - control.height) / 2),
      );
    }
    final text = measure(_text, BoxConstraints.tightFor(width: width));
    return (
      Size(width, text.height + _below + control.height),
      Offset.zero,
      Offset(0, text.height + _below),
    );
  }

  @override
  void performLayout() {
    final width = constraints.hasBoundedWidth
        ? constraints.maxWidth
        : getMaxIntrinsicWidth(double.infinity);
    final (total, text, control) = _arrange(width, (child, c) {
      child.layout(c, parentUsesSize: true);
      return child.size;
    });
    (_text.parentData! as _TextAndControlData).offset = text;
    (_control.parentData! as _TextAndControlData).offset = control;
    size = constraints.constrain(total);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = constraints.hasBoundedWidth
        ? constraints.maxWidth
        : getMaxIntrinsicWidth(double.infinity);
    return constraints
        .constrain(_arrange(width, (child, c) => child.getDryLayout(c)).$1);
  }

  @override
  double computeMinIntrinsicWidth(double height) => math.max(
        _text.getMinIntrinsicWidth(height),
        _control.getMinIntrinsicWidth(height),
      );

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _text.getMaxIntrinsicWidth(height) +
      _gap +
      _control.getMaxIntrinsicWidth(height);

  @override
  double computeMinIntrinsicHeight(double width) => computeMaxIntrinsicHeight(width);

  @override
  double computeMaxIntrinsicHeight(double width) => width.isFinite
      ? getDryLayout(BoxConstraints(maxWidth: width)).height
      : math.max(
          _text.getMaxIntrinsicHeight(width),
          _control.getMaxIntrinsicHeight(width),
        );

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

/// The one slider: its name and value on a line, the track below.
class HarrborSlider extends StatelessWidget {
  const HarrborSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.format,
    required this.onChanged,
    this.onChangeStart,
    this.divisions,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String Function(double value) format;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeStart;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final shown = value.clamp(min, max);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(color: t.textSecondary, fontSize: 13),
              ),
            ),
            Text(
              format(shown),
              style: TextStyle(
                color: t.textPrimary,
                fontSize: 13,
                fontWeight: FontWeight.w500,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderThemeData(
            trackHeight: 4,
            activeTrackColor: t.accent,
            inactiveTrackColor: t.meterTrack,
            thumbColor: t.textPrimary,
            overlayColor: t.brandLightest.withAlpha(36),
            activeTickMarkColor: Colors.transparent,
            inactiveTickMarkColor: Colors.transparent,
            trackShape: const _FullWidthTrack(),
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 22),
            // Under a finger only the knob moves the slider. Touching the line
            // while scrolling past would otherwise change the value.
            allowedInteraction: switch (Theme.of(context).platform) {
              TargetPlatform.android ||
              TargetPlatform.iOS =>
                SliderInteraction.slideThumb,
              _ => SliderInteraction.tapAndSlide,
            },
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
            showValueIndicator: ShowValueIndicator.never,
          ),
          child: SizedBox(
            height: 32,
            child: Slider(
              value: shown,
              min: min,
              max: max,
              divisions: divisions == null || divisions! < 1 ? null : divisions,
              semanticFormatterCallback: (v) => '$label ${format(v)}',
              onChangeStart: onChangeStart,
              onChanged: onChanged,
            ),
          ),
        ),
      ],
    );
  }
}

/// Track that lines up with the text above it.
class _FullWidthTrack extends RoundedRectSliderTrackShape {
  const _FullWidthTrack();

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    final h = sliderTheme.trackHeight ?? 4;
    return Rect.fromLTWH(
      offset.dx + 8,
      offset.dy + (parentBox.size.height - h) / 2,
      parentBox.size.width - 16,
      h,
    );
  }
}
