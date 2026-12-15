import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/ui/core/pages/page_camera.dart';
import 'package:holyquran/ui/core/reader/highlight_painter.dart';
import 'package:holyquran/ui/core/reader/highlight_shapes.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';

/// An ayah of a page painted as the surah reader paints it, from the
/// rectangles of its span through the page's own [camera], so it lies on the
/// ayah at every magnification. It is painted behind the page, which it never
/// alters. The two kinds are [PageSelectionPainter] and
/// [PageRecitationPainter].
abstract base class PageHighlightPainter extends CustomPainter {
  PageHighlightPainter({
    required this.camera,
    required this.boxes,
    required this.colors,
    required this.kind,
  }) : revision = camera.revision,
       super(repaint: camera);

  final PageCamera camera;

  /// The ayah's rectangles on the page, in the drawing's own units.
  final List<PageBox> boxes;
  final AppColors colors;
  final HighlightKind kind;
  final int revision;

  /// Where the rectangles lie in the box now.
  List<Rect> get rects => [for (final box in boxes) camera.rectOf(box)];

  @override
  void paint(Canvas canvas, Size size) {
    if (boxes.isEmpty) return;
    canvas.clipRect(Offset.zero & size);
    HighlightPainter([
      for (final rect in rects) (kind: kind, rect: rect),
    ], colors).paint(canvas, size);
  }

  @override
  bool shouldRepaint(PageHighlightPainter oldDelegate) =>
      oldDelegate.camera != camera ||
      oldDelegate.revision != revision ||
      oldDelegate.colors != colors ||
      oldDelegate.kind != kind ||
      !listEquals(oldDelegate.boxes, boxes);
}

/// The selected ayah of a page (`selection`, `selection-line`, a thin frame).
final class PageSelectionPainter extends PageHighlightPainter {
  PageSelectionPainter({
    required super.camera,
    required super.boxes,
    required super.colors,
  }) : super(kind: HighlightKind.selectedAyah);
}

/// The ayah being recited (`SY-01`, D-262): its whole span in `highlight-ayah`,
/// as the surah reader marks it, with no frame, which tells it from a
/// selection.
final class PageRecitationPainter extends PageHighlightPainter {
  PageRecitationPainter({
    required super.camera,
    required super.boxes,
    required super.colors,
  }) : super(kind: HighlightKind.recitedAyah);
}
