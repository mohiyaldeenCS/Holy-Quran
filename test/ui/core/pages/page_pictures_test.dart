import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/page_drawing.dart';
import 'package:holyquran/domain/models/page_operator.dart';
import 'package:holyquran/ui/core/pages/page_pictures.dart';

import 'drawing_builder.dart';

// The cache of recorded pages: one picture per decoded drawing and pair of
// colours, let go of after the frame that replaces it.
const _size = Size(100, 100);
const _ink = Color(0xFF112233);
const _ground = Color(0xFFEEDDCC);

PageDrawing _drawing({int page = 1}) =>
    (DrawingBuilder()
          ..re(10, 10, 20, 20)
          ..fill(PageFill.ink))
        .build(page: page);

Picture? _of(
  PagePictures pictures,
  PageDrawing drawing, {
  Color ink = _ink,
  Color ground = _ground,
}) => pictures.of(drawing, pageSize: _size, ink: ink, ground: ground);

void main() {
  late PagePictures pictures;

  setUp(() => pictures = PagePictures());
  tearDown(() => pictures.dispose());

  testWidgets('records a drawing once: the same picture for every ask', (
    tester,
  ) async {
    final drawing = _drawing();

    final first = _of(pictures, drawing);

    expect(first, isNotNull);
    expect(identical(_of(pictures, drawing), first), isTrue);
  });

  testWidgets('records again for other theme colours, and lets the old '
      'picture go after the frame', (tester) async {
    final drawing = _drawing();
    final first = _of(pictures, drawing)!;

    final second = _of(
      pictures,
      drawing,
      ink: const Color(0xFFFFFFFF),
      ground: const Color(0xFF000000),
    )!;

    expect(identical(first, second), isFalse);
    expect(first.debugDisposed, isFalse);
    await tester.pump();
    expect(first.debugDisposed, isTrue);
    expect(second.debugDisposed, isFalse);
  });

  testWidgets('records again for a new drawing of the page', (tester) async {
    final first = _of(pictures, _drawing())!;

    final second = _of(pictures, _drawing())!;

    expect(identical(first, second), isFalse);
    await tester.pump();
    expect(first.debugDisposed, isTrue);
  });

  testWidgets('says null for a drawing the painter refuses, and remembers '
      'it', (tester) async {
    final refused = (DrawingBuilder()..op(PageOperator.sUpper)).build();

    expect(_of(pictures, refused), isNull);
    expect(_of(pictures, refused), isNull);
  });

  testWidgets('lets go of the pages it is not told to retain', (tester) async {
    final kept = _of(pictures, _drawing())!;
    final dropped = _of(pictures, _drawing(page: 2))!;

    pictures.retain({1});
    await tester.pump();

    expect(kept.debugDisposed, isFalse);
    expect(dropped.debugDisposed, isTrue);
  });

  testWidgets('lets go of every picture when it is disposed', (tester) async {
    final picture = _of(pictures, _drawing())!;

    pictures.dispose();

    expect(picture.debugDisposed, isTrue);
  });
}
