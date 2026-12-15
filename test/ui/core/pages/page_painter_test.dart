import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/page_drawing.dart';
import 'package:holyquran/domain/models/page_operator.dart';
import 'package:holyquran/ui/core/pages/page_commands.dart';
import 'package:holyquran/ui/core/pages/page_picture.dart';
import 'package:holyquran/ui/core/theme/tokens.g.dart';

import 'drawing_builder.dart';

// The painter over hand-made drawings of made-up shapes: every operator the
// format allows is drawn as PDF's model says, ink in the theme's quran-ink and
// white in its ground. Pages are 100 by 100 points; PDF's y runs up, the
// screen's down, so a point (x, y) is the pixel (x, 99 - y) at one pixel a
// point.
const _page = Size(100, 100);
const _clear = Color(0x00000000);

// The pixel of the point (x, y) of the drawing's space, its centre.
(int, int) _at(int x, int y) => (x, 99 - y);

/// What a painted page holds: [at] reads a point of the drawing's space,
/// [onScreen] a pixel.
typedef _Painted = ({
  Color Function(int x, int y) at,
  Color Function(int x, int y) onScreen,
});

Future<Color Function(int x, int y)> _paint(
  WidgetTester tester,
  DrawingBuilder drawing, {
  Color ink = const Color(0xFF112233),
  Color ground = const Color(0xFFEEDDCC),
}) async => (await _painted(tester, drawing, ink: ink, ground: ground)).at;

Future<_Painted> _painted(
  WidgetTester tester,
  DrawingBuilder drawing, {
  Color ink = const Color(0xFF112233),
  Color ground = const Color(0xFFEEDDCC),
}) async {
  final picture = recordPage(
    interpretPage(drawing.build()),
    pageSize: _page,
    ink: ink,
    ground: ground,
  );
  final data = (await tester.runAsync(() async {
    final image = await picture.toImage(100, 100);
    return image.toByteData();
  }))!;
  return (
    at: (int x, int y) {
      final (px, py) = _at(x, y);
      return pixelAt(data, 100, px, py);
    },
    onScreen: (int x, int y) => pixelAt(data, 100, x, y),
  );
}

void main() {
  const ink = PageFill.ink;
  const white = PageFill.white;

  group('colour', () {
    testWidgets('an ink fill is the theme\'s quran-ink and a white fill its '
        'ground, in each of the four themes', (tester) async {
      for (final colors in AppColors.byId.values) {
        final at = await _paint(
          tester,
          DrawingBuilder()
            ..re(10, 10, 60, 60)
            ..fill(ink)
            ..re(30, 30, 20, 20)
            ..fill(white),
          ink: colors.quranInk,
          ground: colors.ground,
        );

        expect(at(15, 15), colors.quranInk);
        expect(at(40, 40), colors.ground);
        expect(at(85, 85), _clear);
      }
    });

    testWidgets('colour operators change nothing: only the fill kind decides '
        'the colour', (tester) async {
      final at = await _paint(
        tester,
        DrawingBuilder()
          ..k(0, 1, 1, 0)
          ..re(10, 10, 30, 30)
          ..fill(ink),
      );

      expect(at(20, 20), const Color(0xFF112233));
    });
  });

  group('shapes', () {
    testWidgets('the page is turned over: y runs up from the bottom', (
      tester,
    ) async {
      final painted = await _painted(
        tester,
        DrawingBuilder()
          ..re(0, 0, 20, 20)
          ..fill(ink),
      );

      expect(painted.onScreen(10, 90), const Color(0xFF112233));
      expect(painted.onScreen(10, 10), _clear);
    });

    testWidgets('f fills non-zero and f* even-odd', (tester) async {
      DrawingBuilder twoSquares({required bool evenOdd}) => DrawingBuilder()
        ..re(10, 10, 60, 60)
        ..re(30, 30, 20, 20)
        ..fill(ink, evenOdd: evenOdd);

      final nonZero = await _paint(tester, twoSquares(evenOdd: false));
      final evenOdd = await _paint(tester, twoSquares(evenOdd: true));

      expect(nonZero(40, 40), const Color(0xFF112233));
      expect(evenOdd(40, 40), _clear);
      expect(evenOdd(15, 15), const Color(0xFF112233));
    });

    testWidgets('a path of m, l, c and h is filled', (tester) async {
      final at = await _paint(
        tester,
        DrawingBuilder()
          ..m(10, 10)
          ..l(60, 10)
          ..path(PageOperator.c, [90, 10, 90, 60, 60, 60])
          ..l(10, 60)
          ..h()
          ..fill(ink),
      );

      expect(at(50, 35), const Color(0xFF112233));
      expect(at(95, 35), _clear);
    });

    testWidgets('v takes the current point as its first control point', (
      tester,
    ) async {
      final at = await _paint(
        tester,
        DrawingBuilder()
          ..m(10, 10)
          ..path(PageOperator.v, [60, 10, 60, 60])
          ..h()
          ..fill(ink),
      );

      expect(at(35, 25), const Color(0xFF112233));
      expect(at(35, 8), _clear);
    });

    testWidgets('y takes the end point as its second control point', (
      tester,
    ) async {
      final at = await _paint(
        tester,
        DrawingBuilder()
          ..m(10, 10)
          ..path(PageOperator.y, [10, 60, 60, 60])
          ..h()
          ..fill(ink),
      );

      expect(at(35, 45), const Color(0xFF112233));
      expect(at(35, 58), _clear);
    });

    testWidgets('an l after re goes on from the rectangle\'s first corner', (
      tester,
    ) async {
      // re 40 40 20 20, then a line to (40, 90) closes a triangle on the
      // corner (40, 40), not on the rectangle's far corner.
      final at = await _paint(
        tester,
        DrawingBuilder()
          ..re(40, 40, 20, 20)
          ..l(40, 90)
          ..l(30, 60)
          ..h()
          ..fill(ink),
      );

      expect(at(45, 45), const Color(0xFF112233));
      expect(at(35, 60), const Color(0xFF112233));
      expect(at(60, 80), _clear);
    });
  });

  group('graphics state', () {
    testWidgets('W n clips what is painted until the matching Q', (
      tester,
    ) async {
      final at = await _paint(
        tester,
        DrawingBuilder()
          ..q()
          ..re(20, 20, 30, 30)
          ..clip()
          ..n()
          ..re(0, 0, 100, 100)
          ..fill(ink)
          ..restore()
          ..re(60, 60, 20, 20)
          ..fill(ink),
      );

      expect(at(30, 30), const Color(0xFF112233));
      expect(at(10, 10), _clear);
      expect(at(70, 70), const Color(0xFF112233));
    });

    testWidgets('W before a painting operator clips what follows', (
      tester,
    ) async {
      final at = await _paint(
        tester,
        DrawingBuilder()
          ..re(20, 20, 30, 30)
          ..clip()
          ..fill(white)
          ..re(0, 0, 100, 100)
          ..fill(ink),
      );

      expect(at(30, 30), const Color(0xFF112233));
      expect(at(10, 10), _clear);
    });

    testWidgets('cm moves what follows, and Q puts the matrix back', (
      tester,
    ) async {
      final at = await _paint(
        tester,
        DrawingBuilder()
          ..q()
          ..cm([2, 0, 0, 2, 10, 10])
          ..re(0, 0, 10, 10)
          ..fill(ink)
          ..restore()
          ..re(60, 60, 10, 10)
          ..fill(ink),
      );

      expect(at(25, 25), const Color(0xFF112233));
      expect(at(35, 35), _clear);
      expect(at(65, 65), const Color(0xFF112233));
    });

    testWidgets('cm orders its numbers as PDF does: x\' = ax + cy + e', (
      tester,
    ) async {
      final at = await _paint(
        tester,
        DrawingBuilder()
          ..cm([1, 0, 1, 1, 0, 0])
          ..re(10, 10, 10, 10)
          ..fill(ink),
      );

      // The square is sheared to the right by its height.
      expect(at(30, 15), const Color(0xFF112233));
      expect(at(15, 15), _clear);
    });

    testWidgets('BX applies its matrix and clips to its box, and EX ends '
        'both', (tester) async {
      final at = await _paint(
        tester,
        DrawingBuilder()
          ..bx([1, 0, 0, 1, 20, 20], [0, 0, 30, 30])
          ..re(0, 0, 100, 100)
          ..fill(ink)
          ..ex()
          ..re(80, 80, 10, 10)
          ..fill(ink),
      );

      expect(at(30, 30), const Color(0xFF112233));
      expect(at(60, 60), _clear);
      expect(at(10, 10), _clear);
      expect(at(85, 85), const Color(0xFF112233));
    });

    testWidgets('a Q with no q before it does nothing', (tester) async {
      final at = await _paint(
        tester,
        DrawingBuilder()
          ..restore()
          ..re(10, 10, 20, 20)
          ..fill(ink),
      );

      expect(at(20, 20), const Color(0xFF112233));
    });
  });

  group('forms', () {
    testWidgets('a Q inside a form with no q of its own does not undo the '
        'form\'s matrix and clip', (tester) async {
      final at = await _paint(
        tester,
        DrawingBuilder()
          ..bx([1, 0, 0, 1, 20, 20], [0, 0, 30, 30])
          ..restore()
          ..re(0, 0, 100, 100)
          ..fill(ink)
          ..ex(),
      );

      expect(at(30, 30), const Color(0xFF112233));
      expect(at(10, 10), _clear);
      expect(at(60, 60), _clear);
    });

    testWidgets('a q left open inside a form is undone at its end', (
      tester,
    ) async {
      final at = await _paint(
        tester,
        DrawingBuilder()
          ..bx([1, 0, 0, 1, 0, 0], [0, 0, 50, 50])
          ..q()
          ..cm([2, 0, 0, 2, 0, 0])
          ..ex()
          ..re(60, 60, 10, 10)
          ..fill(ink),
      );

      expect(at(65, 65), const Color(0xFF112233));
    });
  });

  group('image masks', () {
    testWidgets('a mask paints where the sample is 0, over the unit square, '
        'its first row on top', (tester) async {
      final at = await _paint(
        tester,
        DrawingBuilder()
          ..q()
          ..cm([40, 0, 0, 40, 10, 10])
          ..mask(['10', '01'], kind: ink)
          ..restore(),
      );

      // Row 0 is the top: its sample 1 is left unpainted, its 0 painted.
      expect(at(20, 40), _clear);
      expect(at(40, 40), const Color(0xFF112233));
      expect(at(20, 20), const Color(0xFF112233));
      expect(at(40, 20), _clear);
    });

    testWidgets('a Decode of 1 0 reads the samples the other way', (
      tester,
    ) async {
      final at = await _paint(
        tester,
        DrawingBuilder()
          ..cm([40, 0, 0, 40, 10, 10])
          ..mask(['10', '01'], decode: [1, 0], kind: white),
      );

      expect(at(20, 40), const Color(0xFFEEDDCC));
      expect(at(40, 40), _clear);
    });

    testWidgets('a mask is painted in the fill of its kind', (tester) async {
      final at = await _paint(
        tester,
        DrawingBuilder()
          ..cm([40, 0, 0, 40, 10, 10])
          ..mask(['0'], kind: white),
      );

      expect(at(30, 30), const Color(0xFFEEDDCC));
    });
  });

  group('refusals', () {
    test('an operator outside the format is refused', () {
      final drawing = (DrawingBuilder()..op(PageOperator.sUpper)).build();

      expect(() => interpretPage(drawing), throwsA(isA<PageDrawingRefused>()));
    });

    test('a painted operator with no fill kind is refused', () {
      final drawing =
          (DrawingBuilder()
                ..re(0, 0, 10, 10)
                ..fill(PageFill.none))
              .build();

      expect(() => interpretPage(drawing), throwsA(isA<PageDrawingRefused>()));
    });

    test('operands that do not add up are refused, never drawn in part', () {
      final drawing =
          (DrawingBuilder()
                ..re(0, 0, 10, 10)
                ..fill(ink)
                ..path(PageOperator.m, [1, 2, 3, 4]))
              .build();

      expect(() => interpretPage(drawing), throwsA(isA<PageDrawingRefused>()));
    });

    test('an EX with no BX is refused', () {
      final drawing = (DrawingBuilder()..ex()).build();

      expect(() => interpretPage(drawing), throwsA(isA<PageDrawingRefused>()));
    });

    test('an operator with too few operands is refused, not thrown as a '
        'range error', () {
      final drawing = (DrawingBuilder()..op(PageOperator.m)).build();

      expect(() => interpretPage(drawing), throwsA(isA<PageDrawingRefused>()));
    });

    test('a fill kind outside the three is refused', () {
      final built =
          (DrawingBuilder()
                ..re(0, 0, 10, 10)
                ..fill(ink))
              .build();
      final drawing = PageDrawing(
        page: 1,
        operators: built.operators,
        coordinates: built.coordinates,
        decimalDigits: built.decimalDigits,
        decimalPlaces: built.decimalPlaces,
        arguments: built.arguments,
        names: built.names,
        images: built.images,
        fills: Uint8List.fromList([7, 7]),
      );

      expect(() => interpretPage(drawing), throwsA(isA<PageDrawingRefused>()));
    });

    test('a mask with a Decode of one number is refused', () {
      final drawing = (DrawingBuilder()..mask(['0'], decode: [1], kind: ink))
          .build();

      expect(() => interpretPage(drawing), throwsA(isA<PageDrawingRefused>()));
    });

    test('LY and REF, which the decoder expands, are refused', () {
      for (final op in [PageOperator.ly, PageOperator.ref]) {
        final drawing = (DrawingBuilder()..op(op)).build();

        expect(
          () => interpretPage(drawing),
          throwsA(isA<PageDrawingRefused>()),
        );
      }
    });
  });
}
