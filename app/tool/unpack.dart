import 'package:archive/archive_io.dart';

/// Unpacks a release zip the way the in-app updater does. Used by
/// tests/windows_update_e2e.ps1: `dart run tool/unpack.dart <zip> <folder>`.
Future<void> main(List<String> args) => extractFileToDisk(args[0], args[1]);
