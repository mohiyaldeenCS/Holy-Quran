import 'dart:typed_data';

import 'byte_reader.dart';
import 'operator_codes.dart';
import 'xz_container.dart';

/// A part's shared subpaths (docs/CONTENT_PACKS.md, "Shared subpaths"): per
/// entry, the operators `l c v y h` and their coordinates relative to the
/// subpath's `m`. Immutable typed data, so it can be sent to another isolate.
final class SharedTable {
  SharedTable({
    required this.operators,
    required this.operatorStarts,
    required this.coordinates,
    required this.coordinateStarts,
  });

  /// A table with no entry.
  factory SharedTable.empty() => SharedTable(
    operators: Uint8List(0),
    operatorStarts: Int32List(1),
    coordinates: Int64List(0),
    coordinateStarts: Int32List(1),
  );

  /// The operator codes of all entries, one after the other.
  final Uint8List operators;

  /// Entry `i` owns `operators[operatorStarts[i]..operatorStarts[i + 1]]`.
  final Int32List operatorStarts;
  final Int64List coordinates;
  final Int32List coordinateStarts;

  int get length => operatorStarts.length - 1;
}

/// An entry is a subpath of at least 8 coordinate numbers after its `m`.
const _minEntryCoordinates = 8;

/// A relative coordinate is the difference of two 32-bit ones.
int _relative(ByteReader reader, int value) {
  if (value.abs() >= 1 << 32) reader.fail('coordinate outside 33 bits');
  return value;
}

/// Decodes `part.shared`, an xz container of a table.
SharedTable decodeSharedTable(Uint8List container, {required String pack}) =>
    parseSharedTable(
      unpackXz(container, pack: pack, what: 'part.shared'),
      pack: pack,
    );

/// Decodes a table that is not compressed.
SharedTable parseSharedTable(Uint8List raw, {required String pack}) {
  const what = 'shared table';
  final head = ByteReader(raw, pack: pack, what: what);
  final opsLength = head.uvarint();
  final opsStart = head.skip(opsLength);
  final ops = ByteReader(
    raw,
    pack: pack,
    what: what,
    start: opsStart,
    end: opsStart + opsLength,
  );
  final coords = ByteReader(raw, pack: pack, what: what, start: head.position);

  final operators = <int>[];
  final operatorStarts = <int>[0];
  final coordinates = <int>[];
  final coordinateStarts = <int>[0];
  final entryCount = ops.uvarint();
  for (var entry = 0; entry < entryCount; entry++) {
    final opCount = ops.uvarint();
    var x = 0;
    var y = 0;
    for (var i = 0; i < opCount; i++) {
      final code = ops.byte();
      final pairs = tablePairs[code];
      if (pairs == null) ops.fail('operator code $code is not l c v y h');
      operators.add(code);
      for (var pair = 0; pair < pairs; pair++) {
        x = _relative(coords, x + coords.svarint());
        y = _relative(coords, y + coords.svarint());
        coordinates
          ..add(x)
          ..add(y);
      }
    }
    if (coordinates.length - coordinateStarts.last < _minEntryCoordinates) {
      ops.fail('an entry with fewer than $_minEntryCoordinates coordinates');
    }
    operatorStarts.add(operators.length);
    coordinateStarts.add(coordinates.length);
  }
  if (!ops.atEnd) ops.fail('operators end before their length');
  if (!coords.atEnd) coords.fail('coordinates end before the table does');
  return SharedTable(
    operators: Uint8List.fromList(operators),
    operatorStarts: Int32List.fromList(operatorStarts),
    coordinates: Int64List.fromList(coordinates),
    coordinateStarts: Int32List.fromList(coordinateStarts),
  );
}
