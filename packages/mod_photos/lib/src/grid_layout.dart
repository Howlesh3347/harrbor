import 'dart:math' as math;
import 'dart:ui';

import 'library.dart';
import 'photos_prefs.dart';

const _months = [
  'January', 'February', 'March', 'April', 'May', 'June', 'July', //
  'August', 'September', 'October', 'November', 'December',
];
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String monthOf(DateTime when) => '${_months[when.month - 1]} ${when.year}';

String dayOf(DateTime when) =>
    '${_days[when.weekday - 1]}, ${when.day} ${_months[when.month - 1]} ${when.year}';

/// Short enough to stand between buttons on a phone.
String shortDayOf(DateTime when) =>
    '${when.day} ${_months[when.month - 1].substring(0, 3)} ${when.year}';

String timeOf(DateTime when) =>
    '${'${when.hour}'.padLeft(2, '0')}:${'${when.minute}'.padLeft(2, '0')}';

/// A row of pictures, or the date above them.
class GridRow {
  const GridRow.pictures(this.top, this.height, this.first, this.lefts, this.widths) : title = null;

  const GridRow.date(this.top, this.height, this.first, String this.title)
      : lefts = const [],
        widths = const [];

  final double top;
  final double height;

  /// The first picture in it, or below the date.
  final int first;
  final List<double> lefts;
  final List<double> widths;
  final String? title;

  int get count => widths.length;
}

/// Where every picture is: in its own shape, rows filled from side to side.
class GridLayout {
  GridLayout._(this.rows, this.height, this._rowOf);

  factory GridLayout(
    List<Picture> pictures, {
    required double width,
    required double rowHeight,
    double gap = 2,
    PhotoDates dates = PhotoDates.auto,
  }) {
    final rows = <GridRow>[];
    final rowOf = List<int>.filled(pictures.length, 0);
    var top = 0.0;
    final byDay = dates == PhotoDates.day || (dates == PhotoDates.auto && rowHeight >= smallest);
    final dated = dates != PhotoDates.none;
    final dateHeight = byDay ? 44.0 : 36.0;
    bool together(DateTime a, DateTime b) =>
        !dated ||
        a.year == b.year && a.month == b.month && (!byDay || a.day == b.day);
    // Very long pictures are cut in the grid, or one would fill a whole row.
    double shape(int n) => pictures[n].ratio.clamp(0.45, 2.6);

    var n = 0;
    while (n < pictures.length) {
      final when = pictures[n].when;
      var end = n;
      while (end < pictures.length && together(pictures[end].when, when)) {
        end++;
      }
      if (dated) {
        rows.add(GridRow.date(top, dateHeight, n, byDay ? dayOf(when) : monthOf(when)));
        top += dateHeight;
      }
      while (n < end) {
        // As many as bring the row closest to the wanted height.
        var sum = shape(n);
        var next = n + 1;
        double heightFor(double sum, int count) => (width - gap * (count - 1)) / sum;
        while (next < end) {
          final now = heightFor(sum, next - n);
          final then = heightFor(sum + shape(next), next - n + 1);
          if (now <= rowHeight || (now - rowHeight) < (rowHeight - then)) break;
          sum += shape(next);
          next++;
        }
        final full = heightFor(sum, next - n);
        // The last row of a day is not stretched.
        final height = next == end ? math.min(full, rowHeight) : full;
        final lefts = <double>[], widths = <double>[];
        var left = 0.0;
        for (var k = n; k < next; k++) {
          lefts.add(left);
          widths.add(shape(k) * height);
          left += shape(k) * height + gap;
          rowOf[k] = rows.length;
        }
        rows.add(GridRow.pictures(top, height + gap, n, lefts, widths));
        top += height + gap;
        n = next;
      }
    }
    return GridLayout._(rows, top, rowOf);
  }

  /// Below this height the dates are months instead of days.
  static const double smallest = 120;

  final List<GridRow> rows;
  final double height;
  final List<int> _rowOf;

  /// The row at [offset] from the top.
  int rowAt(double offset) {
    var low = 0, high = rows.length - 1;
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      if (rows[middle].top <= offset) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return low;
  }

  /// The picture closest to a point.
  int pictureAt(Offset point) {
    var row = rowAt(point.dy);
    if (rows[row].count == 0 && row + 1 < rows.length) row++;
    final r = rows[row];
    var n = 0;
    while (n + 1 < r.count && r.lefts[n + 1] <= point.dx) {
      n++;
    }
    return r.first + n;
  }

  Rect rectOf(int picture) {
    final row = rows[_rowOf[picture]];
    final n = picture - row.first;
    return Rect.fromLTWH(row.lefts[n], row.top, row.widths[n], row.height);
  }
}
