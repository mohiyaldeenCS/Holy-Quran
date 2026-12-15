import 'dart:typed_data';

import '../../../domain/models/pack_failure.dart';

/// Refuses a drawing file: every check of the `hqpath` decoder ends here.
Never refuse(String pack, String reason) =>
    throw PackInconsistent(pack, reason);

/// Reads the integers of docs/CONTENT_PACKS.md, "Integers on disk", from one
/// range of a byte array. It never reads past its range.
final class ByteReader {
  ByteReader(
    this._bytes, {
    required this.pack,
    required this.what,
    int start = 0,
    int? end,
  }) : _position = start,
       _end = end ?? _bytes.length;

  final Uint8List _bytes;
  final String pack;

  /// Names the stream in a refusal.
  final String what;
  final int _end;
  int _position;

  int get position => _position;
  bool get atEnd => _position == _end;
  int get remaining => _end - _position;

  Never fail(String reason) => refuse(pack, '$what: $reason');

  /// Unsigned LEB128 of at most 9 bytes, in its shortest form.
  int uvarint() {
    var value = 0;
    for (var count = 1, shift = 0; ; count++, shift += 7) {
      if (_position >= _end) fail('truncated integer');
      final byte = _bytes[_position++];
      value |= (byte & 0x7f) << shift;
      if (byte & 0x80 == 0) {
        if (byte == 0 && count > 1) fail('integer not in its shortest form');
        return value;
      }
      if (count == 9) fail('integer longer than 9 bytes');
    }
  }

  /// Zigzag over [uvarint]: its range is -2^62..2^62-1.
  int svarint() {
    final raw = uvarint();
    return (raw >> 1) ^ -(raw & 1);
  }

  int byte() {
    if (_position >= _end) fail('truncated');
    return _bytes[_position++];
  }

  /// A copy of the next [length] bytes.
  Uint8List take(int length) {
    final start = skip(length);
    return Uint8List.fromList(
      Uint8List.sublistView(_bytes, start, start + length),
    );
  }

  /// Moves over [length] bytes and returns where they began.
  int skip(int length) {
    if (length < 0 || length > remaining) fail('truncated');
    final start = _position;
    _position += length;
    return start;
  }
}
