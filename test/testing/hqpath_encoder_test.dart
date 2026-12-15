import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/page_operator.dart';

import '../../testing/packs/hqpath_encoder.dart';
import '../../testing/packs/synthetic_flat_page.dart';
import '../data/services/hqpath/hqpath_vectors.dart';

void main() {
  FlatDecimal d(int digits, [int places = 0]) => FlatDecimal(digits, places);

  final tableEntry = [
    const FlatOp('l', path: [2000, 0]),
    const FlatOp('c', path: [2000, 2000, 0, 2000, 0, 0]),
    const FlatOp('h'),
  ];
  FlatOp subpathMove(int x, int y) => FlatOp('m', path: [x, y]);
  List<FlatOp> subpath(int x, int y) => [
    subpathMove(x, y),
    FlatOp('l', path: [x + 2000, y]),
    FlatOp('c', path: [x + 2000, y + 2000, x, y + 2000, x, y]),
    const FlatOp('h'),
  ];
  final r1Flat = [
    const FlatOp('BDC', names: ['/OC', '/MC0'], ints: [3]),
    FlatOp('k', decimals: [d(0), d(0), d(0), d(1)]),
    ...subpath(1000, 2000),
    ...subpath(11000, 2000),
    const FlatOp('f*'),
    const FlatOp('re', path: [500, -500, 2000, 1500]),
    const FlatOp('f'),
    const FlatOp('EMC'),
  ];
  final r2Flat = [
    const FlatOp('q'),
    FlatOp('cm', decimals: [d(1), d(0), d(0), d(1), d(5, 1), d(-25, 2)]),
    FlatOp(
      'BX',
      names: const ['/Fm0'],
      decimals: [d(1), d(0), d(0), d(1), d(0), d(0), d(0), d(0), d(100), d(50)],
    ),
    const FlatOp('gs', names: ['/GS0']),
    const FlatOp('cs', names: ['/CS0']),
    FlatOp('scn', decimals: [d(1)]),
    const FlatOp('m', path: [0, 0]),
    const FlatOp('l', path: [-1, 7]),
    const FlatOp('W'),
    const FlatOp('n'),
    FlatOp(
      'DI',
      names: const ['/Im0'],
      ints: const [8, 1, 1, 1],
      decimals: [d(1), d(0)],
      bytes: Uint8List.fromList([0xa5]),
    ),
    const FlatOp('EX'),
    const FlatOp('LY', ints: [3, 14]),
    const FlatOp('Q'),
  ];
  final r3Flat = [
    const FlatOp('re', path: [1000, 2000, -3000, 4000]),
    const FlatOp('l', path: [1500, 2100]),
    const FlatOp('h'),
    const FlatOp('f'),
  ];

  group('the encoder writes the shared vectors', () {
    test('table T', () {
      expect(encodeTable([tableEntry]), tableT);
    });

    test('R1 with no table', () {
      expect(encodeRecord(r1Flat), r1NoTable);
    });

    test('R1 with table T, the subpaths written as REF', () {
      final replaced = replaceShared(r1Flat, [tableEntry]);

      expect(
        [for (final op in replaced) op.op],
        ['BDC', 'k', 'REF', 'REF', 'f*', 're', 'f', 'EMC'],
      );
      expect(encodeRecord(replaced, table: [tableEntry]), r1);
    });

    test('the table of R1 alone is table T', () {
      expect(sharedSubpaths([r1Flat]), [tableEntry]);
    });

    test('R2', () {
      expect(encodeRecord(r2Flat), r2);
    });

    test('R3', () {
      expect(encodeRecord(r3Flat), r3);
    });

    test('the dumps and hashes', () {
      expect(dumpFlat(r1Flat), r1Dump);
      expect(dumpFlat(r2Flat), r2Dump);
      expect(dumpFlat(r3Flat), r3Dump);
      expect(sha256Of(dumpFlat(r1Flat)), r1Sha);
    });
  });

  group('the operator codes', () {
    test('agree with the domain enum for every operator written', () {
      for (final entry in hqpathCodes.entries) {
        expect(PageOperator.byCode(entry.value)?.token, entry.key);
        expect(
          PageOperator.allowed,
          contains(PageOperator.byCode(entry.value)),
        );
      }
      expect(hqpathCodes.length, PageOperator.allowed.length);
    });
  });

  group('varints', () {
    test('uvarint writes the shortest form', () {
      expect(uvarint(0), [0]);
      expect(uvarint(127), [0x7f]);
      expect(uvarint(128), [0x80, 0x01]);
      expect(uvarint((1 << 63) - 1), [...List.filled(8, 0xff), 0x7f]);
    });

    test('uvarint refuses a negative value', () {
      expect(() => uvarint(-1), throwsArgumentError);
    });

    test('svarint zigzags and keeps to 63 bits', () {
      expect(svarint(0), [0]);
      expect(svarint(-1), [1]);
      expect(svarint(1), [2]);
      expect(svarint(-(1 << 62)), [...List.filled(8, 0xff), 0x7f]);
      expect(() => svarint(1 << 62), throwsArgumentError);
      expect(() => svarint(-(1 << 62) - 1), throwsArgumentError);
    });
  });

  group('encodeRecord', () {
    test('sorts the names bytewise and lists each once', () {
      final raw = encodeRecord([
        const FlatOp('gs', names: ['/B']),
        const FlatOp('gs', names: ['/A']),
        const FlatOp('cs', names: ['/B']),
      ]);

      expect(raw.sublist(0, 7), [2, 2, 0x2f, 0x41, 2, 0x2f, 0x42]);
    });

    test('refuses what the format cannot hold', () {
      expect(
        () => encodeRecord([
          const FlatOp('m', path: [1 << 31, 0]),
        ]),
        throwsArgumentError,
      );
      expect(
        () => encodeRecord([
          FlatOp('g', decimals: [d(1, 10)]),
        ]),
        throwsArgumentError,
      );
      expect(() => encodeRecord([const FlatOp('B')]), throwsArgumentError);
    });

    test('rawRecord takes lengths that differ from the parts', () {
      final raw = rawRecord(
        ops: [30],
        coords: [1],
        opsLength: 9,
        coordsLength: 7,
      );

      expect(raw, [0, 1, 9, 7, 30, 1]);
    });
  });

  group('cutRecords', () {
    test('puts a run in its layer record and an LY in the scaffold', () {
      final records = cutRecords([
        const FlatOp('q'),
        const FlatOp('BDC', names: ['/OC', '/MC2'], ints: [2]),
        const FlatOp('h'),
        const FlatOp('EMC'),
        const FlatOp('Q'),
      ]);

      expect([for (final op in records[0]) op.op], ['q', 'LY', 'Q']);
      expect(records[0][1].ints, [2, 3]);
      expect([for (final op in records[3]) op.op], ['BDC', 'h', 'EMC']);
      expect(records[1], isEmpty);
      expect(records[2], isEmpty);
      expect(records[4], isEmpty);
    });

    test('refuses marked content nested in a run', () {
      expect(
        () => cutRecords([
          const FlatOp('BDC', names: ['/OC', '/MC0'], ints: [0]),
          const FlatOp('BDC', names: ['/OC', '/MC0'], ints: [0]),
        ]),
        throwsStateError,
      );
    });
  });

  group('sharedSubpaths', () {
    FlatOp lineTo(int x, int y) => FlatOp('l', path: [x, y]);
    List<FlatOp> poly(int x, int y, int turns) => [
      subpathMove(x, y),
      for (var i = 1; i <= turns; i++) lineTo(x + i * 10, y + i),
    ];

    test('keeps a key of 8 numbers that occurs twice, and no other', () {
      final records = [
        [...poly(0, 0, 4), ...poly(500, 500, 4)],
        [...poly(1, 1, 3), ...poly(2, 2, 3)],
        [...poly(9, 9, 5)],
      ];

      final table = sharedSubpaths(records);

      expect(table, hasLength(1));
      expect(table.single.map((op) => op.path), [
        [10, 1],
        [20, 2],
        [30, 3],
        [40, 4],
      ]);
    });

    test('orders by count, then by first occurrence', () {
      final records = [
        [...poly(0, 0, 4), ...poly(0, 0, 4)],
        [...poly(0, 0, 5), ...poly(0, 0, 5), ...poly(0, 0, 5)],
        [...poly(0, 0, 6), ...poly(0, 0, 6)],
      ];

      final table = sharedSubpaths(records);

      expect(table.map((entry) => entry.length), [5, 4, 6]);
    });

    test('counts across the records of every page', () {
      final records = [
        [...poly(0, 0, 4)],
        [...poly(7, 7, 4)],
      ];

      expect(sharedSubpaths(records), hasLength(1));
    });

    test('takes the longest run of l c v y h after the m', () {
      final record = [
        subpathMove(0, 0),
        lineTo(1, 1),
        const FlatOp('h'),
        lineTo(2, 2),
        const FlatOp('f'),
        lineTo(3, 3),
      ];

      expect(
        replaceShared(record, [
          [lineTo(1, 1), const FlatOp('h'), lineTo(2, 2)],
        ]),
        [
          const FlatOp('REF', path: [0, 0], ints: [0]),
          const FlatOp('f'),
          lineTo(3, 3),
        ],
      );
    });

    test('leaves a subpath that is not in the table as it is', () {
      final record = poly(0, 0, 4);

      expect(replaceShared(record, const []), record);
    });
  });

  group('encodePart', () {
    test('gives a table, a drawing and a hash per page', () {
      final pages = [syntheticFlatPage(0), syntheticFlatPage(1)];

      final part = encodePart(pages);

      expect(part.drawings, hasLength(2));
      expect(part.drawingSha256, [
        sha256Of(dumpFlatPage(pages[0])),
        sha256Of(dumpFlatPage(pages[1])),
      ]);
      expect(part.table, isNotEmpty);
    });

    test('writes a table with no entry for a page that repeats nothing', () {
      final part = encodePart([r3Flat]);

      expect(part.table, isEmpty);
    });
  });

  group('syntheticFlatPage', () {
    test('is deterministic and differs between seeds', () {
      expect(syntheticFlatPage(3), syntheticFlatPage(3));
      expect(syntheticFlatPage(3), isNot(syntheticFlatPage(4)));
    });

    test('has operators in all four layers and runs that REF replaces', () {
      final page = syntheticFlatPage(0);
      final records = cutRecords(page);

      for (var layer = 1; layer <= 4; layer++) {
        expect(records[layer], isNotEmpty, reason: 'layer ${layer - 1}');
      }
      final table = sharedSubpaths(records);
      final replaced = [
        for (final record in records) ...replaceShared(record, table),
      ];
      expect(replaced.where((op) => op.op == 'REF'), isNotEmpty);
    });

    test('exercises the operators, a white fill and an image mask', () {
      final page = syntheticFlatPageWithFills(0);
      final operators = {for (final op in page.ops) op.op};

      expect(
        operators,
        containsAll([
          'q',
          'Q',
          'cm',
          'gs',
          'cs',
          'scn',
          'k',
          'g',
          'TL',
          'm',
          'l',
          'c',
          'v',
          'y',
          'h',
          're',
          'f',
          'f*',
          'W',
          'n',
          'BX',
          'EX',
          'DI',
          'BDC',
          'EMC',
        ]),
      );
      expect(page.fills, hasLength(page.ops.length));
    });

    test('has negative and multi-byte coordinates', () {
      final paths = [for (final op in syntheticFlatPage(0)) ...op.path];

      expect(paths.any((v) => v < 0), isTrue);
      expect(paths.any((v) => v.abs() >= 1 << 14), isTrue);
    });
  });
}
