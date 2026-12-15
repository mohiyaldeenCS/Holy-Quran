import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/hqpath/hqpath.dart';
import 'package:holyquran/data/services/hqpath/name_pool.dart';
import 'package:holyquran/data/services/hqpath/shared_table.dart';

import '../../../../testing/packs/hqpath_encoder.dart';
import 'hqpath_support.dart';

void main() {
  DecodedRecord decode(Uint8List raw, {SharedTable? table}) =>
      decodeRecord(raw, table ?? emptyTable, pack: pack);

  const code = hqpathCodes;
  List<int> ints(Iterable<int> values) => [
    for (final v in values) ...uvarint(v),
  ];
  List<int> signed(Iterable<int> values) => [
    for (final v in values) ...svarint(v),
  ];

  const oc = [0x2f, 0x4f, 0x43];

  /// A record of one `DI`; each field defaults to a valid mask and may be
  /// overridden to make a defective one. [data] defaults to the true length.
  Uint8List imageRecord({
    int width = 8,
    int height = 1,
    int bits = 1,
    int mask = 1,
    int decodes = 0,
    int? data,
  }) => rawRecord(
    names: [
      [0x2f, 0x41],
    ],
    ops: [code['DI']!],
    misc: [
      ...ints([0, width, height, bits, mask, decodes]),
      for (var i = 0; i < decodes; i++) ...[0, 0],
      ...ints([data ?? (width + 7) ~/ 8 * height]),
      ...List.filled(data ?? (width + 7) ~/ 8 * height, 0xa5),
    ],
  );

  group('decodeRecord', () {
    test('reads an empty record', () {
      expect(decode(rawRecord()).operators.length, 0);
    });

    test('adds the page-wide ids of its names to the pool it is given', () {
      final first = encodeRecord([
        const FlatOp('gs', names: ['/B']),
      ]);
      final second = encodeRecord([
        const FlatOp('gs', names: ['/A']),
        const FlatOp('cs', names: ['/B']),
      ]);
      final pool = NamePool();

      final a = decodeRecord(first, emptyTable, pack: pack, pool: pool);
      final b = decodeRecord(second, emptyTable, pack: pack, pool: pool);

      expect(pool.names.map(String.fromCharCodes), ['/B', '/A']);
      expect(a.operators.arguments, [0]);
      expect(b.operators.arguments, [1, 0]);
    });

    test('accepts the largest and smallest digits and 9 places', () {
      final record = encodeRecord([
        const FlatOp('g', decimals: [FlatDecimal((1 << 62) - 1, 9)]),
        const FlatOp('g', decimals: [FlatDecimal(-(1 << 62), 0)]),
      ]);

      final operators = decode(record).operators;

      expect(operators.digits, [(1 << 62) - 1, -(1 << 62)]);
      expect(operators.places, [9, 0]);
    });

    test('accepts coordinates at the ends of the signed 32-bit range', () {
      final record = encodeRecord([
        const FlatOp('m', path: [-(1 << 31), (1 << 31) - 1]),
        const FlatOp('re', path: [0, 0, -(1 << 31), (1 << 31) - 1]),
      ]);

      expect(decode(record).operators.coordinates, [
        -(1 << 31),
        (1 << 31) - 1,
        0,
        0,
        -(1 << 31),
        (1 << 31) - 1,
      ]);
    });
  });

  group('refusals of a record', () {
    test('an operator code outside the table', () {
      expect(() => decode(rawRecord(ops: [99])), refuses('operator code 99'));
    });

    test('code 52 and every code above', () {
      expect(() => decode(rawRecord(ops: [52])), refuses('operator code 52'));
      expect(() => decode(rawRecord(ops: [255])), refuses('operator code 255'));
    });

    test('an operator of the table that hqpath 1 does not allow', () {
      for (final operator in [0, 1, 3, 4, 5, 19, 25, 31, 32, 39, 41, 45]) {
        expect(
          () => decode(rawRecord(ops: [operator])),
          refuses('operator code $operator'),
          reason: 'code $operator',
        );
      }
    });

    test('names that are not in ascending order', () {
      final record = rawRecord(
        names: [
          [0x2f, 0x42],
          [0x2f, 0x41],
        ],
      );

      expect(() => decode(record), refuses('ascending'));
    });

    test('a repeated name', () {
      final record = rawRecord(
        names: [
          [0x2f, 0x41],
          [0x2f, 0x41],
        ],
      );

      expect(() => decode(record), refuses('ascending'));
    });

    test('a name that is a prefix of the one before it', () {
      final record = rawRecord(
        names: [
          [0x2f, 0x41, 0x41],
          [0x2f, 0x41],
        ],
      );

      expect(() => decode(record), refuses('ascending'));
    });

    test('a name index out of range', () {
      final record = rawRecord(
        names: [
          [0x2f, 0x41],
        ],
        ops: [code['gs']!],
        misc: ints([1]),
      );

      expect(() => decode(record), refuses('name index 1 out of range'));
    });

    test('ops_length that differs from op_count', () {
      expect(
        () => decode(rawRecord(ops: [code['h']!], opsLength: 2)),
        refuses('ops_length'),
      );
    });

    test('operators that run past the record', () {
      expect(
        () => decode(rawRecord(opCount: 5, opsLength: 5)),
        refuses('truncated'),
      );
    });

    test('a coordinates stream that is longer than its operators use', () {
      final record = rawRecord(ops: [code['h']!], coords: [0]);

      expect(() => decode(record), refuses('stream ends before its length'));
    });

    test('a coordinates stream cut short', () {
      final record = rawRecord(
        ops: [code['m']!],
        coords: signed([5]),
        coordsLength: 1,
      );

      expect(() => decode(record), refuses('truncated'));
    });

    test('a coordinates length that runs past the record', () {
      final record = rawRecord(ops: [code['h']!], coordsLength: 3);

      expect(() => decode(record), refuses('truncated'));
    });

    test('bytes left in misc after the last operator', () {
      final record = rawRecord(ops: [code['h']!], misc: [0]);

      expect(() => decode(record), refuses('record does'));
    });

    test('a misc stream cut short', () {
      final record = rawRecord(ops: [code['k']!], misc: [0, 0]);

      expect(() => decode(record), refuses('truncated'));
    });

    test('an EX that has an operand', () {
      final record = rawRecord(ops: [code['EX']!], misc: [1]);

      expect(() => decode(record), refuses('EX'));
    });

    test('an scn that has not one operand', () {
      final record = rawRecord(
        ops: [code['scn']!],
        misc: [
          ...ints([2]),
          0,
          2,
          0,
          2,
        ],
      );

      expect(() => decode(record), refuses('scn'));
    });

    test('a REF whose table index is out of range', () {
      final record = rawRecord(
        ops: [code['REF']!],
        coords: signed([0, 0]),
        misc: ints([0]),
      );

      expect(() => decode(record), refuses('table index 0 out of range'));
    });

    test('an absolute coordinate outside signed 32 bits', () {
      for (final value in [1 << 31, -(1 << 31) - 1]) {
        final record = rawRecord(
          ops: [code['m']!],
          coords: [
            ...signed([value]),
            ...signed([0]),
          ],
        );

        expect(() => decode(record), refuses('32 bits'), reason: '$value');
      }
    });

    test('a delta sum that leaves signed 32 bits', () {
      final record = rawRecord(
        ops: [code['m']!, code['l']!],
        coords: signed([(1 << 31) - 1, 0, 1, 0]),
      );

      expect(() => decode(record), refuses('32 bits'));
    });

    test('a re width or height outside signed 32 bits', () {
      for (final bad in [
        [0, 0, 1 << 31, 0],
        [0, 0, 0, -(1 << 31) - 1],
        [1 << 31, 0, 0, 0],
      ]) {
        final record = rawRecord(ops: [code['re']!], coords: signed(bad));

        expect(() => decode(record), refuses('32 bits'), reason: '$bad');
      }
    });

    test('a decimal with more than 9 places', () {
      final record = rawRecord(
        ops: [code['g']!],
        misc: [
          ...ints([10]),
          ...signed([1]),
        ],
      );

      expect(() => decode(record), refuses('10 places'));
    });

    test('digits whose zigzag needs more than 9 bytes', () {
      final record = rawRecord(
        ops: [code['g']!],
        misc: [0, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x01],
      );

      expect(() => decode(record), refuses('9 bytes'));
    });

    test('a layer above 3', () {
      final record = rawRecord(
        names: [
          oc,
          [0x2f, 0x50],
        ],
        ops: [code['BDC']!],
        misc: ints([0, 1, 4]),
      );

      expect(() => decode(record), refuses('layer 4'));
    });

    test('an LY layer above 3', () {
      final record = rawRecord(ops: [code['LY']!], misc: ints([4, 2]));

      expect(() => decode(record), refuses('layer 4'));
    });

    test('an image that is cut short', () {
      final record = rawRecord(
        names: [
          [0x2f, 0x41],
        ],
        ops: [code['DI']!],
        misc: [
          ...ints([0, 8, 3, 1, 1, 0, 3]),
          0xa5,
        ],
      );

      expect(() => decode(record), refuses('truncated'));
    });

    test('an image whose mask flag is not 1', () {
      for (final mask in [0, 2]) {
        expect(
          () => decode(imageRecord(mask: mask)),
          refuses('not a mask'),
          reason: '$mask',
        );
      }
    });

    test('an image of width or height 0', () {
      expect(() => decode(imageRecord(width: 0, data: 0)), refuses('area'));
      expect(() => decode(imageRecord(height: 0, data: 0)), refuses('area'));
    });

    test('an image with bits other than 1', () {
      for (final bits in [0, 2, 8]) {
        expect(
          () => decode(imageRecord(bits: bits)),
          refuses('$bits bits'),
          reason: '$bits',
        );
      }
    });

    test('an image whose Decode has other than 0 or 2 numbers', () {
      for (final count in [1, 3]) {
        expect(
          () => decode(imageRecord(decodes: count)),
          refuses('Decode with $count'),
          reason: '$count',
        );
      }
    });

    test('accepts an image with a Decode of 0 or 2 numbers', () {
      for (final count in [0, 2]) {
        expect(decode(imageRecord(decodes: count)).operators.images.length, 1);
      }
    });

    test('an image whose data is not ceil(width / 8) * height bytes', () {
      expect(
        decode(imageRecord(width: 9, height: 2, data: 4)).operators.length,
        1,
      );
      for (final (width, height, data) in [
        (9, 2, 2),
        (9, 2, 3),
        (9, 2, 5),
        (8, 1, 0),
        (8, 3, 4),
      ]) {
        expect(
          () => decode(imageRecord(width: width, height: height, data: data)),
          refuses('image data of $data bytes'),
          reason: '$width x $height, $data bytes',
        );
      }
    });

    test('a name without its leading /', () {
      for (final name in [
        <int>[],
        [0x41],
        [0x41, 0x2f],
      ]) {
        final record = rawRecord(
          names: [name],
          ops: [code['gs']!],
          misc: ints([0]),
        );

        expect(() => decode(record), refuses('leading /'), reason: '$name');
      }
    });

    test('a name that no operator uses', () {
      final unusedAlone = rawRecord(
        names: [
          [0x2f, 0x41],
        ],
      );
      final oneOfTwo = rawRecord(
        names: [
          [0x2f, 0x41],
          [0x2f, 0x42],
        ],
        ops: [code['gs']!],
        misc: ints([1]),
      );

      expect(() => decode(unusedAlone), refuses('no operator uses'));
      expect(() => decode(oneOfTwo), refuses('no operator uses'));
    });

    test('a BDC whose first operand is not /OC', () {
      for (final name in [
        [0x2f, 0x41],
        [0x2f, 0x4f, 0x43, 0x30],
        [0x2f, 0x4f],
        [0x2f, 0x6f, 0x63],
      ]) {
        final record = rawRecord(
          names: [
            name,
            [0x2f, 0xff],
          ],
          ops: [code['BDC']!],
          misc: ints([0, 1, 0]),
        );

        expect(() => decode(record), refuses('/OC'), reason: '$name');
      }
    });

    test('accepts a BDC that starts with /OC', () {
      final record = rawRecord(
        names: [
          oc,
          [0x2f, 0x50],
        ],
        ops: [code['BDC']!],
        misc: ints([0, 1, 2]),
      );

      expect(decode(record).operators.arguments, [0, 1, 2]);
    });

    test('an image dimension outside 32 bits', () {
      final record = rawRecord(
        names: [
          [0x2f, 0x41],
        ],
        ops: [code['DI']!],
        misc: [
          ...ints([0, 1 << 31, 1, 1, 1, 0, 1]),
          0xa5,
        ],
      );

      expect(() => decode(record), refuses('32 bits'));
    });

    test('accepts 2^20 operators and refuses one more', () {
      final n = code['n']!;

      expect(
        decode(rawRecord(ops: List.filled(1 << 20, n))).operators.length,
        1 << 20,
      );
      expect(
        () => decode(rawRecord(ops: List.filled((1 << 20) + 1, n))),
        refuses('more than 1048576 operators after REF expansion'),
      );
    });

    test('a REF whose expansion takes the record over 2^20 operators', () {
      final table = parseSharedTable(
        encodeTable([
          [
            const FlatOp('l', path: [2000, 0]),
            const FlatOp('c', path: [2000, 2000, 0, 2000, 0, 0]),
            const FlatOp('h'),
          ],
        ]),
        pack: pack,
      );
      Uint8List record(int plain) => rawRecord(
        ops: [...List.filled(plain, code['n']!), code['REF']!],
        coords: signed([0, 0]),
        misc: ints([0]),
      );

      expect(
        decode(record((1 << 20) - 4), table: table).operators.length,
        1 << 20,
      );
      expect(
        () => decode(record((1 << 20) - 3), table: table),
        refuses('after REF expansion'),
      );
    });

    test('a non-shortest integer', () {
      expect(
        () => decode(Uint8List.fromList([0x80, 0x00])),
        refuses('shortest'),
      );
    });

    test('an integer of more than 9 bytes', () {
      final record = Uint8List.fromList([...List.filled(9, 0xff), 0x01]);

      expect(() => decode(record), refuses('9 bytes'));
    });

    test('an integer cut short', () {
      expect(() => decode(Uint8List.fromList([0x80])), refuses('truncated'));
      expect(() => decode(Uint8List(0)), refuses('truncated'));
    });
  });
}
