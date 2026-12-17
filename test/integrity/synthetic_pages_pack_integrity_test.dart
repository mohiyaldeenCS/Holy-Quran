import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../testing/open_files.dart';
import '../../testing/packs/hqpath_flat.dart';
import '../../testing/packs/synthetic_pack.dart';
import '../../testing/packs/synthetic_pages_manifest.dart';
import '../../testing/packs/synthetic_pages_pack.dart';
import 'pages_pack_integrity_suite.dart';

// The pages pack integrity suite (pages_pack_integrity_suite.dart) on a
// synthetic pages pack and a synthetic text pack: the valid pair passes every
// check, and each fault is found by the check written for it, never repaired.
// The synthetic pack has 604 pages of two ayat each, so the text pack names
// the 1,208 ayat of 60 surahs of 20 and a 61st of 8, with 53 surahs of none,
// where the real one names 6,236; nothing in either is Quran text.

const _ayatPerSurah = 20;
const _lastSurahWithAyat = 61;
const _lastSurahAyat = 8;

List<SyntheticSurah> _textSurahs({int extraInFirst = 0}) => [
  for (var number = 1; number <= 114; number++)
    SyntheticSurah(
      name: 'Synthetic surah $number',
      ayat: [
        if (number <= _lastSurahWithAyat)
          for (
            var ayah = 1;
            ayah <=
                (number == _lastSurahWithAyat ? _lastSurahAyat : _ayatPerSurah);
            ayah++
          )
            SyntheticAyah('Synthetic ayah $ayah'),
        if (number == 1)
          for (var ayah = 1; ayah <= extraInFirst; ayah++)
            SyntheticAyah('Synthetic extra $ayah'),
      ],
    ),
];

void main() {
  late Directory root;
  late SyntheticPack text;
  late SyntheticPagesPack valid;
  var built = 2;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('synthetic_pages_integrity');
    text = await buildSyntheticPack(root, surahs: _textSurahs());
    valid = await buildSyntheticPagesPack(root, digests: text.surahSha256);
  });
  tearDownAll(() => deleteExpectingNoOpenFiles(root));

  definePagesPackIntegritySuite(
    'a synthetic pages pack',
    () async => valid.directory.path,
    () async => text.directory.path,
  );

  Future<PagesPackUnderTest> load(
    SyntheticPagesPack pack, {
    Directory? textDirectory,
  }) async {
    final loaded = await PagesPackUnderTest.load(
      pack.directory.path,
      (textDirectory ?? text.directory).path,
    );
    addTearDown(loaded.close);
    return loaded;
  }

  /// A pack with a fault. [only] writes just those parts, for a check that
  /// reads only them; the others are listed in the manifest and missing.
  Future<PagesPackUnderTest> faulty({
    void Function(int number, Database db)? editPart,
    void Function(Map<String, Object?> manifest)? edit,
    List<FlatOp>? Function(int page)? drawingOf,
    Map<String, String>? digests,
    Set<int>? only,
    bool foreignKeys = true,
  }) async => load(
    await buildSyntheticPagesPack(
      root,
      version: built++,
      digests: digests ?? text.surahSha256,
      foreignKeys: foreignKeys,
      only: only,
      edit: edit,
      drawingOf: drawingOf,
      editPart: editPart == null ? null : (n, db) => editPart(n, db),
    ),
  );

  test('the synthetic text pack names the ayat of the pages', () async {
    final pack = await load(valid);
    expect(pack.textAyat.length, 2 * 604);
    expect(pack.textAyat.first, (1, 1));
  });

  test('finds a part that is not the file the manifest hashed', () async {
    final pack = await load(
      await buildSyntheticPagesPack(
        root,
        version: built++,
        digests: text.surahSha256,
      ),
    );
    final file = File('${pack.directory}/${pagesPartFile(5)}');
    final bytes = file.readAsBytesSync();
    bytes[bytes.length ~/ 2] ^= 0x01;
    file.writeAsBytesSync(bytes);

    final problems = await partFileProblems(pack);
    expect(problems, [allOf(contains('pages-05.sqlite'), contains('SHA-256'))]);
  });

  test('finds a part that is the wrong size', () async {
    final pack = await load(
      await buildSyntheticPagesPack(
        root,
        version: built++,
        digests: text.surahSha256,
      ),
    );
    File('${pack.directory}/${pagesPartFile(9)}').writeAsBytesSync([
      ...File('${pack.directory}/${pagesPartFile(9)}').readAsBytesSync(),
      0,
    ]);

    expect(await partFileProblems(pack), contains(contains('bytes listed')));
  });

  test('finds a page the part lacks', () async {
    final pack = await faulty(
      foreignKeys: false,
      editPart: (n, db) {
        if (n == 5) db.execute('DELETE FROM page WHERE number = 85');
      },
    );

    expect(await pageCoverageProblems(pack), [
      allOf(contains('page 85'), contains('0 parts')),
    ]);
    expect(await partOpenProblems(pack), [contains('pages-05.sqlite')]);
  });

  test('finds a mark on the wrong line', () async {
    final pack = await faulty(
      editPart: (n, db) {
        if (n == 7) {
          db.execute(
            'UPDATE ayah_mark SET line = line - 1 '
            'WHERE page = 130 AND line = 15',
          );
        }
      },
    );

    final problems = await ayahMarkProblems(pack);
    expect(problems, [
      allOf(contains('its mark is on line 14'), contains('last line is 15')),
    ]);
    expect(await partOpenProblems(pack), [contains('pages-07.sqlite')]);
  });

  test('finds a drawing that does not hash as the part says', () async {
    final pack = await faulty(
      editPart: (n, db) {
        if (n == 1) {
          db.execute(
            "UPDATE page SET drawing_sha256 = '${'a' * 64}' WHERE number = 10",
          );
        }
      },
    );

    expect(await drawingProblems(pack), [
      allOf(contains('page 10'), contains('drawing_sha256')),
    ]);
  });

  test('finds a span the repository cannot draw', () async {
    final pack = await faulty(
      editPart: (n, db) {
        if (n == 3) {
          db.execute(
            'UPDATE ayah_mark SET left = 365000, right = 370000 '
            'WHERE page = 50 AND line = 15',
          );
        }
      },
    );

    final problems = await repositoryProblems(pack);
    expect(problems.first, allOf(contains('page 50'), contains('refused')));
    expect(problems, contains(contains('empty rectangle on line 15')));
    expect(problems, contains(startsWith('integrity report')));
  });

  test('finds a box outside the page', () async {
    final pack = await faulty(
      editPart: (n, db) {
        if (n == 2) {
          db.execute(
            'UPDATE line SET right = 400000 WHERE page = 30 AND line = 3',
          );
        }
      },
    );

    expect(await geometryProblems(pack), [
      allOf(contains('page 30 line 3'), contains('off the page')),
    ]);
    expect(await partOpenProblems(pack), [contains('pages-02.sqlite')]);
  });

  test('finds a pack bound to other text', () async {
    final pack = await faulty(digests: pagesTextDigests('other'));

    final problems = await bindingProblems(pack);
    expect(problems, contains(contains('differs from the text pack')));
    expect(
      problems,
      contains('the app does not bind the pack to the text pack'),
    );
  });

  test('finds an ayah of the text that no page places', () async {
    final longer = await buildSyntheticPack(
      Directory('${root.path}/longer')..createSync(),
      surahs: _textSurahs(extraInFirst: 1),
    );
    final pack = await load(valid, textDirectory: longer.directory);

    expect(await ayahMarkProblems(pack), [contains('1:21: no page')]);
    expect(await ayahOrderProblems(pack), [
      allOf(startsWith('page 11:'), contains('has 1:21')),
    ]);
    expect(await manifestProblems(pack), [
      contains('counts.ayat'),
      contains('counts.marks'),
    ]);
  });

  test('names the defines that are not given', () {
    expect(missingDefines(pagesPack: '', textPack: ''), [
      'HOLYQURAN_PAGES_PACK_DIR',
      'HOLYQURAN_PACK_DIR',
    ]);
    expect(missingDefines(pagesPack: 'a', textPack: ''), [
      'HOLYQURAN_PACK_DIR',
    ]);
    expect(missingDefines(pagesPack: '', textPack: 'b'), [
      'HOLYQURAN_PAGES_PACK_DIR',
    ]);
    expect(missingDefines(pagesPack: 'a', textPack: 'b'), isEmpty);
  });

  test('finds ayat that two pages swapped, by no other check', () async {
    final pack = await faulty(
      foreignKeys: false,
      editPart: (n, db) {
        if (n != 1) return;
        for (final table in ['line', 'ayah_line', 'ayah_mark']) {
          db
            ..execute('UPDATE $table SET page = -page WHERE page IN (10, 11)')
            ..execute('UPDATE $table SET page = 21 + page WHERE page < 0');
        }
      },
    );

    expect(await ayahOrderProblems(pack), [
      allOf(
        startsWith('page 10:'),
        contains('ayah 19 of the pages is 2:1'),
        contains('has 1:19'),
      ),
    ]);
    for (final MapEntry(:key, :value) in pagesPackChecks.entries) {
      if (value == ayahOrderProblems) continue;
      expect(await value(pack), isEmpty, reason: key);
    }
  });

  test('finds marks of one line that do not run right to left', () async {
    final pack = await faulty(
      editPart: (n, db) {
        if (n != 2) return;
        // 3:19 and 3:20 of page 30 both end on line 15, the first mark to the
        // left of the second.
        db
          ..execute(
            'UPDATE ayah_line SET line_end = 15 WHERE surah = 3 AND ayah = 19',
          )
          ..execute(
            'UPDATE ayah_mark SET line = 15, left = 30000, right = 45000, '
            'top = (SELECT top FROM ayah_mark WHERE surah = 3 AND ayah = 20), '
            'bottom = (SELECT bottom FROM ayah_mark '
            'WHERE surah = 3 AND ayah = 20) WHERE surah = 3 AND ayah = 19',
          )
          ..execute(
            'UPDATE ayah_mark SET left = 220000, right = 235000 '
            'WHERE surah = 3 AND ayah = 20',
          );
      },
    );

    expect(await ayahOrderProblems(pack), [
      allOf(
        contains('3:20 (page 30)'),
        contains('not to the left'),
        contains('line 15'),
      ),
    ]);
  });

  test('finds ayat whose lines run backwards on a page', () async {
    final pack = await faulty(
      editPart: (n, db) {
        if (n != 2) return;
        db
          ..execute(
            'UPDATE ayah_line SET line_start = 3 WHERE surah = 4 AND ayah = 9',
          )
          ..execute(
            'UPDATE ayah_line SET line_start = 2 WHERE surah = 4 AND ayah = 10',
          );
      },
    );

    expect(await ayahOrderProblems(pack), [
      allOf(contains('4:10 (page 35)'), contains('lines run before')),
    ]);
  });

  test('finds more lines than the short pages are drawn with', () async {
    final pack = await faulty(
      only: {1},
      editPart: (n, db) {
        if (n != 1) return;
        for (final page in [1, 2]) {
          db.execute(
            'INSERT INTO line VALUES ($page, 9, 20000, 362000, 300000, 270000)',
          );
        }
      },
    );

    expect(await geometryProblems(pack), [
      'page 1: line 9 is outside 1 to 8',
      'page 2: line 9 is outside 1 to 8',
    ]);
  });

  test('finds lines that overlap', () async {
    final pack = await faulty(
      only: {2},
      editPart: (n, db) {
        if (n == 2) {
          db.execute(
            'UPDATE line SET top = 430000 WHERE page = 30 AND line = 5',
          );
        }
      },
    );

    expect(await geometryProblems(pack), [
      'page 30 line 5: overlaps line 4 above it',
    ]);
  });

  test('finds a mark that is off its line', () async {
    final pack = await faulty(
      only: {2},
      editPart: (n, db) {
        if (n == 2) {
          db.execute(
            'UPDATE ayah_mark SET top = 145000, bottom = 125000 '
            'WHERE surah = 4 AND ayah = 20',
          );
        }
      },
    );

    expect(await geometryProblems(pack), [
      '4:20 (page 40): its mark is not on line 15',
    ]);
  });

  test('finds parts that are misnamed or out of order', () async {
    final misnamed = await faulty(
      only: {1},
      edit: (manifest) =>
          ((manifest['parts']! as List<Object?>)[2]!
                  as Map<String, Object?>)['file'] =
              'pages-33.sqlite',
    );
    final swapped = await faulty(
      only: {1},
      edit: (manifest) {
        final parts = manifest['parts']! as List<Object?>;
        final third = parts[2];
        parts
          ..[2] = parts[3]
          ..[3] = third;
      },
    );

    for (final pack in [misnamed, swapped]) {
      expect(await manifestProblems(pack), [
        allOf(contains('refuses manifest.json'), contains('parts[2]')),
      ]);
    }
  });

  test('finds a manifest of other page and part counts than asked', () async {
    final pack = await PagesPackUnderTest.load(
      valid.directory.path,
      text.directory.path,
      pages: 603,
      parts: 29,
    );
    addTearDown(pack.close);

    expect(await manifestProblems(pack), [
      'edition.pages is 604, not 603',
      'parts has 30 entries, not 29',
      'counts.pages is 604, not 603',
    ]);
  });

  test('finds a page that no part of the manifest holds', () async {
    final pack = await PagesPackUnderTest.load(
      valid.directory.path,
      text.directory.path,
      pages: 605,
    );
    addTearDown(pack.close);

    expect(await pageCoverageProblems(pack), [
      'page 605: the manifest puts it in no part',
    ]);
  });

  test('finds a drawing that is empty and one that paints nothing', () async {
    final pack = await faulty(
      only: {1},
      drawingOf: (page) => switch (page) {
        3 => const [],
        4 => const [
          FlatOp('m', path: [0, 0]),
          FlatOp('l', path: [1000, 0]),
          FlatOp('l', path: [1000, 1000]),
          FlatOp('h'),
        ],
        _ => null,
      },
    );

    expect(await drawingProblems(pack), [
      'page 3: the drawing is empty',
      'page 4: nothing is painted',
    ]);
  });

  test('reports why the reader refuses a part', () async {
    final pack = await faulty(only: {1, 2, 3});
    File('${pack.directory}/${pagesPartFile(1)}').deleteSync();
    File('${pack.directory}/${pagesPartFile(2)}').writeAsBytesSync([1, 2, 3]);

    final problems = await partOpenProblems(pack);
    expect(
      problems,
      contains(
        allOf(startsWith('pages-01.sqlite:'), contains('FileHashMismatch')),
      ),
    );
    expect(
      problems,
      contains(
        allOf(
          startsWith('pages-02.sqlite:'),
          contains('UnsupportedPackFormat'),
        ),
      ),
    );
    expect(pack.openFailureOf(2), isNull);
  });
}
