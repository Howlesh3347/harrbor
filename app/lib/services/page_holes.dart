import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Holes in server apps, which Windows draws on top of Harrbor. Harrbor's own
/// controls show through them and take the mouse there. Elsewhere Harrbor is on
/// top anyway, and this does nothing.
class PageHoles {
  PageHoles._();

  static const MethodChannel _channel =
      MethodChannel('com.harrbor.harrbor_app/window');

  static final Map<String, RRect> _holes = {};

  @visibleForTesting
  static Map<String, RRect> get open => Map.unmodifiable(_holes);

  /// Opens a hole at [place] (null closes it), measured in Harrbor's window.
  static void set(String name, RRect? place) {
    if (_holes[name] == place) return;
    if (place == null) {
      _holes.remove(name);
    } else {
      _holes[name] = place;
    }
    refresh();
  }

  static const MethodChannel _android =
      MethodChannel('com.harrbor.harrbor_app/updater');

  /// Android takes a swipe from the edge as Back. [place] is left out of that,
  /// so the tab of a full-screen app can be dragged.
  static void keepBackAwayFrom(Rect? place) {
    if (!Platform.isAndroid) return;
    final scale =
        WidgetsBinding.instance.platformDispatcher.views.first.devicePixelRatio;
    unawaited(_android.invokeMethod<void>('keepBackAwayFrom', {
      'place': place == null
          ? null
          : [
              for (final side in [place.left, place.top, place.right, place.bottom])
                (side * scale).round(),
            ],
    }).catchError((Object _) {}));
  }

  /// Cuts them again, for a page that has just appeared.
  static void refresh() {
    if (!Platform.isWindows) return;
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final scale = view.devicePixelRatio;
    final numbers = <int>[
      for (final h in _holes.values) ...[
        (h.left * scale).round(),
        (h.top * scale).round(),
        (h.right * scale).round(),
        (h.bottom * scale).round(),
        (h.tlRadiusX * scale).round(),
      ],
    ];
    unawaited(
      _channel
          .invokeMethod<void>('holes', Int32List.fromList(numbers))
          .catchError((Object _) {}),
    );
  }
}
