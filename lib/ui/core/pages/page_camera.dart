import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/ui/core/metrics/page_reader_metrics.dart';
import 'package:holyquran/ui/core/pages/page_units.dart';

/// Where a page lies in the box that shows it, and how far it is magnified
/// (`RD-07`, `RD-10`): the one transform the painter, the selection and a
/// tap's reading share, so that all three agree at every magnification.
///
/// At 1x the page is fitted, by the window's orientation and not by the
/// proportions of the box, which the screen's chrome and the page's foot
/// change. In a landscape window it fills the width and reaches below the box
/// when it is taller, to be scrolled: that keeps the 15 lines at the size the
/// width allows, where fitting the height would draw them smaller than they
/// are held in portrait. In a portrait window it is contained, centred, so
/// that at 1x it lies wholly inside its box, even in a box wider than tall.
/// Pinching magnifies about the fingers, up to [PageReaderMetrics.maxZoom], and
/// dragging moves the page, never past its edges: an axis the magnified page
/// does not fill leaves it centred.
///
/// The picture is vector and is drawn through this transform on the canvas,
/// so it is as sharp at 4x as at 1x.
final class PageCamera extends ChangeNotifier {
  PageCamera({required this.pageSize});

  /// The page's size in points, the space the picture is recorded in.
  final Size pageSize;

  Size _viewport = Size.zero;
  bool _landscape = false;
  double _zoom = PageReaderMetrics.minZoom;
  Offset _offset = Offset.zero;
  double _startZoom = PageReaderMetrics.minZoom;
  Offset _anchor = Offset.zero;
  int _revision = 0;

  /// The box the page is shown in.
  Size get viewport => _viewport;

  /// Counts the times the box changed, which a painter drawn for the box
  /// before cannot see.
  int get revision => _revision;

  /// How many times the fitted page is magnified, 1 to the maximum.
  double get zoom => _zoom;

  bool get zoomed =>
      _zoom > PageReaderMetrics.minZoom + PageReaderMetrics.zoomTolerance;

  /// Where the page's top-left corner is, in the box.
  Offset get offset => _offset;

  /// The page fitted, in pixels, at 1x.
  Size get fitted {
    final scale = _fitScale;
    // A product of a quotient can overshoot the box by a rounding error.
    return Size(
      math.min(pageSize.width * scale, _viewport.width),
      pageSize.height * scale,
    );
  }

  /// Pixels to a point of the page, at the magnification now.
  double get scale => _fitScale * _zoom;

  double get _fitScale {
    if (_viewport.isEmpty || pageSize.isEmpty) return 0;
    final width = _viewport.width / pageSize.width;
    if (_landscape) return width;
    return math.min(width, _viewport.height / pageSize.height);
  }

  /// Shows the page fitted in a box of [viewport] in a window that is
  /// [landscape] or not. A box that turned (another width, or the other
  /// orientation) starts again at 1x; one that only grew or shrank in height,
  /// as when the shell's tab bar hides, keeps the magnification and the page
  /// where it is, within its edges. Called while building, so it notifies no
  /// one: the painter is told by [revision].
  void fit(Size viewport, {required bool landscape}) {
    if (viewport == _viewport && landscape == _landscape) return;
    final turned = viewport.width != _viewport.width || landscape != _landscape;
    _viewport = viewport;
    _landscape = landscape;
    _revision++;
    if (turned) _zoom = PageReaderMetrics.minZoom;
    _offset = _placed(turned ? Offset.zero : _offset);
  }

  /// Back to the page fitted, as when it was turned to.
  void reset() {
    final offset = _placed(Offset.zero, zoom: PageReaderMetrics.minZoom);
    if (_zoom == PageReaderMetrics.minZoom && offset == _offset) return;
    _zoom = PageReaderMetrics.minZoom;
    _offset = offset;
    notifyListeners();
  }

  /// A point of the box as a point of the page, in points, y down from the
  /// top of the page.
  Offset toPage(Offset point) {
    final scale = this.scale;
    return scale == 0 ? Offset.zero : (point - _offset) / scale;
  }

  /// A point of the page, in points, y down, as a point of the box.
  Offset fromPage(Offset point) => _offset + point * scale;

  /// [box], which is in the drawing's own units (y up), as a rectangle of the
  /// box.
  Rect rectOf(PageBox box) {
    Offset corner(int x, int y) => fromPage(
      Offset(x / pageUnitsPerPoint, pageSize.height - y / pageUnitsPerPoint),
    );
    return Rect.fromPoints(
      corner(box.left, box.top),
      corner(box.right, box.bottom),
    );
  }

  /// [point] of the box as a point of the drawing's own units, or null when
  /// it is off the page.
  ({int x, int y})? unitsAt(Offset point) {
    if (scale == 0) return null;
    final page = toPage(point);
    if (page.dx < 0 ||
        page.dy < 0 ||
        page.dx >= pageSize.width ||
        page.dy >= pageSize.height) {
      return null;
    }
    return (
      x: (page.dx * pageUnitsPerPoint).floor(),
      y: ((pageSize.height - page.dy) * pageUnitsPerPoint).ceil(),
    );
  }

  /// Fingers touched the box at [focal]: what is under them stays under them
  /// as they move and spread.
  void startGesture(Offset focal) {
    _startZoom = _zoom;
    _anchor = toPage(focal);
  }

  /// The fingers are now at [focal], [spread] times as far apart as when
  /// they started.
  void updateGesture(Offset focal, double spread) {
    final zoom = (_startZoom * spread).clamp(
      PageReaderMetrics.minZoom,
      PageReaderMetrics.maxZoom,
    );
    final fitScale = _fitScale;
    if (fitScale == 0) return;
    final offset = _placed(focal - _anchor * (fitScale * zoom), zoom: zoom);
    if (zoom == _zoom && offset == _offset) return;
    _zoom = zoom;
    _offset = offset;
    notifyListeners();
  }

  // [wanted] kept inside what the page allows: on an axis that the page at
  // [zoom] fills, no further than its edges; on one it does not, centred.
  Offset _placed(Offset wanted, {double? zoom}) {
    final scale = _fitScale * (zoom ?? _zoom);
    double axis(double wanted, double page, double box) {
      final length = page * scale;
      return length <= box
          ? (box - length) / 2
          : wanted.clamp(box - length, 0).toDouble();
    }

    return Offset(
      axis(wanted.dx, pageSize.width, _viewport.width),
      axis(wanted.dy, pageSize.height, _viewport.height),
    );
  }
}
