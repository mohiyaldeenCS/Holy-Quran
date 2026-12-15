import 'dart:typed_data';

import 'package:archive/archive.dart';

import 'hqpath_varint.dart';

/// The xz container `hqpath` stores records and tables in: one stream, one
/// block, CRC32. `package:archive` only stores LZMA2 uncompressed, which is
/// valid xz and enough for tests.
Uint8List xzContainer(Uint8List payload, {XZCheck check = XZCheck.crc32}) =>
    Uint8List.fromList(XZEncoder().encodeBytes(payload, check: check));

/// A container of one stream that holds [payloads], one block each.
Uint8List xzBlocks(List<Uint8List> payloads) {
  final blocks = BytesBuilder();
  final index = BytesBuilder()
    ..addByte(0)
    ..add(uvarint(payloads.length));
  var streamFlags = Uint8List(2);
  for (final payload in payloads) {
    final single = xzContainer(payload);
    streamFlags = single.sublist(6, 8);
    final indexLength =
        (ByteData.sublistView(single)
                .getUint32(single.length - 8, Endian.little) +
            1) *
        4;
    final indexStart = single.length - 12 - indexLength;
    // The single index is `00 01 unpadded uncompressed`, padded.
    final fields = _readIndex(single.sublist(indexStart + 2));
    final padded = (fields.$1 + 3) & ~3;
    blocks.add(single.sublist(12, 12 + padded));
    index
      ..add(uvarint(fields.$1))
      ..add(uvarint(fields.$2));
  }
  while (index.length % 4 != 0) {
    index.addByte(0);
  }
  final indexBytes = index.takeBytes();

  final out = BytesBuilder();
  out
    ..add([0xfd, 0x37, 0x7a, 0x58, 0x5a, 0x00])
    ..add(streamFlags)
    ..add(_u32(getCrc32(streamFlags)))
    ..add(blocks.takeBytes())
    ..add(indexBytes)
    ..add(_u32(getCrc32(indexBytes)));
  final footer = BytesBuilder()
    ..add(_u32((indexBytes.length + 4) ~/ 4 - 1))
    ..add(streamFlags);
  out
    ..add(_u32(getCrc32(footer.toBytes())))
    ..add(footer.takeBytes())
    ..add([0x59, 0x5a]);
  return out.takeBytes();
}

/// [container] with the first stored byte of its block changed, so that the
/// CRC32 no longer matches.
Uint8List xzWithBadCheck(Uint8List container) {
  final bad = Uint8List.fromList(container);
  final blockHeader = (bad[12] + 1) * 4;
  bad[12 + blockHeader + 3] ^= 0x01;
  return bad;
}

Uint8List _u32(int value) =>
    (ByteData(4)..setUint32(0, value, Endian.little)).buffer.asUint8List();

(int, int) _readIndex(Uint8List bytes) {
  var position = 0;
  int next() {
    var value = 0;
    for (var shift = 0; ; shift += 7) {
      final byte = bytes[position++];
      value |= (byte & 0x7f) << shift;
      if (byte & 0x80 == 0) return value;
    }
  }

  return (next(), next());
}
