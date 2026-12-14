// Spike S2c, decode cost. Compile with `dart compile exe bin/bench.dart`.
//   bench <dir written by export.py> [runs]
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pages_render_spike/bundle.dart';
import 'package:pages_render_spike/pages_codec.dart';

Future<void> main(List<String> args) async {
  final b = Bundle(args[0]);
  final runs = args.length > 1 ? int.parse(args[1]) : 200;
  final tables = <int, SharedTable>{};
  SharedTable table(int part) =>
      tables.putIfAbsent(part, () => decodeTable(unxz(b.tableXz(part))));

  // 1. Equality with the Python decoder.
  var vectorOk = 0;
  for (final n in b.vectorPages) {
    final got = dumpPage(decodePage(b.pageXz(n), table(b.partOf(n))));
    final want = b.vectorDump(n);
    if (got.length != want.length || !_same(got, want)) {
      stdout.writeln('MISMATCH page $n: ${got.length} vs ${want.length} bytes');
      exit(1);
    }
    vectorOk++;
  }
  stdout.writeln(
    'byte-for-byte equal to the Python decoder: $vectorOk pages (${b.vectorPages.join(' ')})',
  );
  var shaOk = 0;
  for (final n in b.pages) {
    final sha = sha256
        .convert(dumpPage(decodePage(b.pageXz(n), table(b.partOf(n)))))
        .toString();
    if (sha != b.dumpSha(n)) {
      stdout.writeln('SHA MISMATCH page $n');
      exit(1);
    }
    shaOk++;
  }
  stdout.writeln(
    'SHA-256 of the dump equal to the Python decoder\'s: $shaOk of ${b.pages.length} pages',
  );

  // 2. Per-page sizes, to pick the largest and the median page by encoded size.
  final bySize = [for (final n in b.pages) (b.xzBytes(n), n)]
    ..sort((x, y) => x.$1 != y.$1 ? x.$1 - y.$1 : x.$2 - y.$2);
  final largest = bySize.last.$2;
  final median = bySize[bySize.length ~/ 2].$2;
  stdout.writeln(
    'largest page $largest (${bySize.last.$1} B xz), median page $median (${bySize[bySize.length ~/ 2].$1} B xz)',
  );

  // 3. Timing, AOT.
  for (final (label, n) in [('largest', largest), ('median', median)]) {
    final blobs = b.pageXz(n);
    final tbl = table(b.partOf(n));
    final inflated = [for (final x in blobs) unxz(x)];
    final decoded = decodePage(blobs, tbl);
    final flat = decoded.fold<int>(
      0,
      (s, r) => s + r.opCount + r.coordCount * 4 + r.miscCount * 8,
    );
    stdout.writeln(
      '--- $label page $n: xz ${blobs.fold<int>(0, (s, x) => s + x.length)} B, inflated ${inflated.fold<int>(0, (s, x) => s + x.length)} B, '
      'commands ${decoded.fold<int>(0, (s, r) => s + r.opCount)}, coordinates ${decoded.fold<int>(0, (s, r) => s + r.coordCount)}, flat arrays ~$flat B',
    );
    // First call of the process for this page: cold.
    final cold = Stopwatch()..start();
    decodePage(blobs, tbl);
    stdout.writeln(
      'first decode in a fresh page (no warm-up for it): ${(cold.elapsedMicroseconds / 1000).toStringAsFixed(2)} ms',
    );
    for (var i = 0; i < 10; i++) {
      decodePage(blobs, tbl);
    }
    final xzOnly = <int>[],
        parse = <int>[],
        total = <int>[],
        totalNoVerify = <int>[];
    for (var i = 0; i < runs; i++) {
      final sw = Stopwatch()..start();
      final raw = [for (final x in blobs) unxz(x)];
      final t1 = sw.elapsedMicroseconds;
      final recs = [for (final r in raw) decodeRecord(r, tbl)];
      final t2 = sw.elapsedMicroseconds;
      xzOnly.add(t1);
      parse.add(t2 - t1);
      total.add(t2);
      if (recs.isEmpty) exit(2);
      final sw2 = Stopwatch()..start();
      decodePage(blobs, tbl, verify: false);
      totalNoVerify.add(sw2.elapsedMicroseconds);
    }
    stdout.writeln('xz (5 records, CRC32 verified): ${Stats(xzOnly)}');
    stdout.writeln('parse to flat commands:         ${Stats(parse)}');
    stdout.writeln('total xz + parse:               ${Stats(total)}');
    stdout.writeln('total, xz without verify:       ${Stats(totalNoVerify)}');
    final first50 = Stats(total.sublist(0, 50));
    stdout.writeln('total, first 50 runs only:      $first50');

    // Same through a worker isolate: spawn, copy the xz bytes in, send the result back.
    final iso = <int>[];
    for (var i = 0; i < 30; i++) {
      final sw = Stopwatch()..start();
      final r = await Isolate.run(() => decodePage(blobs, tbl));
      iso.add(sw.elapsedMicroseconds);
      if (r.isEmpty) exit(2);
    }
    stdout.writeln(
      'Isolate.run round trip (spawn + decode + return): ${Stats(iso)}',
    );
  }

  // 4. Table decode and every page once.
  final tt = <int>[];
  for (var p = 1; p <= 30; p++) {
    final x = b.tableXz(p);
    final sw = Stopwatch()..start();
    decodeTable(unxz(x));
    tt.add(sw.elapsedMicroseconds);
  }
  stdout.writeln(
    '--- shared table of a part (30 parts, ${[for (var p = 1; p <= 30; p++) b.tableXz(p).length].reduce((a, c) => a > c ? a : c)} B xz at most): ${Stats(tt)}',
  );
  final all = <int>[], allBytes = <int>[];
  for (final n in b.pages) {
    final blobs = b.pageXz(n);
    final tbl = table(b.partOf(n));
    decodePage(blobs, tbl);
    final sw = Stopwatch()..start();
    decodePage(blobs, tbl);
    all.add(sw.elapsedMicroseconds);
    allBytes.add(b.xzBytes(n));
  }
  stdout.writeln('--- every page, second decode each (604): ${Stats(all)}');
  final s = Stats(all);
  stdout.writeln(
    'slowest page decode ${(s.max / 1000).toStringAsFixed(2)} ms; ${(allBytes.reduce((a, c) => a + c) / 1e6).toStringAsFixed(2)} MB xz in all',
  );
  stdout.writeln(jsonEncode({'done': true}));
}

bool _same(Uint8List a, Uint8List b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
