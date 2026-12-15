import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/hqpath/hqpath.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/page_drawing.dart';

import '../../../../testing/packs/hqpath_encoder.dart';
import 'hqpath_vectors.dart';

export 'hqpath_vectors.dart' show pack;

/// Expects a [PackInconsistent] whose reason holds [reason].
Matcher refuses(String reason) => throwsA(
  isA<PackInconsistent>().having(
    (failure) => failure.reason,
    'reason',
    contains(reason),
  ),
);

/// A `page.drawing`: each uncompressed record in its own container.
Uint8List pageBlob(List<Uint8List> rawRecords) {
  final out = BytesBuilder();
  for (final raw in rawRecords) {
    final container = xzContainer(raw);
    out
      ..add(uvarint(container.length))
      ..add(container);
  }
  return out.takeBytes();
}

/// A `page.drawing` from the operators of its five records, `REF` written
/// as given against [table].
Uint8List pageBlobOf(
  List<List<FlatOp>> records, {
  List<List<FlatOp>> table = const [],
}) {
  assert(records.length == 5);
  return pageBlob([
    for (final record in records) encodeRecord(record, table: table),
  ]);
}

/// Decodes page [index] of [part] with its own table.
PageDrawing decodeOf(EncodedPart part, int index, {int page = 1}) =>
    decodePageDrawing(
      part.drawings[index],
      decodeSharedTable(part.shared, pack: pack),
      page: page,
      pack: pack,
    );

final emptyTable = SharedTable.empty();

/// The operators a drawing holds, read back by the table of
/// [PageDrawing]'s documentation, to compare with the flat source.
List<FlatOp> flatOf(PageDrawing drawing) {
  final reader = _DrawingReader(drawing);
  return [for (final code in drawing.operators) reader.read(_tokens[code]!)];
}

final _tokens = {
  for (final entry in hqpathCodes.entries) entry.value: entry.key,
};

final class _DrawingReader {
  _DrawingReader(this._drawing);

  final PageDrawing _drawing;
  int _coordinate = 0;
  int _decimal = 0;
  int _argument = 0;
  int _image = 0;

  List<int> _path(int count) => [
    for (var i = 0; i < count; i++) _drawing.coordinates[_coordinate++],
  ];

  List<FlatDecimal> _decimals(int count) => [
    for (var i = 0; i < count; i++)
      FlatDecimal(
        _drawing.decimalDigits[_decimal],
        _drawing.decimalPlaces[_decimal++],
      ),
  ];

  int _next() => _drawing.arguments[_argument++];

  String _name() => String.fromCharCodes(_drawing.names[_next()]);

  FlatOp read(String op) => switch (op) {
    'm' || 'l' => FlatOp(op, path: _path(2)),
    'c' => FlatOp(op, path: _path(6)),
    'v' || 'y' || 're' => FlatOp(op, path: _path(4)),
    'cm' => FlatOp(op, decimals: _decimals(6)),
    'k' => FlatOp(op, decimals: _decimals(4)),
    'g' || 'TL' || 'scn' => FlatOp(op, decimals: _decimals(1)),
    'gs' || 'cs' => FlatOp(op, names: [_name()]),
    'BDC' => FlatOp(op, names: [_name(), _name()], ints: [_next()]),
    'BX' => FlatOp(op, names: [_name()], decimals: _decimals(10)),
    'DI' => _readImage(op),
    _ => FlatOp(op),
  };

  FlatOp _readImage(String op) {
    final name = _name();
    final ints = [_next(), _next(), _next(), _next()];
    return FlatOp(
      op,
      names: [name],
      ints: ints,
      decimals: _decimals(_next()),
      bytes: _drawing.images[_image++].bytes,
    );
  }
}
