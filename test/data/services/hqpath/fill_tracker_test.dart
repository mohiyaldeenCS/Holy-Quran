import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/hqpath/hqpath.dart';
import 'package:holyquran/domain/models/page_drawing.dart';

import '../../../../testing/packs/hqpath_encoder.dart';
import 'hqpath_support.dart';

void main() {
  FlatDecimal d(int digits, [int places = 0]) => FlatDecimal(digits, places);
  FlatOp k(int c, int m, int y, int key, [int places = 0]) =>
      FlatOp('k', decimals: [d(c), d(m), d(y), d(key, places)]);
  FlatOp g(int digits, [int places = 0]) =>
      FlatOp('g', decimals: [d(digits, places)]);
  FlatOp scn(int digits, [int places = 0]) =>
      FlatOp('scn', decimals: [d(digits, places)]);
  const cs = FlatOp('cs', names: ['/CS0']);
  const f = FlatOp('f');
  const fStar = FlatOp('f*');
  const q = FlatOp('q');
  const restore = FlatOp('Q');
  final bx = FlatOp(
    'BX',
    names: const ['/Fm0'],
    decimals: [for (var i = 0; i < 10; i++) d(i)],
  );
  const ex = FlatOp('EX');
  final image = FlatOp(
    'DI',
    names: const ['/Im0'],
    ints: const [8, 1, 1, 1],
    bytes: Uint8List.fromList([1]),
  );

  List<PageFill> fillsOf(List<FlatOp> ops) {
    final drawing = decodePageDrawing(
      pageBlobOf([ops, [], [], [], []]),
      emptyTable,
      page: 1,
      pack: pack,
    );
    return [for (final fill in drawing.fills) PageFill.fromByte(fill)];
  }

  const ink = PageFill.ink;
  const white = PageFill.white;
  const none = PageFill.none;

  group('the fill of a painting operator', () {
    test('is ink before any colour is set', () {
      expect(fillsOf([f, fStar, image]), [ink, ink, ink]);
    });

    test('is none for every operator that paints nothing', () {
      expect(
        fillsOf([
          const FlatOp('m', path: [0, 0]),
          const FlatOp('l', path: [1, 1]),
          const FlatOp('h'),
          const FlatOp('W'),
          const FlatOp('n'),
          const FlatOp('re', path: [0, 0, 1, 1]),
          g(1),
        ]),
        everyElement(none),
      );
    });

    test('follows k: 0 0 0 1 is ink, 0 0 0 0 is white', () {
      expect(fillsOf([k(0, 0, 0, 0), f, k(0, 0, 0, 1), f]), [
        none,
        white,
        none,
        ink,
      ]);
    });

    test('compares decimals by value, not by how they are written', () {
      expect(
        fillsOf([
          k(0, 0, 0, 10, 1),
          f,
          k(0, 0, 0, 1000, 3),
          f,
          g(0, 4),
          f,
          g(10, 1),
          f,
        ]),
        [none, ink, none, ink, none, ink, none, white],
      );
    });

    test('follows g: 0 is ink, 1 is white', () {
      expect(fillsOf([g(1), f, g(0), f]), [none, white, none, ink]);
    });

    test('follows cs then scn: 1 is ink', () {
      expect(fillsOf([k(0, 0, 0, 0), cs, scn(1), f]), [none, none, none, ink]);
    });

    test('follows cs then scn: 0 is white, for a path fill and for DI', () {
      expect(fillsOf([cs, scn(0), f, fStar, image]), [
        none,
        none,
        white,
        white,
        white,
      ]);
      expect(fillsOf([cs, scn(0, 3), f]), [none, none, white]);
    });

    test('takes the next scn after a cs, whichever the one before', () {
      expect(fillsOf([cs, scn(0), f, cs, scn(1), image]), [
        none,
        none,
        white,
        none,
        none,
        ink,
      ]);
    });

    test('keeps a white fill across painting operators', () {
      expect(fillsOf([g(1), f, fStar, image]), [none, white, white, white]);
    });

    test('is read from the fill at DI too', () {
      expect(fillsOf([k(0, 0, 0, 0), image]), [none, white]);
    });
  });

  group('the graphics-state stack', () {
    test('q and Q save and restore the fill', () {
      expect(fillsOf([q, g(1), f, restore, f]), [none, none, white, none, ink]);
    });

    test('BX and EX save and restore the fill', () {
      expect(fillsOf([bx, g(1), f, ex, f]), [none, none, white, none, ink]);
    });

    test('nest', () {
      expect(
        fillsOf([g(1), q, g(0), bx, k(0, 0, 0, 1), f, ex, f, restore, f]),
        [none, none, none, none, none, ink, none, ink, none, white],
      );
    });

    test('restore a known fill that a cs made unknown', () {
      expect(fillsOf([q, cs, restore, f]), [none, none, none, ink]);
    });

    test('restore a state that was unknown, so painting is refused', () {
      expect(
        () => fillsOf([cs, q, scn(1), restore, f]),
        refuses('outside the table'),
      );
    });

    test('refuse a Q with no q', () {
      expect(() => fillsOf([restore]), refuses('restore without a save'));
    });

    test('refuse an EX with no BX', () {
      expect(() => fillsOf([ex]), refuses('restore without a save'));
    });

    test('refuse one more restore than saves', () {
      expect(
        () => fillsOf([q, restore, restore]),
        refuses('restore without a save'),
      );
    });
  });

  group('refused fills', () {
    const refusal = 'a painted fill outside the table';

    test('painting right after cs, before scn', () {
      for (final paint in [f, fStar, image]) {
        expect(() => fillsOf([cs, paint]), refuses(refusal), reason: paint.op);
      }
    });

    test('painting after an scn that is neither 0 nor 1', () {
      expect(() => fillsOf([cs, scn(5, 1), f]), refuses(refusal));
    });

    test('painting after a cs when the scn before it was 0 or 1', () {
      for (final tint in [scn(0), scn(1)]) {
        expect(
          () => fillsOf([cs, tint, cs, f]),
          refuses(refusal),
          reason: '$tint',
        );
        expect(
          () => fillsOf([cs, tint, cs, image]),
          refuses(refusal),
          reason: '$tint',
        );
      }
    });

    test('painting with a k that is neither ink nor white', () {
      for (final colour in [
        k(1, 0, 0, 0),
        k(0, 1, 0, 0),
        k(0, 0, 1, 1),
        k(0, 0, 0, 5, 1),
        k(0, 0, 0, 2),
      ]) {
        expect(() => fillsOf([colour, f]), refuses(refusal), reason: '$colour');
      }
    });

    test('painting with a g that is neither 0 nor 1', () {
      expect(() => fillsOf([g(5, 1), f]), refuses(refusal));
      expect(() => fillsOf([g(-1), f]), refuses(refusal));
    });

    test('is refused only when painting, not when the colour is set', () {
      expect(fillsOf([cs, k(0, 0, 0, 1), f]), [none, none, ink]);
      expect(fillsOf([k(1, 1, 1, 1), g(0), f]), [none, none, ink]);
    });
  });
}
