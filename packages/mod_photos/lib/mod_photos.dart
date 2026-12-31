import 'dart:io';

import 'package:harrbor_core/harrbor_core.dart';
import 'package:material_ui/material_ui.dart';

import 'src/automation.dart';
import 'src/library.dart';
import 'src/photos_panel.dart';
import 'src/photos_view.dart';
import 'src/server_calls.dart';
import 'src/uploads.dart';

export 'src/automation.dart';
export 'src/grid_layout.dart';
export 'src/library.dart';
export 'src/photo_actions.dart' show PhotoActions;
export 'src/photos_panel.dart' show PhotosSection;
export 'src/photos_prefs.dart';
export 'src/photos_view.dart' show PhotosView, pickPhotoFiles;
export 'src/server_calls.dart';
export 'src/uploads.dart';

/// Your pictures. They come from a [PhotoLibrary], and nothing here knows what
/// is behind it.
class PhotosModule extends HarrborModule {
  PhotosModule({
    PhotoLibrary? library,
    Automation? automation,
    this.outlet = const SendOut(),
    this.pickFiles = pickPhotoFiles,
  })  : _library = library,
        _automation = automation;

  /// The way out to other apps and the device.
  final SendOut outlet;
  final Future<List<File>> Function({required bool phone}) pickFiles;

  /// Kept while Harrbor is open, so Photos opens filled in and uploads go on.
  PhotoLibrary? _library;
  Automation? _automation;
  Uploads? _uploads;

  /// The place that is open. Set it to open Photos somewhere else.
  final ValueNotifier<PhotosSection> section = ValueNotifier(PhotosSection.all);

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
  Widget buildHome(BuildContext context, ModuleHost host) {
    final server = ServerCalls(host.connection);
    final library = _library ??= ServerPhotoLibrary(server);
    return PhotosView(
      library: library,
      automation: _automation ??= ServerAutomation(server),
      uploads: _uploads ??= Uploads(library),
      section: section,
      connection: host.connection,
      settings: host.settings,
      device: host.deviceKind,
      outlet: outlet,
      pickFiles: pickFiles,
    );
  }
}
