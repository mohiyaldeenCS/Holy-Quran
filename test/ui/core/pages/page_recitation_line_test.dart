import 'dart:ui';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/ui/core/pages/page_camera.dart';
import 'package:holyquran/ui/core/pages/page_highlight_painter.dart';
import 'package:holyquran/ui/core/reader/highlight_shapes.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';

import 'drawing_builder.dart';

// The recited ayah of a page (SY-01, AX-05, D-277): its background, and the
// line that does not rest on colour, 2 px of `highlight-word-line` along the
// bottom of each rectangle of its span, over a selection and at every zoom.
// The page is 200 points square in a box of 200 pixels, so one point is one
// pixel at 1x and four at 4x.
const _side = 200.0;
const _colors = AppColors.paper;
const _clear = Color(0x00000000);

// 5..30 by 5..15 points and 5..45 by 25..40: two lines of one span.
const _first = PageBox(left: 5000, right: 30000, top: 195000, bottom: 185000);
const _second = PageBox(left: 5000, right: 45000, top: 175000, bottom: 160000);

PageCamera _camera({double zoom = 1}) {
  final camera = PageCamera(pageSize: const Size(_side, _side))
    ..fit(const Size(_side, _side), landscape: false);
  if (zoom != 1) {
    camera
      ..startGesture(Offset.zero)
      ..updateGesture(Offset.zero, zoom);
  }
  return camera;
}

PageRecitationPainter _background(PageCamera camera, List<PageBox> boxes) =>
    PageRecitationPainter(camera: camera, boxes: boxes, colors: _colors);

PageSelectionPainter _selection(PageCamera camera, List<PageBox> boxes) =>
    PageSelectionPainter(camera: camera, boxes: boxes, colors: _colors);

PageRecitationLinePainter _line(PageCamera camera, List<PageBox> boxes) =>
    PageRecitationLinePainter(camera: camera, boxes: boxes, colors: _colors);

// The pixels of [painters] painted in order on one canvas, as the page's
// layers are.
Future<Color Function(int x, int y)> _paint(
  WidgetTester tester,
  List<CustomPainter> painters,
) async {
  final recorder = PictureRecorder();
  final canvas = Canvas(recorder);
  for (final painter in painters) {
    painter.paint(canvas, const Size(_side, _side));
  }
  final data = (await tester.runAsync(() async {
    final image = await recorder.endRecording().toImage(
      _side.toInt(),
      _side.toInt(),
    );
    return image.toByteData();
  }))!;
  return (int x, int y) => pixelAt(data, _side.toInt(), x, y);
}

void main() {
  for (final zoom in [1.0, 4.0]) {
    group('at ${zoom.toInt()}x', () {
      testWidgets('the line is 2 px along the bottom of every rectangle of '
          'the span, and nothing else', (tester) async {
        final camera = _camera(zoom: zoom);
        expect(camera.zoom, zoom);
        final at = await _paint(tester, [
          _line(camera, [_first, _second]),
        ]);

        for (final box in [_first, _second]) {
          final rect = camera.rectOf(box);
          final middle = ((rect.left + rect.right) / 2).floor();
          final bottom = rect.bottom.round();
          expect(at(middle, bottom - 1), _colors.highlightWordLine);
          expect(at(middle, bottom - 2), _colors.highlightWordLine);
          expect(at(middle, bottom - 3), _clear);
          expect(at(middle, bottom), _clear);
          expect(at(middle, rect.top.round() + 1), _clear);
        }
      });

      testWidgets('the line is cut to the span\'s corners', (tester) async {
        final camera = _camera(zoom: zoom);
        final at = await _paint(tester, [
          _line(camera, [_second]),
        ]);
        final rect = camera.rectOf(_second);

        expect(at(rect.left.round(), rect.bottom.round() - 1), _clear);
        expect(at(rect.right.round() - 1, rect.bottom.round() - 1), _clear);
        expect(
          at(rect.left.round() + 20, rect.bottom.round() - 1),
          _colors.highlightWordLine,
        );
      });

      testWidgets('the line is over the selection and the background is '
          'under it', (tester) async {
        final camera = _camera(zoom: zoom);
        final at = await _paint(tester, [
          _background(camera, [_first]),
          _selection(camera, [_first]),
          _line(camera, [_first]),
        ]);
        final rect = camera.rectOf(_first);
        final middle = ((rect.left + rect.right) / 2).floor();
        final bottom = rect.bottom.round();

        expect(at(middle, bottom - 1), _colors.highlightWordLine);
        expect(at(middle, bottom - 2), _colors.highlightWordLine);
        expect(at(middle, bottom - 3), _colors.selection);
      });
    });
  }

  testWidgets('the line is under the selection when painted before it, which '
      'is what the order of the layers prevents', (tester) async {
    final camera = _camera();
    final at = await _paint(tester, [
      _line(camera, [_first]),
      _selection(camera, [_first]),
    ]);
    final rect = camera.rectOf(_first);

    expect(
      at(((rect.left + rect.right) / 2).floor(), rect.bottom.round() - 1),
      isNot(_colors.highlightWordLine),
    );
  });

  testWidgets('nothing is painted when nothing is recited', (tester) async {
    final camera = _camera();
    final at = await _paint(tester, [
      _background(camera, []),
      _line(camera, []),
    ]);

    for (final y in [10, 14, 30, 35, 100]) {
      expect(at(20, y), _clear);
    }
  });

  test('the line is its own kind, over the selection', () {
    expect(_line(_camera(), [_first]).kind, HighlightKind.recitedLine);
    expect(
      HighlightKind.recitedLine.index,
      greaterThan(HighlightKind.selectedAyah.index),
    );
  });

  test('the layers repaint when their span changes', () {
    final camera = _camera();
    expect(
      _line(camera, [_second]).shouldRepaint(_line(camera, [_first])),
      isTrue,
    );
    expect(
      _line(camera, [_first]).shouldRepaint(_line(camera, [_first])),
      isFalse,
    );
  });
}
