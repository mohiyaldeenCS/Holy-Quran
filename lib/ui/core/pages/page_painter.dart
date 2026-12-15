import 'dart:ui';

import 'package:flutter/rendering.dart';
import 'package:holyquran/ui/core/pages/page_camera.dart';

/// Draws a recorded page (`recordPage`) where the [camera] puts it: the
/// picture is replayed through the camera's scale and offset on the canvas,
/// so it is drawn at the size it is shown at and stays sharp when magnified.
/// It repaints when the camera moves, and for another picture or box.
final class PagePainter extends CustomPainter {
  PagePainter({required this.picture, required this.camera})
    : revision = camera.revision,
      super(repaint: camera);

  final Picture picture;
  final PageCamera camera;
  final int revision;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = camera.scale;
    if (scale == 0) return;
    canvas
      ..clipRect(Offset.zero & size)
      ..translate(camera.offset.dx, camera.offset.dy)
      ..scale(scale)
      ..drawPicture(picture);
  }

  @override
  bool shouldRepaint(PagePainter oldDelegate) =>
      oldDelegate.picture != picture ||
      oldDelegate.camera != camera ||
      oldDelegate.revision != revision;
}
