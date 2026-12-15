import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../domain/models/page_drawing.dart';
import 'byte_reader.dart';
import 'drawing_dump.dart';
import 'fill_tracker.dart';
import 'name_pool.dart';
import 'operator_buffer.dart';
import 'page_join.dart';
import 'record_decoder.dart';
import 'shared_table.dart';
import 'xz_container.dart';

export 'record_decoder.dart' show DecodedRecord, decodeRecord;
export 'shared_table.dart' show SharedTable, decodeSharedTable;

const _recordCount = 5;

/// Decodes `page.drawing` (docs/CONTENT_PACKS.md, "The drawing (`hqpath` 1)"):
/// five records joined into the page's operator list, with the fill of every
/// painting operator. Pure and synchronous, with sendable input and output,
/// so that the caller can run it on another isolate. Refusals are thrown as
/// `PackInconsistent`.
PageDrawing decodePageDrawing(
  Uint8List blob,
  SharedTable table, {
  required int page,
  required String pack,
}) {
  final (records, pool) = _decodeRecords(blob, table, pack);
  final joined = joinRecords(records, pack: pack);
  return joined.toDrawing(
    page: page,
    names: List.of(pool.names, growable: false),
    fills: computeFills(joined, pack: pack),
  );
}

/// The canonical dump of the page: `#record K` and the record's dump, for
/// K 0 to 4.
String dumpPage(Uint8List blob, SharedTable table, {required String pack}) {
  final (records, pool) = _decodeRecords(blob, table, pack);
  final out = StringBuffer();
  for (final (k, record) in records.indexed) {
    out
      ..write('#record $k\n')
      ..write(dumpOperators(record, pool));
  }
  return out.toString();
}

/// `drawing_sha256`: the lowercase hex SHA-256 of [dumpPage].
String pageDrawingSha256(
  Uint8List blob,
  SharedTable table, {
  required String pack,
}) =>
    sha256.convert(ascii.encode(dumpPage(blob, table, pack: pack))).toString();

(List<OperatorBuffer>, NamePool) _decodeRecords(
  Uint8List blob,
  SharedTable table,
  String pack,
) {
  final reader = ByteReader(blob, pack: pack, what: 'page.drawing');
  final pool = NamePool();
  final records = <OperatorBuffer>[];
  for (var k = 0; k < _recordCount; k++) {
    final container = reader.take(reader.uvarint());
    final raw = unpackXz(container, pack: pack, what: 'record $k');
    records.add(decodeRecord(raw, table, pack: pack, pool: pool).operators);
  }
  if (!reader.atEnd) reader.fail('bytes after the fifth record');
  return (records, pool);
}
