import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/domain/models/page_drawing.dart';
import 'package:holyquran/ui/core/pages/page_camera.dart';
import 'package:holyquran/ui/core/pages/page_commands.dart';
import 'package:holyquran/ui/core/pages/page_highlight_painter.dart';
import 'package:holyquran/ui/core/pages/page_painter.dart';
import 'package:holyquran/ui/core/pages/page_picture.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';

import 'drawing_builder.dart';

// The camera that places a page: fitted by the window's orientation,
// magnified about the fingers up to 4x and no further, never moved past the
// page's edges, and the one reading of a point of the box that painting,
// selection and taps share.
// The page of these tests is 100 by 200 points.
const _page = Size(100, 200);

// The window is taken to be landscape when the box is wider than tall, as
// when the box is the window; a test of the two apart says [landscape].
PageCamera _camera(Size viewport, {bool? landscape}) =>
    PageCamera(pageSize: _page)
      ..fit(viewport, landscape: landscape ?? viewport.width > viewport.height);

void main() {
  group('fitting', () {
    test('a box taller than wide contains the page, centred', () {
      final camera = _camera(const Size(300, 300));

      expect(camera.fitted, const Size(150, 300));
      expect(camera.offset, const Offset(75, 0));
      expect(camera.zoom, 1);
      expect(camera.zoomed, isFalse);
    });

    test('a portrait box fitted by its width', () {
      final camera = _camera(const Size(100, 400));

      expect(camera.fitted, const Size(100, 200));
      expect(camera.offset, const Offset(0, 100));
    });

    test('a landscape window takes the page at the width of the box, '
        'from its top, and the page reaches below it', () {
      final camera = _camera(const Size(400, 300), landscape: true);

      expect(camera.fitted, const Size(400, 800));
      expect(camera.offset, Offset.zero);
      expect(camera.scale, 4);
    });

    test('a portrait window contains the page in a box wider than tall, '
        'centred', () {
      final camera = _camera(const Size(400, 300), landscape: false);

      expect(camera.fitted, const Size(150, 300));
      expect(camera.offset, const Offset(125, 0));
      expect(camera.scale, 1.5);
    });

    test('a landscape window fills the width even in a box taller than '
        'wide', () {
      final camera = _camera(const Size(300, 400), landscape: true);

      expect(camera.fitted, const Size(300, 600));
      expect(camera.offset, Offset.zero);
    });

    test('the window turning starts again at 1x though the box kept its '
        'size', () {
      final camera = _camera(const Size(400, 300), landscape: true)
        ..startGesture(const Offset(200, 150))
        ..updateGesture(const Offset(200, 150), 3);
      expect(camera.zoomed, isTrue);

      camera.fit(const Size(400, 300), landscape: false);

      expect(camera.zoom, 1);
      expect(camera.fitted, const Size(150, 300));
    });

    test('is drawn nowhere in a box with no area', () {
      final camera = _camera(Size.zero);

      expect(camera.scale, 0);
      expect(camera.unitsAt(const Offset(1, 1)), isNull);
    });

    test('a box that only changed in height keeps the magnification, as when '
        'the tab bar hides', () {
      final camera = _camera(const Size(400, 300))
        ..startGesture(const Offset(200, 150))
        ..updateGesture(const Offset(200, 150), 3);
      final zoom = camera.zoom;

      camera.fit(const Size(400, 360), landscape: true);

      expect(camera.zoom, zoom);
      expect(camera.zoomed, isTrue);
      // Still inside the page's edges.
      expect(camera.offset.dy, lessThanOrEqualTo(0));
      expect(
        camera.offset.dy + camera.fitted.height * zoom,
        greaterThanOrEqualTo(360),
      );
    });

    test('another box starts again at 1x', () {
      final camera = _camera(const Size(300, 300))
        ..startGesture(const Offset(150, 150))
        ..updateGesture(const Offset(150, 150), 3);
      expect(camera.zoomed, isTrue);

      camera.fit(const Size(400, 300), landscape: true);

      expect(camera.zoom, 1);
      expect(camera.offset, Offset.zero);
    });
  });

  group('magnifying', () {
    test('about the fingers: the point under them stays under them', () {
      final camera = _camera(const Size(400, 300));
      const focal = Offset(300, 150);
      final under = camera.toPage(focal);

      camera
        ..startGesture(focal)
        ..updateGesture(focal, 2);

      expect(camera.zoom, 2);
      expect(camera.toPage(focal).dx, closeTo(under.dx, 1e-9));
      expect(camera.toPage(focal).dy, closeTo(under.dy, 1e-9));
    });

    test('up to 4x, however far the fingers spread', () {
      final camera = _camera(const Size(300, 300))
        ..startGesture(const Offset(150, 150))
        ..updateGesture(const Offset(150, 150), 9);

      expect(camera.zoom, 4);
    });

    test('never below 1x', () {
      final camera = _camera(const Size(300, 300))
        ..startGesture(const Offset(150, 150))
        ..updateGesture(const Offset(150, 150), 0.2);

      expect(camera.zoom, 1);
      expect(camera.zoomed, isFalse);
    });

    test('a magnified page is moved by the fingers, up to its edges', () {
      final camera = _camera(const Size(400, 300))
        ..startGesture(const Offset(200, 150))
        ..updateGesture(const Offset(200, 150), 2);
      final moved = camera.offset;

      camera
        ..startGesture(const Offset(150, 150))
        ..updateGesture(const Offset(110, 150), 1);
      expect(camera.offset, moved.translate(-40, 0));

      camera
        ..startGesture(const Offset(150, 150))
        ..updateGesture(const Offset(-5000, 5000), 1);
      // The right edge of the page is at the box's, the top at the box's.
      expect(camera.offset.dy, 0);
      expect(camera.offset.dx + camera.fitted.width * 2, 400);
    });

    test('a page that fills the box across is moved no further that way', () {
      final camera = _camera(const Size(300, 300))
        ..startGesture(const Offset(150, 150))
        ..updateGesture(const Offset(150, 150), 2);

      camera
        ..startGesture(const Offset(150, 150))
        ..updateGesture(const Offset(100, 150), 1);

      // 100 points of 1.5 pixels, at 2x, is 300 pixels, the box's width.
      expect(camera.offset.dx, 0);
    });

    test('an axis the magnified page does not fill leaves it centred', () {
      final camera = _camera(const Size(300, 300))
        ..startGesture(const Offset(150, 150))
        ..updateGesture(const Offset(150, 150), 1.1);

      // 150 * 1.1 = 165 of 300 wide.
      expect(camera.offset.dx, closeTo((300 - 165) / 2, 1e-9));
    });

    test('resets to the fitted page', () {
      final camera = _camera(const Size(400, 300))
        ..startGesture(const Offset(200, 150))
        ..updateGesture(const Offset(200, 100), 3);
      var notified = 0;
      camera
        ..addListener(() => notified++)
        ..reset();

      expect(camera.zoom, 1);
      expect(camera.offset, Offset.zero);
      expect(notified, 1);

      camera.reset();
      expect(notified, 1);
    });
  });

  group('scrolling a page taller than its box', () {
    test('moves it vertically, not past either end, and not sideways', () {
      final camera = _camera(const Size(400, 300))
        ..startGesture(const Offset(200, 150))
        ..updateGesture(const Offset(260, 100), 1);
      expect(camera.offset, const Offset(0, -50));

      camera
        ..startGesture(const Offset(200, 150))
        ..updateGesture(const Offset(200, -9000), 1);
      expect(camera.offset, const Offset(0, 300 - 800));

      camera
        ..startGesture(const Offset(200, 150))
        ..updateGesture(const Offset(200, 9000), 1);
      expect(camera.offset, Offset.zero);
    });
  });

  group('reading a point', () {
    test('as a point of the page in its own units, y up', () {
      final camera = _camera(const Size(300, 300));

      // The page's top-left corner, 75 right of the box's, in a box where a
      // point is 1.5 pixels: 10 points in and 20 down is 15 and 30 pixels.
      final units = camera.unitsAt(const Offset(75 + 15, 30));

      expect(units, (x: 10000, y: (200 - 20) * 1000));
    });

    test('is null off the page', () {
      final camera = _camera(const Size(300, 300));

      expect(camera.unitsAt(const Offset(74, 100)), isNull);
      expect(camera.unitsAt(const Offset(226, 100)), isNull);
      expect(camera.unitsAt(const Offset(150, 300)), isNull);
    });

    test('agrees with where a rectangle is drawn, at every magnification', () {
      final camera = _camera(const Size(300, 300));
      const box = PageBox(
        left: 20000,
        right: 60000,
        top: 150000,
        bottom: 120000,
      );

      for (final spread in [1.0, 2.5, 4.0]) {
        camera
          ..startGesture(const Offset(100, 200))
          ..updateGesture(const Offset(120, 180), spread);
        final rect = camera.rectOf(box);

        // A point just inside each corner reads back as inside the box.
        for (final corner in [
          rect.topLeft + const Offset(0.01, 0.01),
          rect.bottomRight - const Offset(0.01, 0.01),
        ]) {
          final units = camera.unitsAt(corner)!;
          expect(box.contains(units.x, units.y), isTrue, reason: '$spread');
        }
        expect(rect.width, closeTo(40 * camera.scale, 1e-9));
        expect(rect.height, closeTo(30 * camera.scale, 1e-9));
      }
    });
  });

  group('painting', () {
    const ink = Color(0xFF112233);
    const clear = Color(0x00000000);

    // A 10 by 10 square at the page's bottom-left (the drawing's y is up),
    // drawn into a 200 by 200 box at 4x through the painter.
    Future<Color Function(int x, int y)> paintZoomed(
      WidgetTester tester,
    ) async {
      const page = Size(100, 100);
      final picture = recordPage(
        interpretPage(
          (DrawingBuilder()
                ..re(0, 0, 10, 10)
                ..fill(PageFill.ink))
              .build(),
        ),
        pageSize: page,
        ink: ink,
        ground: const Color(0xFFEEDDCC),
      );
      final camera = PageCamera(pageSize: page)
        ..fit(const Size(100, 100), landscape: false);
      // Magnify about the bottom-left corner of the page.
      camera
        ..startGesture(const Offset(0, 100))
        ..updateGesture(const Offset(0, 100), 4);
      final recorder = PictureRecorder();
      PagePainter(
        picture: picture,
        camera: camera,
      ).paint(Canvas(recorder), const Size(100, 100));
      final data = (await tester.runAsync(() async {
        final image = await recorder.endRecording().toImage(100, 100);
        return image.toByteData();
      }))!;
      return (int x, int y) => pixelAt(data, 100, x, y);
    }

    testWidgets('is sharp when magnified: the square is 40 pixels, with an '
        'edge one pixel wide, because the canvas is scaled and no picture '
        'of the page is', (tester) async {
      final at = await paintZoomed(tester);

      // The 10-point square covers 40 pixels from the left and from the
      // bottom of the box, and nothing past them.
      expect(at(0, 99), ink);
      expect(at(39, 60), ink);
      expect(at(40, 60), clear);
      expect(at(20, 60), ink);
      expect(at(20, 59), clear);
    });

    test('repaints for a box it was not drawn for', () {
      final camera = _camera(const Size(300, 300));
      final recorder = PictureRecorder();
      Canvas(recorder);
      final picture = recorder.endRecording();
      final before = PagePainter(picture: picture, camera: camera);
      camera.fit(const Size(400, 300), landscape: true);
      final after = PagePainter(picture: picture, camera: camera);

      expect(after.shouldRepaint(before), isTrue);
      expect(
        PagePainter(picture: picture, camera: camera).shouldRepaint(after),
        isFalse,
      );
    });

    test('the selection is painted where the span lies, through the same '
        'camera', () {
      final camera = _camera(const Size(300, 300));
      const box = PageBox(
        left: 20000,
        right: 60000,
        top: 150000,
        bottom: 120000,
      );
      final painter = PageSelectionPainter(
        camera: camera,
        boxes: const [box],
        colors: AppColors.paper,
      );

      expect(painter.rects.single, camera.rectOf(box));
      camera
        ..startGesture(const Offset(150, 150))
        ..updateGesture(const Offset(150, 150), 2);
      expect(painter.rects.single, camera.rectOf(box));
    });
  });
}
