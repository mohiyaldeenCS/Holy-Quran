import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../../domain/models/pack_failure.dart';
import 'byte_reader.dart';

const _maxOutput = 64 << 20;

/// What preset 9 uses: no pack asks for more.
const _maxDictionary = 64 << 20;
const _headerLength = 12;
const _footerLength = 12;
const _magic = [0xfd, 0x37, 0x7a, 0x58, 0x5a, 0x00];
const _footerMagic = [0x59, 0x5a];
const _crc32 = 0x01;

/// The payload of one xz container (docs/CONTENT_PACKS.md, "Compression"):
/// exactly one stream of one block, checked with CRC32, with no stream
/// padding and no byte after it. The structure is read here; the check, and
/// the CRCs of header, index and footer, by `package:archive`'s decoder.
Uint8List unpackXz(
  Uint8List data, {
  required String pack,
  required String what,
}) {
  final size = _checkStructure(data, pack, what);
  final Uint8List payload;
  try {
    payload = XZDecoder(maxDictionarySize: _maxDictionary)
        .decodeBytes(data, verify: true, maxOutputSize: _maxOutput);
  } on PackFailure {
    rethrow;
  } catch (error) {
    // The decoder reads untrusted bytes and reports through several types.
    refuse(pack, '$what: xz data refused ($error)');
  }
  if (payload.length != size) {
    refuse(pack, '$what: xz data does not match its index');
  }
  return payload;
}

/// Returns the uncompressed size the index records.
int _checkStructure(Uint8List data, String pack, String what) {
  Never fail(String reason) => refuse(pack, '$what: xz $reason');

  if (data.length < _headerLength + _footerLength) fail('container too short');
  for (var i = 0; i < _magic.length; i++) {
    if (data[i] != _magic[i]) fail('stream header not found');
  }
  if (data[6] != 0 || data[7] != _crc32) fail('check is not CRC32');

  final end = data.length;
  if (data[end - 2] != _footerMagic[0] || data[end - 1] != _footerMagic[1]) {
    fail('stream footer not found (padding or bytes after the stream)');
  }
  if (data[end - 4] != data[6] || data[end - 3] != data[7]) {
    fail('footer flags differ from the header');
  }
  final backward = ByteData.sublistView(data).getUint32(end - 8, Endian.little);
  final indexLength = (backward + 1) * 4;
  final indexStart = end - _footerLength - indexLength;
  if (indexStart < _headerLength) fail('index outside the container');

  final reader = ByteReader(
    data,
    pack: pack,
    what: '$what: xz index',
    start: indexStart,
    end: end - _footerLength - 4,
  );
  if (reader.byte() != 0) fail('index indicator not found');
  if (reader.uvarint() != 1) fail('container is not one block');
  final unpadded = reader.uvarint();
  final size = reader.uvarint();
  while ((reader.position - indexStart) % 4 != 0) {
    if (reader.byte() != 0) fail('index padding is not zero');
  }
  if (!reader.atEnd) fail('index has the wrong length');

  final blockEnd = _headerLength + ((unpadded + 3) & ~3);
  if (blockEnd != indexStart) fail('container is not one stream of one block');
  if (size > _maxOutput) fail('data too large');
  return size;
}
