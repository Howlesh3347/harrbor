/// Helpers for Harrbor's golden screenshot tests.
///
/// Golden tests render screens at fixed phone, tablet and desktop sizes with
/// the real Inter font and icon font, so a button that no longer fits or a
/// box that shifts fails the build instead of reaching a release.
library;

import 'dart:io';

import 'package:flutter/services.dart';

/// Screen sizes every golden test renders at (logical pixels, 1x).
class HarrborGoldenSize {
  const HarrborGoldenSize(this.name, this.size);

  final String name;
  final Size size;

  static const phone = HarrborGoldenSize('phone', Size(390, 844));
  static const tablet = HarrborGoldenSize('tablet', Size(820, 1180));
  static const desktop = HarrborGoldenSize('desktop', Size(1440, 900));

  static const all = [phone, tablet, desktop];
}

bool _fontsLoaded = false;

/// Loads Inter and the Material icon font so goldens show real text and icons
/// instead of test placeholder boxes.
///
/// [repoRoot] is found by walking up from the current directory until
/// `app/assets/fonts/InterVariable.ttf` exists.
Future<void> loadHarrborTestFonts() async {
  if (_fontsLoaded) return;
  _fontsLoaded = true;

  final root = _findRepoRoot();
  if (root != null) {
    final inter = File('${root.path}/app/assets/fonts/InterVariable.ttf');
    // Logs use the system's monospace font, which the test machine lacks, so
    // Inter stands in for it to keep screenshots readable.
    for (final family in ['Inter', 'Consolas']) {
      final loader = FontLoader(family)
        ..addFont(inter.readAsBytes().then((b) => ByteData.sublistView(b)));
      await loader.load();
    }
  }

  final icons = _findMaterialIconsFont();
  if (icons != null) {
    final loader = FontLoader('MaterialIcons')
      ..addFont(icons.readAsBytes().then((b) => ByteData.sublistView(b)));
    await loader.load();
  }
}

File? _findMaterialIconsFont() {
  final candidates = <String>[];
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  if (flutterRoot != null) {
    candidates.add(
      '$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
  }
  // The decoupled material_ui package may ship the icon font itself.
  final config = File('${Directory.current.path}/.dart_tool/package_config.json');
  if (config.existsSync()) {
    final match = RegExp(r'"name":\s*"material_ui",\s*"rootUri":\s*"([^"]+)"')
        .firstMatch(config.readAsStringSync());
    if (match != null) {
      final uri = Uri.parse(match.group(1)!);
      final root = uri.isAbsolute
          ? uri.toFilePath()
          : '${Directory.current.path}/.dart_tool/${uri.path}';
      candidates.add('$root/fonts/MaterialIcons-Regular.otf');
      candidates.add('$root/lib/fonts/MaterialIcons-Regular.otf');
    }
  }
  for (final path in candidates) {
    final f = File(path);
    if (f.existsSync()) return f;
  }
  return null;
}

Directory? _findRepoRoot() {
  var dir = Directory.current.absolute;
  for (var i = 0; i < 6; i++) {
    if (File('${dir.path}/app/assets/fonts/InterVariable.ttf').existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) break;
    dir = parent;
  }
  return null;
}
