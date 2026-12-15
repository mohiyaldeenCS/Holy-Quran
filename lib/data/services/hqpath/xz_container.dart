import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../../domain/models/pack_failure.dart';
import 'byte_reader.dart';

const _maxOutput = 64 << 20;

/// What preset 9 uses: no pack asks for more.
const _maxDictionary = 64 << 20;

/// LZMA2's dictionary byte for [_maxDictionary].
const _maxDictionaryByte = 28;
const _lzma2 = 0x21;
const _oneFilter = 0x03;
const _sizeFlags = [0x40, 0x80];
const _headerLength = 12;
const _footerLength = 12;
const _magic = [0xfd, 0x37, 0x7a, 0x58, 0x5a, 0x00];
const _footerMagic = [0x59, 0x5a];
const _crc32 = 0x01;

/// The payload of one xz container (docs/CONTENT_PACKS.md, "Compression"):
/// exactly one stream of one block, checked with CRC32, with no stream
/// padding and no byte after it, filtered by LZMA2 alone (the decoder would
/// also take x86 BCJ). The structure is read here; the check, and the CRCs of
/// header, index and footer, by `package:archive`'s decoder.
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
  _checkFilters(data, indexStart, pack, what);
  return size;
}

/// The block's filter chain is one LZMA2 filter whose dictionary is at most
/// [_maxDictionary].
void _checkFilters(Uint8List data, int indexStart, String pack, String what) {
  final headerLength = (data[_headerLength] + 1) * 4;
  if (data[_headerLength] == 0 || _headerLength + headerLength > indexStart) {
    refuse(pack, '$what: xz block header does not fit');
  }
  final header = ByteReader(
    data,
    pack: pack,
    what: '$what: xz block header',
    start: _headerLength + 1,
    end: _headerLength + headerLength - 4,
  );
  final flags = header.byte();
  if (flags & _oneFilter != 0) header.fail('more than one filter');
  for (final size in _sizeFlags) {
    if (flags & size != 0) header.uvarint();
  }
  if (header.uvarint() != _lzma2 || header.uvarint() != 1) {
    header.fail('the filter is not LZMA2');
  }
  if (header.byte() > _maxDictionaryByte) {
    header.fail('LZMA2 dictionary over 64 MiB');
  }
}
