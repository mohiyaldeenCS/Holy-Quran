import 'dart:ui';

import 'package:flutter/rendering.dart';

/// Draws a recorded page (`recordPage`) scaled to fill the box it is given,
/// which keeps the page's proportions. It repaints only for another picture
/// or page size.
final class PagePainter extends CustomPainter {
  const PagePainter({required this.picture, required this.pageSize});

  final Picture picture;
  final Size pageSize;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / pageSize.width;
    canvas
      ..scale(scale)
      ..drawPicture(picture);
  }

  @override
  bool shouldRepaint(PagePainter oldDelegate) =>
      oldDelegate.picture != picture || oldDelegate.pageSize != pageSize;
}
