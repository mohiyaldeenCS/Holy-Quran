import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/hqpath/shared_table.dart';

import '../../../../testing/packs/hqpath_encoder.dart';
import 'hqpath_support.dart';

void main() {
  SharedTable parse(List<int> raw) =>
      parseSharedTable(Uint8List.fromList(raw), pack: pack);

  final l = hqpathCodes['l']!;
  final h = hqpathCodes['h']!;

  group('parseSharedTable', () {
    test('reads a table with no entry as uvarint(1) uvarint(0)', () {
      expect(parse([1, 0]).length, 0);
    });

    test('reads the entries of an encoded table', () {
      final entries = [
        [
          const FlatOp('l', path: [10, -20]),
          const FlatOp('c', path: [1, 2, 3, 4, 5, 6]),
          const FlatOp('v', path: [-7, 8, 9, 10]),
          const FlatOp('y', path: [11, 12, 13, 14]),
          const FlatOp('h'),
        ],
        [
          const FlatOp('l', path: [100000, 100000]),
          const FlatOp('h'),
        ],
      ];

      final table = parse(encodeTable(entries));

      expect(table.length, 2);
      expect(table.operatorStarts, [0, 5, 7]);
      expect(table.operators, [34, 22, 44, 46, 30, 34, 30]);
      expect(table.coordinateStarts, [0, 16, 18]);
      expect(table.coordinates, [
        10,
        -20,
        1,
        2,
        3,
        4,
        5,
        6,
        -7,
        8,
        9,
        10,
        11,
        12,
        13,
        14,
        100000,
        100000,
      ]);
    });

    test('decodes the table inside an xz container', () {
      final container = xzContainer(Uint8List.fromList([1, 0]));

      expect(decodeSharedTable(container, pack: pack).length, 0);
    });

    test('is sendable typed data', () {
      final table = parse(
        encodeTable([
          [const FlatOp('h')],
        ]),
      );

      expect(table.operators, isA<Uint8List>());
      expect(table.coordinates, isA<Int64List>());
    });
  });

  group('refusals of a table', () {
    test('an operator that is not l, c, v, y or h', () {
      for (final operator in [hqpathCodes['m']!, hqpathCodes['re']!, 52, 255]) {
        expect(
          () => parse([3, 1, 1, operator]),
          refuses('operator code $operator'),
          reason: '$operator',
        );
      }
    });

    test('operators that end before their length', () {
      expect(() => parse([4, 1, 1, h, 0]), refuses('end before their length'));
    });

    test('operators that run past their length', () {
      expect(() => parse([2, 1, 1, h]), refuses('truncated'));
    });

    test('an ops length that runs past the table', () {
      expect(() => parse([9, 1, 0]), refuses('truncated'));
    });

    test('a byte left after the coordinates', () {
      expect(() => parse([1, 0, 0]), refuses('coordinates end'));
      expect(() => parse([3, 1, 1, h, 0]), refuses('coordinates end'));
    });

    test('coordinates that are cut short', () {
      expect(() => parse([3, 1, 1, l, 5]), refuses('truncated'));
    });

    test('a table that ends before its ops length is read', () {
      expect(() => parse([]), refuses('truncated'));
    });

    test('a non-shortest or over-long integer', () {
      expect(() => parse([0x81, 0x00, 0]), refuses('shortest'));
      expect(() => parse([...List.filled(9, 0x80), 0x01]), refuses('9 bytes'));
    });

    test('a relative coordinate that two 32-bit ones cannot differ by', () {
      final raw = [3, 1, 1, l, ...svarint(1 << 32), 0];

      expect(() => parse(raw), refuses('33 bits'));
    });
  });
}
