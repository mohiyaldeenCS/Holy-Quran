import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/ui/core/pages/page_camera.dart';
import 'package:holyquran/ui/core/reader/highlight_painter.dart';
import 'package:holyquran/ui/core/reader/highlight_shapes.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';

/// The selected ayah of a page (`selection`, `selection-line`, a thin
/// frame), painted from the rectangles of its span through the page's own
/// [camera], so it lies on the ayah at every magnification. It is painted
/// behind the page, which it never alters, and with the surah reader's
/// highlight.
final class PageSelectionPainter extends CustomPainter {
  PageSelectionPainter({
    required this.camera,
    required this.boxes,
    required this.colors,
  }) : revision = camera.revision,
       super(repaint: camera);

  final PageCamera camera;

  /// The ayah's rectangles on the page, in the drawing's own units.
  final List<PageBox> boxes;
  final AppColors colors;
  final int revision;

  /// Where the rectangles lie in the box now.
  List<Rect> get rects => [for (final box in boxes) camera.rectOf(box)];

  @override
  void paint(Canvas canvas, Size size) {
    if (boxes.isEmpty) return;
    canvas.clipRect(Offset.zero & size);
    HighlightPainter([
      for (final rect in rects) (kind: HighlightKind.selectedAyah, rect: rect),
    ], colors).paint(canvas, size);
  }

  @override
  bool shouldRepaint(PageSelectionPainter oldDelegate) =>
      oldDelegate.camera != camera ||
      oldDelegate.revision != revision ||
      oldDelegate.colors != colors ||
      !listEquals(oldDelegate.boxes, boxes);
}
