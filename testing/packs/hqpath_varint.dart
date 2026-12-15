import 'dart:typed_data';

/// `uvarint`: unsigned LEB128 of at most 9 bytes, shortest form.
Uint8List uvarint(int value) {
  if (value < 0) throw ArgumentError.value(value, 'value', 'is negative');
  final out = <int>[];
  var rest = value;
  while (rest >= 0x80) {
    out.add((rest & 0x7f) | 0x80);
    rest >>= 7;
  }
  out.add(rest);
  if (out.length > 9) throw ArgumentError.value(value, 'value', 'over 9 bytes');
  return Uint8List.fromList(out);
}

/// `svarint`: zigzag, then [uvarint]; the range is -2^62..2^62-1.
Uint8List svarint(int value) {
  if (value < -(1 << 62) || value >= 1 << 62) {
    throw ArgumentError.value(value, 'value', 'outside 63 bits');
  }
  return uvarint(value >= 0 ? value * 2 : -value * 2 - 1);
}
