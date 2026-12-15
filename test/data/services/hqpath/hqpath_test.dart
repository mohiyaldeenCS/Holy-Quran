import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/hqpath/hqpath.dart';
import 'package:holyquran/data/services/hqpath/shared_table.dart';
import 'package:holyquran/domain/models/page_drawing.dart';
import 'package:holyquran/domain/models/page_operator.dart';

import '../../../../testing/packs/hqpath_encoder.dart';
import '../../../../testing/packs/synthetic_flat_page.dart';
import 'hqpath_support.dart';

void main() {
  group('decodePageDrawing', () {
    for (final seed in [0, 1, 2, 3, 7]) {
      test('gives back the flat list of page seed $seed exactly', () {
        final source = syntheticFlatPage(seed);
        final part = encodePart([source]);

        final drawing = decodeOf(part, 0, page: 42);

        expect(drawing.page, 42);
        expect(flatOf(drawing), source);
        expect(
          drawing.operators,
          isNot(anyOf(contains(PageOperator.ly.code), contains(51))),
        );
      });
    }

    test('gives back every page of a part that shares subpaths', () {
      final sources = [
        for (final seed in [0, 1, 2, 3]) syntheticFlatPage(seed),
      ];
      final part = encodePart(sources);

      expect(part.table, isNotEmpty);
      for (final (i, source) in sources.indexed) {
        expect(flatOf(decodeOf(part, i)), source);
      }
    });

    for (final seed in [0, 1, 4]) {
      test('gives page seed $seed the fills its painting operators have', () {
        final page = syntheticFlatPageWithFills(seed);
        final part = encodePart([page.ops]);

        final drawing = decodeOf(part, 0);

        expect([
          for (final fill in drawing.fills) PageFill.fromByte(fill),
        ], page.fills);
        expect(page.fills, contains(PageFill.white));
        expect(page.fills, contains(PageFill.ink));
      });
    }

    test('reads a table with no entry', () {
      final source = [
        const FlatOp('m', path: [0, 0]),
        const FlatOp('l', path: [10, 10]),
        const FlatOp('h'),
        const FlatOp('f'),
      ];
      final part = encodePart([source]);

      expect(part.table, isEmpty);
      expect(decodeSharedTable(part.shared, pack: pack).length, 0);
      expect(flatOf(decodeOf(part, 0)), source);
    });

    test('expands REF at its start point and moves the base to its end', () {
      final entry = [
        const FlatOp('l', path: [4000, 0]),
        const FlatOp('c', path: [4000, 1000, 3000, 1000, 3000, 0]),
        const FlatOp('h'),
      ];
      final blob = pageBlobOf(
        [
          [
            const FlatOp('m', path: [100, 100]),
            const FlatOp('REF', path: [1000, -2000], ints: [0]),
            const FlatOp('l', path: [1005, -2007]),
            const FlatOp('re', path: [-7, 8, 9, 10]),
            const FlatOp('REF', path: [20, 30], ints: [0]),
            const FlatOp('m', path: [21, 31]),
          ],
          [],
          [],
          [],
          [],
        ],
        table: [entry],
      );
      final table = parseSharedTable(encodeTable([entry]), pack: pack);

      final drawing = decodePageDrawing(blob, table, page: 1, pack: pack);

      expect(flatOf(drawing), [
        const FlatOp('m', path: [100, 100]),
        const FlatOp('m', path: [1000, -2000]),
        const FlatOp('l', path: [5000, -2000]),
        const FlatOp('c', path: [5000, -1000, 4000, -1000, 4000, -2000]),
        const FlatOp('h'),
        const FlatOp('l', path: [1005, -2007]),
        const FlatOp('re', path: [-7, 8, 9, 10]),
        const FlatOp('m', path: [20, 30]),
        const FlatOp('l', path: [4020, 30]),
        const FlatOp('c', path: [4020, 1030, 3020, 1030, 3020, 30]),
        const FlatOp('h'),
        const FlatOp('m', path: [21, 31]),
      ]);
    });

    test('keeps the image bytes and the names of the page', () {
      final drawing = decodeOf(encodePart([syntheticFlatPage(0)]), 0);

      expect(drawing.images.map((image) => image.bytes), [
        [0xa5],
        [0x00, 0xff, 0x10, 0x20],
      ]);
      expect(drawing.images.first.width, 8);
      expect(drawing.images.first.isMask, isTrue);
      expect(
        drawing.names.map(String.fromCharCodes),
        containsAll(['/OC', '/MC3']),
      );
      expect(
        drawing.names.map(String.fromCharCodes).toSet().length,
        drawing.names.length,
      );
    });

    test('sends its input and output between isolates', () async {
      final part = encodePart([syntheticFlatPage(2)]);
      final table = decodeSharedTable(part.shared, pack: pack);

      final drawing = await Isolate.run(
        () =>
            decodePageDrawing(part.drawings.first, table, page: 5, pack: pack),
      );

      expect(flatOf(drawing), syntheticFlatPage(2));
    });
  });

  group('dumpPage', () {
    for (final seed in [0, 1, 2, 3]) {
      test('writes the dump of the source of page seed $seed', () {
        final source = syntheticFlatPage(seed);
        final part = encodePart([source]);
        final table = decodeSharedTable(part.shared, pack: pack);

        final dump = dumpPage(part.drawings.first, table, pack: pack);

        expect(dump, dumpFlatPage(source));
        expect(dump, startsWith('#record 0\n'));
        expect(dump, contains('\n#record 4\n'));
        expect(dump, contains('LY 3 '));
        expect(
          pageDrawingSha256(part.drawings.first, table, pack: pack),
          part.drawingSha256.first,
        );
      });
    }

    test('writes an operator with no operand as its name and a space', () {
      final blob = pageBlobOf([
        [const FlatOp('h')],
        [],
        [],
        [],
        [],
      ]);

      expect(
        dumpPage(blob, emptyTable, pack: pack),
        '#record 0\nh \n#record 1\n#record 2\n#record 3\n#record 4\n',
      );
    });
  });

  group('refusals of a page.drawing', () {
    final five = [<FlatOp>[], <FlatOp>[], <FlatOp>[], <FlatOp>[], <FlatOp>[]];
    PageDrawing decode(Uint8List blob) =>
        decodePageDrawing(blob, emptyTable, page: 1, pack: pack);

    test('accepts five empty records', () {
      expect(decode(pageBlobOf(five)).operators, isEmpty);
    });

    test('refuses fewer than five records', () {
      final blob = pageBlob([for (var i = 0; i < 4; i++) rawRecord()]);

      expect(() => decode(blob), refuses('truncated'));
    });

    test('refuses bytes after the fifth record', () {
      final blob = Uint8List.fromList([...pageBlobOf(five), 0]);

      expect(() => decode(blob), refuses('bytes after the fifth record'));
    });

    test('refuses a record that is not an xz container', () {
      final blob = Uint8List.fromList([2, 0, 0]);

      expect(() => decode(blob), refuses('xz'));
    });

    List<FlatOp> run(int layer, [List<FlatOp> inside = const []]) => [
      FlatOp('BDC', names: ['/OC', '/MC$layer'], ints: [layer]),
      ...inside,
      const FlatOp('EMC'),
    ];
    FlatOp ly(int layer, int count) => FlatOp('LY', ints: [layer, count]);

    Uint8List blobOf(List<List<FlatOp>> records) => pageBlobOf(records);

    test('joins a layer run into the scaffold at its LY', () {
      final drawing = decode(
        blobOf([
          [const FlatOp('q'), ly(1, 3), const FlatOp('Q')],
          [],
          run(1, [const FlatOp('h')]),
          [],
          [],
        ]),
      );

      expect(
        [
          for (final code in drawing.operators)
            PageOperator.byCode(code)!.token,
        ],
        ['q', 'BDC', 'h', 'EMC', 'Q'],
      );
    });

    test('refuses an LY in a layer record', () {
      final records = [
        [ly(0, 2)],
        [ly(0, 2)],
        <FlatOp>[],
        <FlatOp>[],
        <FlatOp>[],
      ];

      expect(() => decode(blobOf(records)), refuses('LY outside the scaffold'));
    });

    test('refuses a BDC in the scaffold', () {
      final records = [run(0), <FlatOp>[], <FlatOp>[], <FlatOp>[], <FlatOp>[]];

      expect(() => decode(blobOf(records)), refuses('outside a layer run'));
    });

    test('refuses a layer operator that no LY takes', () {
      final records = [<FlatOp>[], run(0), <FlatOp>[], <FlatOp>[], <FlatOp>[]];

      expect(() => decode(blobOf(records)), refuses('not in any run'));
    });

    test('refuses an LY that takes more than its layer record holds', () {
      final records = [
        [ly(0, 3)],
        run(0),
        <FlatOp>[],
        <FlatOp>[],
        <FlatOp>[],
      ];

      expect(() => decode(blobOf(records)), refuses('does not fit'));
    });

    test('accepts a joined list of 2^20 operators and refuses one more', () {
      const half = 1 << 19;
      List<List<FlatOp>> records(int inScaffold) => [
        [ly(0, half + 2), ...List.filled(inScaffold, const FlatOp('n'))],
        run(0, List.filled(half, const FlatOp('n'))),
        <FlatOp>[],
        <FlatOp>[],
        <FlatOp>[],
      ];

      expect(decode(blobOf(records(half - 2))).operators.length, 1 << 20);
      expect(
        () => decode(blobOf(records(half - 1))),
        refuses('more than 1048576 operators in the joined list'),
      );
    });

    test('refuses a run that begins with another operator than BDC', () {
      final records = [
        [ly(0, 2)],
        [const FlatOp('h'), const FlatOp('EMC')],
        <FlatOp>[],
        <FlatOp>[],
        <FlatOp>[],
      ];

      expect(() => decode(blobOf(records)), refuses('does not begin'));
    });

    test('refuses a BDC that is not the first operator of a run', () {
      final records = [
        [ly(0, 4)],
        [...run(0), ...run(0)],
        <FlatOp>[],
        <FlatOp>[],
        <FlatOp>[],
      ];

      expect(() => decode(blobOf(records)), refuses('nested'));
    });

    test('refuses a run whose BDC names another layer', () {
      final records = [
        [ly(1, 2)],
        <FlatOp>[],
        run(0),
        <FlatOp>[],
        <FlatOp>[],
      ];

      expect(() => decode(blobOf(records)), refuses('does not begin'));
    });

    test('refuses a run that does not end in EMC', () {
      final records = [
        [ly(0, 2)],
        [run(0).first, const FlatOp('h')],
        <FlatOp>[],
        <FlatOp>[],
        <FlatOp>[],
      ];

      expect(() => decode(blobOf(records)), refuses('does not end in EMC'));
    });

    test('refuses an LY with a count of less than a run', () {
      final records = [
        [ly(0, 1)],
        run(0),
        <FlatOp>[],
        <FlatOp>[],
        <FlatOp>[],
      ];

      expect(() => decode(blobOf(records)), refuses('does not fit'));
    });

    test('refuses a REF whose table index is out of range', () {
      final records = [
        [
          const FlatOp('REF', path: [0, 0], ints: [0]),
        ],
        <FlatOp>[],
        <FlatOp>[],
        <FlatOp>[],
        <FlatOp>[],
      ];

      expect(
        () => decode(blobOf(records)),
        refuses('table index 0 out of range'),
      );
    });
  });
}
