import 'dart:math' as math;

import 'package:harrbor_core/harrbor_core.dart';
import 'package:harrbor_design/harrbor_design.dart';
import 'package:material_ui/material_ui.dart';

import '../../bootstrap.dart';
import '../hub/hub_screen.dart';
import 'look_editor.dart';

/// Whether the dial is open while [target] is being edited.
bool dialOpenFor(HubTarget? target, HomeLook look) =>
    target != null &&
    look.layout == HubLauncherLayout.dial &&
    (target.element == HomeElement.dial || target.itemId != null);

/// The real home screen of one device, scaled to the space there is. Tap or
/// hold a part of it to choose what to change; drag the greeting to move it.
class HomePreview extends StatelessWidget {
  const HomePreview({
    super.key,
    required this.runtime,
    required this.editor,
    required this.target,
    required this.onSelect,
  });

  final HarrborRuntime runtime;
  final LookEditor editor;
  final HubTarget? target;
  final ValueChanged<HubTarget> onSelect;

  /// The screen being previewed: this device's own shape when it is the one
  /// being edited, so the preview is exact.
  static Size screenFor(
    BuildContext context,
    HarrborRuntime runtime,
    DeviceKind device,
  ) {
    final phone = device == DeviceKind.android;
    final here = MediaQuery.sizeOf(context);
    return device == runtime.defaultDeviceKind &&
            (here.width < here.height) == phone
        ? here
        : (phone ? const Size(390, 844) : const Size(1440, 900));
  }

  static List<HubItem> itemsFor(
    HarrborRuntime runtime,
    LookEditor editor, {
    bool includeHidden = false,
  }) =>
      hubItems(
        modules: runtime.registry.enabledModulesFor(editor.device),
        apps: runtime.installedApps.apps,
        serverApps: runtime.serverApps.apps,
        serverLogo: runtime.serverLogo,
        look: editor.look,
        includeHidden: includeHidden,
      );

  @override
  Widget build(BuildContext context) {
    final t = HarrborTheme.tokensOf(context);
    final device = editor.device;
    final screen = screenFor(context, runtime, device);
    final wp = runtime.wallpapers;
    final look = editor.look;
    final dialOpen = dialOpenFor(target, look);
    const height = LookSliders.greetingHeight;
    final radius =
        BorderRadius.circular(device == DeviceKind.android ? 44 : 28);
    return FittedBox(
      child: Container(
        width: screen.width,
        height: screen.height,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(borderRadius: radius),
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: Border.all(
            color: t.borderStrong,
            width: math.max(1, screen.width / 700),
          ),
        ),
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(
            size: screen,
            padding: EdgeInsets.zero,
            viewPadding: EdgeInsets.zero,
            viewInsets: EdgeInsets.zero,
          ),
          child: HubScreen(
            look: look,
            items: itemsFor(runtime, editor),
            photoFile: wp.activePhotoFile,
            frame: wp.frameFor(wp.activeItem?.id, device),
            editing: true,
            selected: target,
            isDialOpen: dialOpen,
            onToggleDial: () => onSelect(
              HubTarget(dialOpen ? HomeElement.dock : HomeElement.dial),
            ),
            onContext: (picked, _) => onSelect(picked),
            onDragGreetingStart: () {
              editor.beginChange();
              onSelect(const HubTarget(HomeElement.greeting));
            },
            onDragGreeting: (share) => editor.write(
              height.key,
              (editor.look(height) + share).clamp(height.min, height.max),
            ),
          ),
        ),
      ),
    );
  }
}
