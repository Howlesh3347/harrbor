import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:ffi/ffi.dart';
import 'package:flutter/services.dart';
import 'package:harrbor_design/harrbor_design.dart';

/// Makes the app's own icon match the logo chosen in Settings.
///
/// Android switches between launcher icons built into the app. Windows shows
/// the logo in the title bar, the taskbar and Alt+Tab while Harrbor runs; the
/// icon of the .exe file itself is part of the file and stays Night harbour.
class AppIcon {
  String? _current;

  Future<void> apply(String logoId) async {
    if (_current == logoId) return;
    _current = logoId;
    try {
      if (Platform.isAndroid) {
        const channel = MethodChannel('com.harrbor.harrbor_app/updater');
        await channel.invokeMethod<void>('setLauncherIcon', {'logo': logoId});
      } else if (Platform.isWindows) {
        for (final (size, slot) in const [(32, 0), (256, 1)]) {
          _setWindowIcon(await renderLogoPng(logoId, size), size, slot);
        }
      }
    } catch (_) {
      // Cosmetic: the built-in icon stays.
    }
  }
}

/// The app icon for [logoId] as PNG data, [size] pixels square.
Future<Uint8List> renderLogoPng(String logoId, int size) async {
  final recorder = ui.PictureRecorder();
  HarrborBrandMark.paintAppIcon(
    ui.Canvas(recorder),
    ui.Size.square(size.toDouble()),
    logoId,
  );
  final picture = recorder.endRecording();
  final image = await picture.toImage(size, size);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  picture.dispose();
  image.dispose();
  return data!.buffer.asUint8List();
}

typedef _FindWindowNative = IntPtr Function(Pointer<Utf16>, Pointer<Utf16>);
typedef _FindWindow = int Function(Pointer<Utf16>, Pointer<Utf16>);
typedef _CreateIconNative = IntPtr Function(
    Pointer<Uint8>, Uint32, Int32, Uint32, Int32, Int32, Uint32);
typedef _CreateIcon = int Function(Pointer<Uint8>, int, int, int, int, int, int);
typedef _SendMessageNative = IntPtr Function(IntPtr, Uint32, IntPtr, IntPtr);
typedef _SendMessage = int Function(int, int, int, int);

/// [slot] 0 is the small icon (title bar), 1 the large one (taskbar).
void _setWindowIcon(Uint8List png, int size, int slot) {
  const setIcon = 0x0080;
  const iconVersion = 0x00030000;
  final user32 = DynamicLibrary.open('user32.dll');
  final findWindow =
      user32.lookupFunction<_FindWindowNative, _FindWindow>('FindWindowW');
  final createIcon = user32
      .lookupFunction<_CreateIconNative, _CreateIcon>('CreateIconFromResourceEx');
  final sendMessage =
      user32.lookupFunction<_SendMessageNative, _SendMessage>('SendMessageW');

  final windowClass = 'FLUTTER_RUNNER_WIN32_WINDOW'.toNativeUtf16();
  final title = 'Harrbor'.toNativeUtf16();
  final bytes = calloc<Uint8>(png.length);
  try {
    final window = findWindow(windowClass, title);
    if (window == 0) return;
    bytes.asTypedList(png.length).setAll(0, png);
    final icon = createIcon(bytes, png.length, 1, iconVersion, size, size, 0);
    if (icon != 0) sendMessage(window, setIcon, slot, icon);
  } finally {
    calloc
      ..free(bytes)
      ..free(windowClass)
      ..free(title);
  }
}
