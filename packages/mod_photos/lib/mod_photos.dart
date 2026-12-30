import 'package:harrbor_core/harrbor_core.dart';
import 'package:material_ui/material_ui.dart';

import 'src/library.dart';
import 'src/photos_view.dart';

export 'src/grid_layout.dart';
export 'src/library.dart';
export 'src/photo_actions.dart' show PhotoActions;
export 'src/photos_view.dart' show PhotosView;

/// Your pictures. They come from a [PhotoLibrary], and nothing here knows what
/// is behind it.
class PhotosModule extends HarrborModule {
  PhotosModule({PhotoLibrary? library, this.outlet = const SendOut()}) : _library = library;

  /// The way out to other apps and the device.
  final SendOut outlet;

  /// Kept while Harrbor is open, so Photos opens filled in.
  PhotoLibrary? _library;

  @override
  String get id => 'mod_photos';

  @override
  String get displayName => 'Photos';

  @override
  String get description => 'Your pictures and albums, with every version of a picture together.';

  @override
  ModuleCategory get category => ModuleCategory.media;

  @override
  IconData get icon => Icons.photo_library_outlined;

  @override
  Set<DeviceKind> get supportedDevices => const {DeviceKind.desktop, DeviceKind.android};

  @override
  Widget buildHome(BuildContext context, ModuleHost host) => PhotosView(
        library: _library ??= ServerPhotoLibrary(host.connection),
        connection: host.connection,
        settings: host.settings,
        device: host.deviceKind,
        outlet: outlet,
      );
}
