// Reads the directory written by export.py (outside the repository).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'pages_codec.dart';

class Bundle {
  Bundle(this.dir)
    : manifest = jsonDecode(
        File('$dir/manifest.json').readAsStringSync(),
      ) as Map<String, dynamic>;
  final String dir;
  final Map<String, dynamic> manifest;

  List<int> get pages => [
    for (final k in (manifest['pages'] as Map<String, dynamic>).keys)
      int.parse(k),
  ]..sort();
  List<int> get vectorPages =>
      (manifest['vector_pages'] as List<dynamic>).cast<int>();

  int partOf(int page) {
    for (final p in manifest['parts'] as List<dynamic>) {
      if ((p as Map<String, dynamic>)['pages'].contains(page) as bool)
        return p['part'] as int;
    }
    throw StateError('page $page in no part');
  }

  int xzBytes(int page) =>
      ((manifest['pages'] as Map<String, dynamic>)['$page']['xz']
              as List<dynamic>)
          .cast<int>()
          .reduce((a, b) => a + b);

  String dumpSha(int page) =>
      (manifest['pages'] as Map<String, dynamic>)['$page']['dump_sha256']
          as String;

  Uint8List tableXz(int part) =>
      File('$dir/part_${part.toString().padLeft(2, '0')}.table.xz')
          .readAsBytesSync();

  List<Uint8List> pageXz(int page) => [
    for (var k = 0; k < 5; k++)
      File('$dir/page_${page.toString().padLeft(3, '0')}.r$k.xz')
          .readAsBytesSync(),
  ];

  Uint8List vectorDump(int page) =>
      File('$dir/page_${page.toString().padLeft(3, '0')}.dump')
          .readAsBytesSync();
}

/// xz container, then the record parser, for the five records of one page.
List<Record> decodePage(
  List<Uint8List> blobs,
  SharedTable table, {
  bool verify = true,
}) => [for (final b in blobs) decodeRecord(unxz(b, verify: verify), table)];

Uint8List dumpPage(List<Record> records) {
  final out = BytesBuilder();
  for (var k = 0; k < records.length; k++) {
    out.add('#record $k\n'.codeUnits);
    out.add(dumpRecord(records[k]));
  }
  return out.toBytes();
}

class Stats {
  Stats(List<int> micros) : _s = (List<int>.of(micros)..sort());
  final List<int> _s;
  int get min => _s.first;
  int get max => _s.last;
  double get median => _s.length.isOdd
      ? _s[_s.length ~/ 2].toDouble()
      : (_s[_s.length ~/ 2 - 1] + _s[_s.length ~/ 2]) / 2;
  int pct(double p) => _s[((_s.length - 1) * p).ceil()];
  double get mean => _s.reduce((a, b) => a + b) / _s.length;
  @override
  String toString() =>
      'n=${_s.length} median ${(median / 1000).toStringAsFixed(2)} ms, p99 ${(pct(0.99) / 1000).toStringAsFixed(2)} ms, '
      'mean ${(mean / 1000).toStringAsFixed(2)} ms, min ${(min / 1000).toStringAsFixed(2)}, max ${(max / 1000).toStringAsFixed(2)}';
}
