import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/hqpath/xz_container.dart';
import 'package:holyquran/domain/models/pack_failure.dart';

import '../../../../testing/packs/hqpath_xz.dart';
import 'hqpath_support.dart';

void main() {
  final payload = Uint8List.fromList([for (var i = 0; i < 300; i++) i * 7]);
  Uint8List unpack(Uint8List data) =>
      unpackXz(data, pack: pack, what: 'record 0');

  Uint8List flip(Uint8List data, int at) =>
      Uint8List.fromList(data)..[at] ^= 0x01;

  /// [container] with its block header's fields (after the size byte) set
  /// to [fields], zero-padded to the same length, and its CRC32 made again.
  Uint8List withBlockHeader(Uint8List container, List<int> fields) {
    final length = (container[12] + 1) * 4;
    final header = Uint8List(length - 4)
      ..[0] = container[12]
      ..setAll(1, fields);
    final crc = ByteData(4)..setUint32(0, getCrc32(header), Endian.little);
    return Uint8List.fromList([
      ...container.sublist(0, 12),
      ...header,
      ...crc.buffer.asUint8List(),
      ...container.sublist(12 + length),
    ]);
  }

  const lzma2 = [0x21, 0x01];

  group('unpackXz', () {
    test('accepts one stream of one block with CRC32', () {
      expect(unpack(xzContainer(payload)), payload);
    });

    test('accepts a payload of several LZMA2 chunks', () {
      final large = Uint8List.fromList([
        for (var i = 0; i < 70000; i++) i % 251,
      ]);

      expect(unpack(xzContainer(large)), large);
    });

    test('accepts a block that needs padding to a multiple of 4', () {
      for (var length = 1; length < 9; length++) {
        final data = Uint8List.fromList(List.filled(length, 3));

        expect(unpack(xzContainer(data)), data, reason: '$length bytes');
      }
    });

    test('refuses two streams', () {
      final two = Uint8List.fromList([
        ...xzContainer(payload),
        ...xzContainer(payload),
      ]);

      expect(() => unpack(two), refuses('one stream of one block'));
    });

    test('refuses two blocks', () {
      final blocks = xzBlocks([payload, payload]);

      expect(() => unpack(blocks), refuses('not one block'));
    });

    test('the two-block helper builds a container the decoder reads', () {
      final blocks = xzBlocks([payload, payload]);

      expect(XZDecoder().decodeBytes(blocks, verify: true), [
        ...payload,
        ...payload,
      ]);
      expect(
        XZDecoder().decodeBytes(xzBlocks([payload]), verify: true),
        payload,
      );
    });

    test('refuses stream padding', () {
      final padded = Uint8List.fromList([...xzContainer(payload), 0, 0, 0, 0]);

      expect(() => unpack(padded), refuses('stream footer not found'));
    });

    test('refuses a byte after the stream', () {
      final trailing = Uint8List.fromList([...xzContainer(payload), 7]);

      expect(() => unpack(trailing), refuses('stream footer not found'));
    });

    test('refuses a byte before the stream', () {
      final leading = Uint8List.fromList([7, ...xzContainer(payload)]);

      expect(() => unpack(leading), refuses('xz'));
    });

    test('refuses a CRC64, a SHA-256 and no check', () {
      for (final check in [XZCheck.crc64, XZCheck.sha256, XZCheck.none]) {
        expect(
          () => unpack(xzContainer(payload, check: check)),
          refuses('check is not CRC32'),
          reason: '$check',
        );
      }
    });

    test('refuses a payload that fails its CRC32', () {
      expect(() => unpack(xzWithBadCheck(xzContainer(payload))), refuses('xz'));
    });

    test('refuses a damaged check value', () {
      final container = xzContainer(payload);
      final indexLength =
          (ByteData.sublistView(container)
                  .getUint32(container.length - 8, Endian.little) +
              1) *
          4;
      final checkAt = container.length - 12 - indexLength - 1;

      expect(() => unpack(flip(container, checkAt)), refuses('xz'));
    });

    test('refuses damage to the stream header, index and footer', () {
      final container = xzContainer(payload);
      final length = container.length;
      for (final at in [
        7,
        8,
        9,
        length - 20,
        length - 16,
        length - 12,
        length - 9,
      ]) {
        expect(
          () => unpack(flip(container, at)),
          refuses('xz'),
          reason: 'byte $at',
        );
      }
    });

    test('refuses a container that is too short or has no magic', () {
      expect(() => unpack(Uint8List(0)), refuses('too short'));
      expect(() => unpack(Uint8List(23)), refuses('too short'));
      expect(() => unpack(Uint8List(40)), refuses('stream header not found'));
    });

    test('refuses a truncated container', () {
      final container = xzContainer(payload);

      expect(
        () => unpack(container.sublist(0, container.length - 4)),
        refuses('xz'),
      );
    });

    test('refuses a block that is cut inside the stored data', () {
      final container = xzContainer(payload);
      final cut = Uint8List.fromList([
        ...container.sublist(0, 30),
        ...container.sublist(container.length - 24),
      ]);

      expect(() => unpack(cut), refuses('xz'));
    });

    test('accepts an LZMA2 dictionary of 64 MiB, preset 9\'s', () {
      final container = withBlockHeader(xzContainer(payload), [
        0x00,
        ...lzma2,
        28,
      ]);

      expect(unpack(container), payload);
    });

    test('refuses an LZMA2 dictionary over 64 MiB', () {
      final container = withBlockHeader(xzContainer(payload), [
        0x00,
        ...lzma2,
        29,
      ]);

      expect(() => unpack(container), refuses('dictionary over 64 MiB'));
    });

    test('refuses the x86 BCJ filter that package:archive accepts', () {
      // No byte of the payload is E8 or E9, so x86 BCJ leaves it unchanged.
      final plain = Uint8List.fromList(List.filled(300, 0x41));
      final container = withBlockHeader(xzContainer(plain), [
        0x01,
        0x04,
        0x00,
        ...lzma2,
        0x16,
      ]);

      expect(XZDecoder().decodeBytes(container, verify: true), plain);
      expect(() => unpack(container), refuses('more than one filter'));
    });

    test('refuses a filter other than LZMA2', () {
      final container = withBlockHeader(xzContainer(payload), [
        0x00,
        0x03,
        0x01,
        0x00,
      ]);

      expect(() => unpack(container), refuses('not LZMA2'));
    });

    test('names the pack and the stream', () {
      expect(
        () => unpackXz(Uint8List(0), pack: 'p1', what: 'part.shared'),
        throwsA(
          isA<PackInconsistent>()
              .having((f) => f.pack, 'pack', 'p1')
              .having((f) => f.reason, 'reason', startsWith('part.shared: ')),
        ),
      );
    });
  });
}
