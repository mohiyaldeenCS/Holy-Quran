import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/hqpath/byte_reader.dart';
import 'package:holyquran/domain/models/pack_failure.dart';

import '../../../../testing/packs/hqpath_varint.dart';
import 'hqpath_support.dart';

void main() {
  ByteReader reader(List<int> bytes, {int start = 0, int? end}) => ByteReader(
    Uint8List.fromList(bytes),
    pack: pack,
    what: 'test',
    start: start,
    end: end,
  );

  group('ByteReader.uvarint', () {
    test('reads the shortest form of each width', () {
      for (final value in [
        0,
        1,
        127,
        128,
        16383,
        16384,
        (1 << 56) - 1,
        1 << 56,
      ]) {
        expect(reader(uvarint(value)).uvarint(), value, reason: '$value');
      }
    });

    test('reads the largest value, 9 bytes below 2^63', () {
      final largest = [...List.filled(8, 0xff), 0x7f];

      expect(reader(largest).uvarint(), (1 << 63) - 1);
    });

    test('refuses a non-shortest form', () {
      expect(() => reader([0x80, 0x00]).uvarint(), refuses('shortest'));
      expect(() => reader([0xff, 0x80, 0x00]).uvarint(), refuses('shortest'));
    });

    test('refuses a tenth byte', () {
      expect(
        () => reader([...List.filled(9, 0x80), 0x01]).uvarint(),
        refuses('longer than 9 bytes'),
      );
    });

    test('refuses a truncated integer and an empty range', () {
      expect(() => reader([0x80]).uvarint(), refuses('truncated'));
      expect(() => reader([]).uvarint(), refuses('truncated'));
    });

    test('does not read past its range', () {
      expect(() => reader([5, 6], end: 1).uvarint(), returnsNormally);
      expect(
        () => reader([0x85, 0x01], end: 1).uvarint(),
        refuses('truncated'),
      );
    });

    test('names the pack and the stream in a refusal', () {
      expect(
        () => reader([]).uvarint(),
        throwsA(
          isA<PackInconsistent>()
              .having((f) => f.pack, 'pack', pack)
              .having((f) => f.reason, 'reason', startsWith('test: ')),
        ),
      );
    });
  });

  group('ByteReader.svarint', () {
    test('zigzags: 0, -1, 1, -2', () {
      expect(reader([0]).svarint(), 0);
      expect(reader([1]).svarint(), -1);
      expect(reader([2]).svarint(), 1);
      expect(reader([3]).svarint(), -2);
    });

    test('reads the ends of -2^62..2^62-1', () {
      for (final value in [-(1 << 62), (1 << 62) - 1, -1000, 1000]) {
        expect(reader(svarint(value)).svarint(), value, reason: '$value');
      }
    });
  });

  group('ByteReader.take and skip', () {
    test('copy the bytes and advance', () {
      final source = Uint8List.fromList([1, 2, 3, 4]);
      final r = ByteReader(source, pack: pack, what: 'test', start: 1);

      final taken = r.take(2);
      source[1] = 99;

      expect(taken, [2, 3]);
      expect(r.position, 3);
      expect(r.remaining, 1);
      expect(r.atEnd, isFalse);
      expect(r.byte(), 4);
      expect(r.atEnd, isTrue);
    });

    test('refuse a length beyond the range', () {
      expect(() => reader([1, 2]).take(3), refuses('truncated'));
      expect(() => reader([1, 2]).skip(3), refuses('truncated'));
      expect(() => reader([]).byte(), refuses('truncated'));
    });
  });
}
