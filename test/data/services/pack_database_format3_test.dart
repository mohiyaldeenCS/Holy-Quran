import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/pack_database.dart';
import 'package:holyquran/domain/models/edition_map.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../../testing/packs/raw_pack.dart';
import '../../../testing/packs/synthetic_pack.dart';

// Format 3 of the text pack (docs/CONTENT_PACKS.md): format 2's seven tables
// and `presentation`. Every string is synthetic.

void main() {
  late Directory root;
  late SyntheticPack pack;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('pack_database_format3');
    pack = await buildSyntheticPack(
      root,
      surahs: presentedSyntheticSurahs,
      formatVersion: 3,
    );
  });
  tearDown(() => root.delete(recursive: true));

  PackDatabase open({int formatVersion = 3, SyntheticPack? of}) {
    final database = PackDatabase.open(
      (of ?? pack).textFile.path,
      formatVersion: formatVersion,
    );
    addTearDown(database.close);
    return database;
  }

  test('opens a format 3 file and reads its presentation spans', () {
    final database = open();
    final raw = RawPack.open(pack.textFile);
    addTearDown(raw.close);
    expect(database.presentation(1, 1), [
      (number: 1, afterWord: 0, start: 0, end: 2),
      (number: 2, afterWord: 3, start: 2 + 18, end: 2 + 18 + 2),
    ]);
    for (final (s, surah) in pack.surahs.indexed) {
      for (final a in List.generate(surah.ayat.length, (i) => i + 1)) {
        expect(
          [
            for (final row in database.presentation(s + 1, a))
              (row.number, row.afterWord, row.start, row.end),
          ],
          raw.presentation(s + 1, a),
          reason: '${s + 1}:$a',
        );
      }
    }
  });

  test('reads no presentation of an ayah that is not stored', () {
    expect(open().presentation(9, 9), isEmpty);
  });

  test('counts the rows of every table, presentation among them', () {
    final counts = open().rowCounts();
    final manifest = pack.manifest['counts']! as Map<String, Object?>;
    expect(counts.presentations, manifest['presentations']);
    expect(counts.presentations, 12);
    expect(counts.ayat, manifest['ayat']);
    expect(counts.words, manifest['words']);
    expect(counts.marks, manifest['marks']);
    expect(counts.divisions[Division.page], 4);
  });

  test('keeps the search forms of format 2', () {
    final database = open();
    expect(
      database.searchFormCounts().keys,
      defaultSyntheticSearchFormKinds.toList()..sort(),
    );
    expect(database.searchForms(1, riwaya: 'hafs'), isNotEmpty);
  });

  test(
    'a format 3 file with no search forms and no presentation rows opens',
    () async {
      final bare = await buildSyntheticPack(
        root,
        formatVersion: 3,
        searchFormKinds: const [],
        id: 'synthetic-bare',
      );
      final database = open(of: bare);
      expect(database.rowCounts().presentations, 0);
      expect(database.searchFormCounts(), isEmpty);
    },
  );

  test('formats 1 and 2 have no presentation and count none', () async {
    for (final version in [1, 2]) {
      final older = await buildSyntheticPack(
        root,
        formatVersion: version,
        id: 'synthetic-v$version',
      );
      final database = open(formatVersion: version, of: older);
      expect(database.presentation(1, 1), isEmpty);
      expect(database.rowCounts().presentations, isNull);
    }
  });

  group('refuses', () {
    test('a format 3 file opened as format 2, and the reverse', () async {
      expect(
        () => open(formatVersion: 2),
        throwsA(isA<UnsupportedPackFormat>()),
      );
      final two = await buildSyntheticPack(
        root,
        formatVersion: 2,
        id: 'synthetic-two',
      );
      expect(() => open(of: two), throwsA(isA<UnsupportedPackFormat>()));
    });

    void alter(String sql) {
      final db = sqlite3.open(pack.textFile.path);
      try {
        db.execute(sql);
      } finally {
        db.close();
      }
    }

    test('a format 3 file without its presentation table', () {
      alter('DROP TABLE presentation');
      expect(open, throwsA(isA<UnsupportedPackFormat>()));
    });

    test('a presentation table that is not STRICT', () {
      alter('DROP TABLE presentation');
      alter(
        'CREATE TABLE presentation (surah INTEGER NOT NULL, ayah INTEGER NOT NULL, '
        'number INTEGER NOT NULL, after_word INTEGER NOT NULL, '
        'start_offset INTEGER NOT NULL, end_offset INTEGER NOT NULL, '
        'PRIMARY KEY (surah, ayah, number)) WITHOUT ROWID',
      );
      expect(open, throwsA(isA<UnsupportedPackFormat>()));
    });

    test('a presentation table with another column', () {
      alter('DROP TABLE presentation');
      alter(
        'CREATE TABLE presentation (surah INTEGER NOT NULL, ayah INTEGER NOT NULL, '
        'number INTEGER NOT NULL, after_word INTEGER NOT NULL, '
        'start_offset INTEGER NOT NULL, end_offset INTEGER NOT NULL, '
        'extra INTEGER, PRIMARY KEY (surah, ayah, number)) STRICT, WITHOUT ROWID',
      );
      expect(open, throwsA(isA<UnsupportedPackFormat>()));
    });
  });
}
