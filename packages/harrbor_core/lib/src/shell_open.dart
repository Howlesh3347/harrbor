import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef _ShellExecuteNative = IntPtr Function(
  IntPtr hwnd,
  Pointer<Utf16> operation,
  Pointer<Utf16> file,
  Pointer<Utf16> parameters,
  Pointer<Utf16> directory,
  Int32 showCommand,
);
typedef _ShellExecute = int Function(
  int hwnd,
  Pointer<Utf16> operation,
  Pointer<Utf16> file,
  Pointer<Utf16> parameters,
  Pointer<Utf16> directory,
  int showCommand,
);

/// Opens a file, program or link with whatever Windows uses for it.
///
/// Calls the Windows shell directly. Never start `cmd`, `start`, or any other
/// console tool from the app: each one pops up its own terminal window.
/// Returns false when Windows has nothing to open [target] with.
bool openWithWindowsShell(String target, {String? workingDirectory}) {
  if (!Platform.isWindows) return false;
  final shellExecute = DynamicLibrary.open('shell32.dll')
      .lookupFunction<_ShellExecuteNative, _ShellExecute>('ShellExecuteW');
  final op = 'open'.toNativeUtf16();
  final file = target.toNativeUtf16();
  final dir = workingDirectory == null
      ? nullptr.cast<Utf16>()
      : workingDirectory.toNativeUtf16();
  try {
    const showNormal = 1;
    // Values above 32 mean success.
    return shellExecute(0, op, file, nullptr.cast<Utf16>(), dir, showNormal) > 32;
  } finally {
    malloc.free(op);
    malloc.free(file);
    if (dir != nullptr) malloc.free(dir);
  }
}
