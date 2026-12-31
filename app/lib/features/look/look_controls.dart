import 'dart:math' as math;

import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../hub/hub_screen.dart';
import 'look_editor.dart';

/// Sliders for [sliders], live while dragging.
class LookSliderList extends StatelessWidget {
  const LookSliderList({super.key, required this.editor, required this.sliders});

  final LookEditor editor;
  final List<LookSlider> sliders;

  @override
  Widget build(BuildContext context) {
    final look = editor.look;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final s in sliders)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _slider(s, look(s)),
          ),
      ],
    );
  }

  Widget _slider(LookSlider s, double stored) {
    // Stored as opacity, shown as transparency: the same number from the
    // other end.
    double shown(double v) => s.inverted ? 1 - v : v;
    return HarrborSlider(
      key: ValueKey('slider_${s.key}'),
      label: s.label,
      value: shown(stored),
      min: s.inverted ? 1 - s.max : s.min,
      max: s.inverted ? 1 - s.min : s.max,
      divisions: s.divisions,
      format: s.format,
      onChangeStart: (_) => editor.beginChange(),
      onChanged: (v) => editor.write(
        s.key,
        double.parse(shown(v).toStringAsFixed(3)),
      ),
    );
  }
}

/// A label with its control on the right, for panels.
class LookLine extends StatelessWidget {
  const LookLine({super.key, required this.label, required this.control});

  final String label;
  final Widget control;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: HarrborTextAndControl(
        text: Text(
          label,
          style: TextStyle(color: t.textSecondary, fontSize: 13),
        ),
        control: control,
      ),
    );
  }
}

/// Text setting saved when you press Enter or leave the field.
class LookTextField extends StatefulWidget {
  const LookTextField({
    super.key,
    required this.value,
    required this.onSaved,
    this.label,
    this.hint,
  });

  final String value;
  final ValueChanged<String> onSaved;
  final String? label;
  final String? hint;

  @override
  State<LookTextField> createState() => _LookTextFieldState();
}

class _LookTextFieldState extends State<LookTextField> {
  late final _controller = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(covariant LookTextField old) {
    super.didUpdateWidget(old);
    if (widget.value != old.value && widget.value != _controller.text) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final text = _controller.text.trim();
    if (text != widget.value) widget.onSaved(text);
  }

  @override
  Widget build(BuildContext context) {
    return Focus(
      onFocusChange: (focused) {
        if (!focused) _save();
      },
      child: HarrborField(
        controller: _controller,
        label: widget.label,
        hint: widget.hint,
        onSubmitted: (_) => _save(),
      ),
    );
  }
}

/// Every logo as a tile you can tap.
class LogoPicker extends StatelessWidget {
  const LogoPicker({super.key, required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (id, label) in HarrborBrandMark.options)
          _Pick(
            key: ValueKey('logo_$id'),
            label: label,
            selected: id == value,
            onTap: () => onChanged(id),
            child: HarrborBrandMark(markId: id, size: 22),
          ),
      ],
    );
  }
}

class _Pick extends StatelessWidget {
  const _Pick({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.child,
    this.fill,
    this.width = 56,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget child;
  final Color? fill;
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            width: width,
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: fill ?? t.buttonFill,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: selected ? t.brandLightest : Colors.transparent,
                width: 2,
              ),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Which greeting to show, with its text.
class GreetingControls extends StatelessWidget {
  const GreetingControls({super.key, required this.editor});

  final LookEditor editor;

  @override
  Widget build(BuildContext context) {
    final look = editor.look;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        HarrborSegmented<HubGreetingMode>(
          expand: true,
          options: const [
            HarrborOption(value: HubGreetingMode.timeOfDay, label: 'Automatic'),
            HarrborOption(value: HubGreetingMode.custom, label: 'Custom'),
            HarrborOption(value: HubGreetingMode.hidden, label: 'None'),
          ],
          value: look.greetingMode,
          onChanged: (v) =>
              editor.change(HarrborSettingKeys.hubGreetingMode, v.name),
        ),
        if (look.greetingMode == HubGreetingMode.timeOfDay) ...[
          const SizedBox(height: 12),
          LookTextField(
            key: const ValueKey('display_name_field'),
            label: 'Your name',
            value: look.displayName,
            onSaved: (v) => editor.change(HarrborSettingKeys.hubDisplayName, v),
          ),
        ],
        if (look.greetingMode == HubGreetingMode.custom) ...[
          const SizedBox(height: 12),
          LookTextField(
            key: const ValueKey('custom_greeting_field'),
            label: 'Text',
            hint: 'Welcome home',
            value: look.customGreeting,
            onSaved: (v) =>
                editor.change(HarrborSettingKeys.hubCustomGreeting, v),
          ),
        ],
      ],
    );
  }
}

/// Names, vibration and icon shape: the choices that are not sliders.
class DialChoices extends StatelessWidget {
  const DialChoices({super.key, required this.editor});

  final LookEditor editor;

  @override
  Widget build(BuildContext context) {
    final look = editor.look;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        LookLine(
          label: 'Names',
          control: HarrborSelect<DialLabels>(
            semanticLabel: 'Names on the dial',
            value: look.dialLabels,
            options: [
              for (final l in DialLabels.values)
                HarrborOption(value: l, label: l.label),
            ],
            onChanged: (v) =>
                editor.change(HarrborSettingKeys.hubDialLabels, v.name),
          ),
        ),
        IconShapeChoice(editor: editor),
        if (editor.device == DeviceKind.android)
          LookLine(
            label: 'Vibrate when turning',
            control: Switch(
              value: look.vibrate,
              onChanged: (v) => editor.change(HarrborSettingKeys.hubVibrate, v),
            ),
          ),
      ],
    );
  }
}

class IconShapeChoice extends StatelessWidget {
  const IconShapeChoice({super.key, required this.editor});

  final LookEditor editor;

  @override
  Widget build(BuildContext context) => LookLine(
        label: 'Icon shape',
        control: HarrborSegmented<bool>(
          options: const [
            HarrborOption(value: true, label: 'Round'),
            HarrborOption(value: false, label: 'Square'),
          ],
          value: editor.look.roundIcons,
          onChanged: (v) => editor.change(HarrborSettingKeys.hubRoundIcons, v),
        ),
      );
}

/// Symbol, colour, place and visibility of one app.
class AppIconControls extends StatelessWidget {
  const AppIconControls({
    super.key,
    required this.editor,
    required this.item,
    required this.items,
    this.onHidden,
  });

  final LookEditor editor;
  final HubItem item;

  /// Everything on the home screen, in its present order.
  final List<HubItem> items;
  final VoidCallback? onHidden;

  /// Those it changes places with. On the dial that is its own ring, so that
  /// every step can be seen. Apps without a chosen ring also go on to the next.
  List<String> _neighbours() {
    if (editor.look.layout != HubLauncherLayout.dial) return [for (final i in items) i.id];
    final ring = HarrborHalfDial.ringsOf(
      [for (final i in items) i.toDialItem()],
      HubScreen.dialStyleOf(editor.look),
    ).firstWhere((r) => r.any((i) => i.id == item.id), orElse: () => const []);
    final here = {for (final i in ring) i.id};
    return [
      for (final i in items)
        if (here.contains(i.id) ||
            (item.ring == null && i.ring == null && i.isInner == item.isInner))
          i.id,
    ];
  }

  static String _ringName(int ring) =>
      switch (ring) { 1 => '1st', 2 => '2nd', 3 => '3rd', _ => '${ring}th' };

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final style = editor.look.itemStyles[item.id] ?? const ItemStyle();
    final order = [for (final i in items) i.id];
    final beside = _neighbours();
    final at = beside.indexOf(item.id);
    final rings = editor.look(LookSliders.dialRings).round() + 1;
    void move(int by) => editor.moveItem(order, item.id, beside[at + by]);
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 8),
          child: Text(
            text,
            style: TextStyle(color: t.textSecondary, fontSize: 13),
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        heading('Symbol'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final e in kAppSymbols.entries)
              _Pick(
                key: ValueKey('symbol_${e.key}'),
                label: e.key,
                width: 44,
                selected: style.icon == e.key,
                onTap: () => editor.setItemStyle(
                  item.id,
                  ItemStyle(
                    icon: style.icon == e.key ? null : e.key,
                    color: style.color,
                  ),
                ),
                child: Icon(e.value, size: 19, color: t.textPrimary),
              ),
          ],
        ),
        heading('Colour'),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final hex in <String?>[null, ...kAppColors])
              _Pick(
                key: ValueKey('color_${hex ?? 'standard'}'),
                label: hex == null ? 'Standard' : '#$hex',
                width: 44,
                fill: colorFromHex(hex) ?? t.appIconFill,
                selected: style.color == hex,
                onTap: () => editor.setItemStyle(
                  item.id,
                  ItemStyle(icon: style.icon, color: hex),
                ),
                child: const SizedBox.shrink(),
              ),
          ],
        ),
        if (editor.look.layout == HubLauncherLayout.dial) ...[
          heading('Ring, counted from the button'),
          HarrborSegmented<int>(
            key: const ValueKey('app_ring'),
            expand: true,
            options: [
              const HarrborOption(value: 0, label: 'Auto'),
              for (var ring = 1; ring <= rings; ring++)
                HarrborOption(value: ring, label: _ringName(ring)),
            ],
            value: math.min(item.ring ?? 0, rings),
            onChanged: (ring) => editor.setRing(item.id, ring == 0 ? null : ring),
          ),
        ],
        const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            HarrborButton(
              label: 'Earlier',
              icon: Icons.arrow_back_rounded,
              onPressed:
                  at > 0 ? () => move(-1) : null,
            ),
            HarrborButton(
              label: 'Later',
              icon: Icons.arrow_forward_rounded,
              onPressed: at >= 0 && at < beside.length - 1 ? () => move(1) : null,
            ),
            if (item.canHide)
              HarrborButton(
                key: const ValueKey('hide_app'),
                label: 'Hide',
                icon: Icons.visibility_off_outlined,
                onPressed: () {
                  editor.setHidden(item.id, true);
                  onHidden?.call();
                },
              ),
          ],
        ),
      ],
    );
  }
}

/// Every app with a handle to drag it and a switch to show or hide it.
class AppArranger extends StatelessWidget {
  const AppArranger({super.key, required this.editor, required this.items});

  final LookEditor editor;

  /// Including hidden ones.
  final List<HubItem> items;

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final look = editor.look;
    final hidden = look.hiddenItems;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: LookLine(
            label: 'Order',
            control: HarrborSegmented<bool>(
              options: const [
                HarrborOption(value: false, label: 'My order'),
                HarrborOption(value: true, label: 'A to Z'),
              ],
              value: look.sortByName,
              onChanged: (v) =>
                  editor.change(HarrborSettingKeys.hubSortByName, v),
            ),
          ),
        ),
        ReorderableListView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          itemCount: items.length,
          proxyDecorator: (child, _, __) =>
              Material(color: t.dialogFill, child: child),
          onReorderItem: (from, to) {
            final ids = [for (final i in items) i.id];
            ids.insert(to, ids.removeAt(from));
            editor.setOrder(ids);
          },
          itemBuilder: (context, index) {
            final item = items[index];
            return HarrborSettingsRow(
              key: ValueKey('arrange_${item.id}'),
              leading: HarrborAppIcon(
                icon: item.icon,
                size: 34,
                color: item.color,
                round: look.roundIcons,
                image: item.image,
              ),
              title: item.label,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (item.canHide)
                    Switch(
                      value: !hidden.contains(item.id),
                      onChanged: (v) => editor.setHidden(item.id, !v),
                    ),
                  ReorderableDragStartListener(
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: Icon(
                        Icons.drag_handle_rounded,
                        size: 20,
                        color: t.textLabel,
                        semanticLabel: 'Drag to move ${item.label}',
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
