import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'rows.dart';
import 'tokens.dart';
import 'umbrel_primitives.dart';

/// Shared control sizing so buttons, segmented controls, selects and fields
/// line up on every screen.
///
/// Desktop pointers get compact 36 px controls; touch screens (narrow layouts)
/// get 44 px controls so every target is comfortable to tap.
class HarrborControlMetrics {
  const HarrborControlMetrics._({
    required this.height,
    required this.compactHeight,
    required this.fontSize,
    required this.iconSize,
    required this.horizontalPadding,
  });

  final double height;
  final double compactHeight;
  final double fontSize;
  final double iconSize;
  final double horizontalPadding;

  static const HarrborControlMetrics desktop = HarrborControlMetrics._(
    height: 36,
    compactHeight: 32,
    fontSize: 13,
    iconSize: 16,
    horizontalPadding: 14,
  );

  static const HarrborControlMetrics touch = HarrborControlMetrics._(
    height: 44,
    compactHeight: 40,
    fontSize: 14,
    iconSize: 18,
    horizontalPadding: 16,
  );

  static HarrborControlMetrics of(BuildContext context) {
    final width = MediaQuery.maybeSizeOf(context)?.width ?? 1024;
    return width < HarrborTheme.mobileBreakpoint ? touch : desktop;
  }
}

/// Visual role of a [HarrborButton].
enum HarrborButtonVariant {
  /// Accent fill. One per view, for the main action.
  primary,

  /// White 10 % fill. The default for every other action.
  secondary,

  /// No fill until hovered. For low-emphasis actions inside rows and toolbars.
  ghost,

  /// Red text on a faint red fill. Only for actions that delete or discard.
  destructive,
}

/// The single button used across Harrbor.
class HarrborButton extends StatefulWidget {
  const HarrborButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.variant = HarrborButtonVariant.secondary,
    this.icon,
    this.trailingIcon,
    this.compact = false,
    this.expand = false,
    this.busy = false,
    this.tooltip,
  });

  final String label;
  final VoidCallback? onPressed;
  final HarrborButtonVariant variant;
  final IconData? icon;
  final IconData? trailingIcon;
  final bool compact;
  final bool expand;
  final bool busy;
  final String? tooltip;

  @override
  State<HarrborButton> createState() => _HarrborButtonState();
}

class _HarrborButtonState extends State<HarrborButton> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  bool get _enabled => widget.onPressed != null && !widget.busy;

  void _activate() {
    if (_enabled) widget.onPressed!();
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final m = HarrborControlMetrics.of(context);
    final height = widget.compact ? m.compactHeight : m.height;

    final (Color fill, Color fillHover, Color fg) = switch (widget.variant) {
      HarrborButtonVariant.primary => (
          t.accent,
          t.brandLighter,
          Colors.white,
        ),
      HarrborButtonVariant.secondary => (
          t.buttonFill,
          const Color(0x29FFFFFF),
          t.textPrimary,
        ),
      HarrborButtonVariant.ghost => (
          Colors.transparent,
          t.buttonFill,
          t.textSecondary,
        ),
      HarrborButtonVariant.destructive => (
          t.statusError.withAlpha(36),
          t.statusError.withAlpha(60),
          const Color(0xFFFF8A80),
        ),
    };

    final color = !_enabled
        ? fill
        : (_pressed || _hovered)
            ? fillHover
            : fill;

    final content = Row(
      mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (widget.busy)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: SizedBox(
              width: m.iconSize - 2,
              height: m.iconSize - 2,
              child: CircularProgressIndicator(strokeWidth: 2, color: fg),
            ),
          )
        else if (widget.icon != null)
          Padding(
            padding: const EdgeInsets.only(right: 7),
            child: Icon(widget.icon, size: m.iconSize, color: fg),
          ),
        Flexible(
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: fg,
              fontSize: m.fontSize,
              fontWeight: widget.variant == HarrborButtonVariant.primary
                  ? FontWeight.w600
                  : FontWeight.w500,
              letterSpacing: -0.1,
              height: 1.1,
            ),
          ),
        ),
        if (widget.trailingIcon != null)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: Icon(widget.trailingIcon, size: m.iconSize, color: fg.withAlpha(150)),
          ),
      ],
    );

    Widget button = Semantics(
      button: true,
      enabled: _enabled,
      label: widget.label,
      excludeSemantics: true,
      child: FocusableActionDetector(
        enabled: _enabled,
        mouseCursor:
            _enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _activate();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _enabled ? (_) => setState(() => _pressed = true) : null,
          onTapCancel: () => setState(() => _pressed = false),
          onTapUp: _enabled ? (_) => setState(() => _pressed = false) : null,
          onTap: _enabled ? _activate : null,
          child: AnimatedOpacity(
            duration: t.motionFast,
            opacity: widget.onPressed == null ? 0.4 : 1,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              height: height,
              width: widget.expand ? double.infinity : null,
              constraints: BoxConstraints(minWidth: height),
              padding: EdgeInsets.symmetric(horizontal: m.horizontalPadding),
              decoration: ShapeDecoration(
                color: color,
                shape: StadiumBorder(
                  side: _focused
                      ? const BorderSide(color: Color(0x99FFFFFF), width: 2)
                      : BorderSide.none,
                ),
              ),
              // No alignment here: an aligned container grows to fill loose
              // constraints, which stretched buttons across whole rows.
              child: content,
            ),
          ),
        ),
      ),
    );

    if (widget.tooltip != null) {
      button = Tooltip(message: widget.tooltip!, child: button);
    }
    return button;
  }
}

/// Round icon-only button with a required accessible label.
class HarrborIconButton extends StatelessWidget {
  const HarrborIconButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.variant = HarrborButtonVariant.ghost,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final HarrborButtonVariant variant;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final m = HarrborControlMetrics.of(context);
    final fill = switch (variant) {
      HarrborButtonVariant.primary => t.accent,
      HarrborButtonVariant.secondary => t.buttonFill,
      HarrborButtonVariant.ghost => Colors.transparent,
      HarrborButtonVariant.destructive => t.statusError.withAlpha(36),
    };
    final fg = variant == HarrborButtonVariant.destructive
        ? const Color(0xFFFF8A80)
        : t.textSecondary;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        enabled: onPressed != null,
        excludeSemantics: true,
        child: Material(
          color: fill,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            hoverColor: t.buttonFill,
            child: SizedBox.square(
              dimension: m.height,
              child: Icon(
                icon,
                size: m.iconSize + 2,
                color: onPressed == null ? fg.withAlpha(90) : fg,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One option in a [HarrborSegmented] or [HarrborSelect].
@immutable
class HarrborOption<T> {
  const HarrborOption({required this.value, required this.label, this.icon});

  final T value;
  final String label;
  final IconData? icon;
}

/// Pill track with a sliding lighter thumb, for choosing one of 2–4 options.
///
/// No outlines and no check marks: the thumb alone shows the selection.
class HarrborSegmented<T> extends StatelessWidget {
  const HarrborSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.expand = false,
  });

  final List<HarrborOption<T>> options;
  final T value;
  final ValueChanged<T>? onChanged;

  /// Fills the width it is given, sharing it equally. Otherwise the control is
  /// as wide as its labels need, and never wider than the space there is.
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final m = HarrborControlMetrics.of(context);
    final selectedIndex = options.indexWhere((o) => o.value == value);
    final n = options.length;
    const inset = 3.0;
    final thumbX = n <= 1 || selectedIndex < 0 ? 0.0 : -1 + 2 * selectedIndex / (n - 1);

    return Semantics(
      container: true,
      child: Container(
        height: m.height,
        padding: const EdgeInsets.all(inset),
        decoration: ShapeDecoration(
          color: t.tabBarFill,
          shape: const StadiumBorder(),
        ),
        child: _maybeIntrinsic(
          Stack(
            children: [
              if (selectedIndex >= 0)
                Positioned.fill(
                  child: AnimatedAlign(
                    duration: t.motionFast,
                    curve: Curves.easeOutCubic,
                    alignment: Alignment(thumbX, 0),
                    child: FractionallySizedBox(
                      widthFactor: 1 / n,
                      heightFactor: 1,
                      child: const DecoratedBox(
                        decoration: ShapeDecoration(
                          color: Color(0x2EFFFFFF),
                          shape: StadiumBorder(),
                        ),
                      ),
                    ),
                  ),
                ),
              SizedBox(
                height: m.height - inset * 2,
                child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final option in options)
                    Expanded(
                      child: _SegmentButton(
                        label: option.label,
                        icon: option.icon,
                        selected: option.value == value,
                        onTap: onChanged == null
                            ? null
                            : () => onChanged!(option.value),
                        metrics: m,
                      ),
                    ),
                ],
              ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _maybeIntrinsic(Widget child) =>
      expand ? child : IntrinsicWidth(child: child);
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
    required this.metrics,
  });

  final String label;
  final IconData? icon;
  final bool selected;
  final VoidCallback? onTap;
  final HarrborControlMetrics metrics;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final color = selected ? t.textPrimary : t.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: onTap == null
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: metrics.horizontalPadding - 4,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: metrics.iconSize, color: color),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: metrics.fontSize,
                      // Same weight selected or not, so the width never jumps.
                      fontWeight: FontWeight.w600,
                      height: 1.1,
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

/// Pill showing the current choice; opens a small glass menu of options.
class HarrborSelect<T> extends StatelessWidget {
  const HarrborSelect({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.semanticLabel,
  });

  final List<HarrborOption<T>> options;
  final T value;
  final ValueChanged<T>? onChanged;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final m = HarrborControlMetrics.of(context);
    HarrborOption<T>? current;
    for (final o in options) {
      if (o.value == value) current = o;
    }

    return MenuAnchor(
      style: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(t.menuFill),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(12),
        shadowColor: const WidgetStatePropertyAll(Color(0x99000000)),
        padding: const WidgetStatePropertyAll(EdgeInsets.all(6)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(t.radiusSheet / 2),
            side: BorderSide(color: t.glassBorder),
          ),
        ),
      ),
      menuChildren: [
        for (final option in options)
          MenuItemButton(
            onPressed:
                onChanged == null ? null : () => onChanged!(option.value),
            leadingIcon: option.icon == null
                ? null
                : Icon(option.icon, size: m.iconSize, color: t.textSecondary),
            trailingIcon: option.value == value
                ? Icon(Icons.check_rounded, size: m.iconSize, color: t.textPrimary)
                : null,
            style: ButtonStyle(
              minimumSize: WidgetStatePropertyAll(Size(160, m.height)),
              shape: WidgetStatePropertyAll(
                RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              overlayColor: WidgetStatePropertyAll(t.buttonFill),
              foregroundColor: WidgetStatePropertyAll(t.textPrimary),
              textStyle: WidgetStatePropertyAll(
                TextStyle(fontSize: m.fontSize, fontWeight: FontWeight.w500),
              ),
            ),
            child: Text(option.label),
          ),
      ],
      builder: (context, controller, _) {
        // Nothing to choose: says so, and stays in line with the others.
        final fixed = options.length < 2;
        final open = onChanged == null || fixed
            ? null
            : () => controller.isOpen ? controller.close() : controller.open();
        if (HarrborInRow.onPhone(context)) {
          return _inRow(t, current?.label ?? '', fixed, open);
        }
        return HarrborButton(
          label: current?.label ?? '',
          icon: current?.icon,
          trailingIcon:
              fixed ? Icons.lock_outline_rounded : Icons.expand_more_rounded,
          tooltip: semanticLabel,
          onPressed: open,
        );
      },
    );
  }

  Widget _inRow(
    HarrborThemeTokens t,
    String label,
    bool fixed,
    VoidCallback? open,
  ) =>
      Semantics(
        button: open != null,
        label: semanticLabel,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: open,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fixed ? t.textLabel : t.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 18,
                  child: Icon(
                    fixed ? Icons.lock_outline_rounded : Icons.unfold_more_rounded,
                    size: fixed ? 15 : 18,
                    color: t.textLabel,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

/// Text input with a label above it, a white 6 % fill and no outline until
/// focused.
class HarrborField extends StatefulWidget {
  const HarrborField({
    super.key,
    this.controller,
    this.label,
    this.hint,
    this.obscure = false,
    this.readOnly = false,
    this.keyboardType,
    this.onChanged,
    this.onSubmitted,
    this.suffix,
    this.maxLines = 1,
    this.autofocus = false,
    this.inputFormatters,
    this.errorText,
  });

  final TextEditingController? controller;
  final String? label;
  final String? hint;
  final bool obscure;
  final bool readOnly;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final Widget? suffix;
  final int maxLines;
  final bool autofocus;
  final List<TextInputFormatter>? inputFormatters;
  final String? errorText;

  @override
  State<HarrborField> createState() => _HarrborFieldState();
}

class _HarrborFieldState extends State<HarrborField> {
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final m = HarrborControlMetrics.of(context);
    final hasError = widget.errorText != null;
    final borderColor = hasError
        ? t.statusError
        : _focus.hasFocus
            ? t.brandLightest.withAlpha(170)
            : Colors.transparent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.label != null)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 6),
            child: Text(
              widget.label!,
              style: TextStyle(
                color: t.textLabel,
                fontSize: 12,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          constraints: BoxConstraints(minHeight: m.height),
          decoration: BoxDecoration(
            color: const Color(0x0FFFFFFF),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor, width: 1.2),
          ),
          padding: EdgeInsets.only(left: 12, right: widget.suffix == null ? 12 : 4),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: widget.controller,
                  focusNode: _focus,
                  obscureText: widget.obscure,
                  readOnly: widget.readOnly,
                  keyboardType: widget.keyboardType,
                  onChanged: widget.onChanged,
                  onSubmitted: widget.onSubmitted,
                  maxLines: widget.obscure ? 1 : widget.maxLines,
                  autofocus: widget.autofocus,
                  inputFormatters: widget.inputFormatters,
                  cursorColor: t.brandLightest,
                  style: TextStyle(color: t.textPrimary, fontSize: m.fontSize),
                  decoration: InputDecoration(
                    isDense: true,
                    border: InputBorder.none,
                    hintText: widget.hint,
                    hintStyle: TextStyle(color: t.textMuted, fontSize: m.fontSize),
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ),
              if (widget.suffix != null) widget.suffix!,
            ],
          ),
        ),
        if (hasError)
          Padding(
            padding: const EdgeInsets.only(left: 4, top: 6),
            child: Text(
              widget.errorText!,
              style: const TextStyle(color: Color(0xFFFF8A80), fontSize: 12),
            ),
          ),
      ],
    );
  }
}

/// Action shown at the bottom of a [showHarrborDialog].
@immutable
class HarrborDialogAction<T> {
  const HarrborDialogAction({
    required this.label,
    required this.result,
    this.variant = HarrborButtonVariant.secondary,
  });

  final String label;
  final T result;
  final HarrborButtonVariant variant;
}

/// Glass dialog replacing Material's AlertDialog.
///
/// Desktop: max 480 px wide, actions right-aligned. Phone: full width minus
/// 16 px margins, actions stacked full width with the main action on top.
Future<T?> showHarrborDialog<T>({
  required BuildContext context,
  required String title,
  String? message,
  Widget? content,
  List<HarrborDialogAction<T>> actions = const [],
  bool barrierDismissible = true,
}) {
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: title,
    // No dimming anywhere in Harrbor; the dialog itself is solid.
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (context, _, __) => _HarrborDialog<T>(
      title: title,
      message: message,
      content: content,
      actions: actions,
    ),
    transitionBuilder: (context, animation, _, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: const Cubic(0.23, 1, 0.32, 1),
        reverseCurve: const Cubic(0.32, 0.72, 0, 1),
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween(begin: 0.96, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}

class _HarrborDialog<T> extends StatelessWidget {
  const _HarrborDialog({
    required this.title,
    required this.message,
    required this.content,
    required this.actions,
  });

  final String title;
  final String? message;
  final Widget? content;
  final List<HarrborDialogAction<T>> actions;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final phone = MediaQuery.sizeOf(context).width < HarrborTheme.mobileBreakpoint;

    final buttons = [
      for (final a in actions)
        HarrborButton(
          label: a.label,
          variant: a.variant,
          expand: phone,
          onPressed: () => Navigator.of(context).pop(a.result),
        ),
    ];

    return SafeArea(
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Material(
              type: MaterialType.transparency,
              child: Container(
                padding: EdgeInsets.all(t.spaceLg),
                decoration: BoxDecoration(
                  color: t.dialogFill,
                  borderRadius: BorderRadius.circular(t.radiusWindow),
                  border: Border.all(color: t.borderStrong),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0xB3000000),
                      blurRadius: 48,
                      offset: Offset(0, 16),
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        color: t.textTitle,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                    if (message != null) ...[
                      SizedBox(height: t.spaceSm),
                      Text(
                        message!,
                        style: TextStyle(
                          color: t.textSecondary,
                          fontSize: 14,
                          height: 1.4,
                        ),
                      ),
                    ],
                    if (content != null) ...[
                      SizedBox(height: t.spaceMd),
                      Flexible(child: content!),
                    ],
                    if (buttons.isNotEmpty) ...[
                      SizedBox(height: t.spaceLg),
                      if (phone)
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final b in buttons.reversed) ...[
                              b,
                              if (b != buttons.first) SizedBox(height: t.spaceSm),
                            ],
                          ],
                        )
                      else
                        Wrap(
                          alignment: WrapAlignment.end,
                          spacing: t.spaceSm,
                          runSpacing: t.spaceSm,
                          children: buttons,
                        ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Makes the app's [HarrborNotificationController] reachable from any screen,
/// including Layer 1 modules, so they confirm actions with the toast deck
/// instead of Material SnackBars.
class HarrborToastScope extends InheritedWidget {
  const HarrborToastScope({
    super.key,
    required this.controller,
    required super.child,
  });

  final HarrborNotificationController controller;

  static HarrborNotificationController? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<HarrborToastScope>()
        ?.controller;
  }

  @override
  bool updateShouldNotify(HarrborToastScope oldWidget) =>
      oldWidget.controller != controller;
}

/// Shows a toast in the app's notification deck.
///
/// Returns false when no [HarrborToastScope] is above [context] (for example
/// in isolated widget tests), so callers never crash.
bool showHarrborToast(
  BuildContext context, {
  required String title,
  String message = '',
  IconData icon = Icons.check_circle_outline_rounded,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final controller = HarrborToastScope.maybeOf(context);
  if (controller == null) return false;
  controller.show(
    title: title,
    message: message,
    icon: icon,
    actionLabel: actionLabel,
    onAction: onAction,
  );
  return true;
}

/// Toggleable pill for multi-select sets (for example, which apps show in the
/// dial). Selected: brighter fill and white text. Not selected: faint fill.
class HarrborChip extends StatelessWidget {
  const HarrborChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onChanged,
    this.icon,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool>? onChanged;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final m = HarrborControlMetrics.of(context);
    final fg = selected ? t.textPrimary : t.textMuted;
    return Semantics(
      button: true,
      toggled: selected,
      label: label,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: onChanged == null
            ? SystemMouseCursors.basic
            : SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onChanged == null ? null : () => onChanged!(!selected),
          child: AnimatedContainer(
            duration: t.motionFast,
            height: m.compactHeight,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: ShapeDecoration(
              color: selected ? const Color(0x2EFFFFFF) : t.tabBarFill,
              shape: const StadiumBorder(),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: m.iconSize - 1, color: fg),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  style: TextStyle(
                    color: fg,
                    fontSize: m.fontSize - 0.5,
                    fontWeight: FontWeight.w500,
                    decoration: selected ? null : TextDecoration.lineThrough,
                    decorationColor: fg,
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
