// Spike S2c, CPU side of painting. Run:
//   flutter test --dart-define=S2C_DIR=/tmp/s2c/out test/paint_cost.dart
// It is a JIT run of the Dart VM inside flutter_tester, so the Dart-side numbers
// (decode, interpreting) are slower than AOT; the dart:ui Path and Picture calls
// are native.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:pages_render_spike/bundle.dart';
import 'package:pages_render_spike/pages_codec.dart';
import 'package:pages_render_spike/paint.dart';

const dir = String.fromEnvironment('S2C_DIR');
// A directory outside the repository, to look at one render by eye; empty: none.
const pngDir = String.fromEnvironment('S2C_PNG_DIR');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final b = Bundle(dir);
  final bySize = [for (final n in b.pages) (b.xzBytes(n), n)]
    ..sort((x, y) => x.$1 != y.$1 ? x.$1 - y.$1 : x.$2 - y.$2);
  final pages = {
    'largest': bySize.last.$2,
    'median': bySize[bySize.length ~/ 2].$2,
  };
  const runs = 100;

  pages.forEach((label, n) {
    test('paint cost, $label page $n', () async {
      final blobs = b.pageXz(n);
      final table = decodeTable(unxz(b.tableXz(b.partOf(n))));
      final records = decodePage(blobs, table);
      for (var i = 0; i < 15; i++) {
        record(PageBuilder().build(records)).dispose();
        decodePage(blobs, table);
      }

      final decode = <int>[], build = <int>[], rec = <int>[];
      var bytes = 0, cmds = 0, draws = 0, subpaths = 0;
      for (var i = 0; i < runs; i++) {
        var sw = Stopwatch()..start();
        final recs = decodePage(blobs, table);
        decode.add(sw.elapsedMicroseconds);
        sw = Stopwatch()..start();
        final list = PageBuilder().build(recs);
        build.add(sw.elapsedMicroseconds);
        sw = Stopwatch()..start();
        final pic = record(list);
        rec.add(sw.elapsedMicroseconds);
        bytes = pic.approximateBytesUsed;
        cmds = list.length;
        draws = list.whereType<DrawCmd>().length;
        subpaths = recs.fold<int>(0, (s, r) {
          var k = 0;
          for (var j = 0; j < r.opCount; j++) {
            if (r.ops[j] == opM) k++;
          }
          return s + k;
        });
        pic.dispose();
      }
      final total = [for (var i = 0; i < runs; i++) build[i] + rec[i]];
      // ignore: avoid_print
      print(
        '''
== $label page $n (JIT, flutter_tester) ==
decode xz+parse (JIT):      ${Stats(decode)}
path building:              ${Stats(build)}
recording into a Picture:   ${Stats(rec)}
building + recording:       ${Stats(total)}
Picture.approximateBytesUsed ${bytes} B; draw-list entries $cmds, drawPath calls $draws, subpaths $subpaths''',
      );
      expect(bytes, greaterThan(0));
    });
  });

  test('software raster of the largest page, informational', () async {
    final n = pages['largest']!;
    final table = decodeTable(unxz(b.tableXz(b.partOf(n))));
    final pic = record(PageBuilder().build(decodePage(b.pageXz(n), table)));
    final times = <int>[];
    for (var i = 0; i < 5; i++) {
      final sw = Stopwatch()..start();
      final img = await pic.toImage(1148, 1641);
      final bytes = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      times.add(sw.elapsedMicroseconds);
      expect(bytes, isA<ByteData>());
      img.dispose();
    }
    if (pngDir.isNotEmpty) {
      final img = await pic.toImage(1148, 1641);
      final png = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$pngDir/page_$n.png').writeAsBytesSync(png!.buffer.asUint8List());
    }
    // ignore: avoid_print
    print(
      '== raster of page $n at 1148x1641 on the runner CPU (not a phone GPU) ==\n${Stats(times)}',
    );
  }, timeout: const Timeout(Duration(seconds: 120)));
}
