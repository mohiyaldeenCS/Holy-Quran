import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/models/pack_manifest_json.dart'
    show timingPackFileName;

import '../data/timing/timing_pack_fixture.dart';
import 'pack_file_suite.dart';
import 'timing_pack_integrity_suite.dart';

// The checks of the timing suite that real packs run
// (installed_pack_integrity_test.dart), each shown to find its fault on a synthetic pack
// that holds it, and nothing on the valid one.

void main() {
  late Directory root;
  var built = 0;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('timing_suite_checks');
  });
  tearDownAll(() => root.delete(recursive: true));

  Future<PackFileUnderTest> load({
    List<SegmentRow> rows = defaultSegmentRows,
    Map<String, Object?>? fields,
  }) async {
    final directory = await buildTimingPack(
      Directory('${root.path}/${built++}')..createSync(),
      rows: rows,
      fields: fields,
    );
    final pack = await PackFileUnderTest.load(
      directory.path,
      timingPackFileName,
    );
    addTearDown(pack.close);
    return pack;
  }

  test('the valid pack has no problem', () async {
    final pack = await load();
    for (final check in timingPackChecks.values) {
      expect(await check(pack), isEmpty);
    }
  });

  test('finds counts the file does not hold', () async {
    final pack = await load(fields: timingManifestFields(ayat: 4));
    expect(await timingCountProblems(pack), [contains('counts.ayat is 4')]);
  });

  test('finds a segment that starts before the one before ends', () async {
    final pack = await load(
      rows: const [(1, 1, 1, 1, 0, 500), (1, 1, 2, 2, 400, 900)],
      fields: timingManifestFields(ayat: 1, segments: 2),
    );
    expect(await timingOrderProblems(pack), [
      contains('starts before the one before ends'),
    ]);
  });

  test('finds a segment within the words of the one before', () async {
    final pack = await load(
      rows: const [(1, 1, 1, 2, 0, 500), (1, 1, 2, 3, 500, 900)],
      fields: timingManifestFields(ayat: 1, segments: 2),
    );
    expect(await timingOrderProblems(pack), [
      contains('starts within the words of the one before'),
    ]);
  });
}
