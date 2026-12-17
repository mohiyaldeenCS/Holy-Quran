import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/models/pack_manifest_json.dart';
import 'package:holyquran/data/services/pages_pack_database.dart';
import 'package:holyquran/domain/models/ayah_span.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/utils/result.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../../testing/open_files.dart';
import '../../../testing/packs/synthetic_pages_pack.dart';

// A pages pack part (docs/CONTENT_PACKS.md, "Part files") read through
// PagesPackDatabase; synthetic data only.

const _part = 2;

void main() {
  late Directory root;
  late SyntheticPagesPack pack;
  late PagesLayout layout;
  var builds = 0;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('pages_pack_database');
    pack = await buildSyntheticPagesPack(root, only: {_part});
    layout = switch (parsePackManifest(
      await pack.manifestFile.readAsBytes(),
      pack: 'p',
    )) {
      Ok(:final value) => value.pagesLayout,
      Failure(:final error) => fail('$error'),
    };
  });
  tearDownAll(() => deleteExpectingNoOpenFiles(root));

  PagesPackDatabase open(File file) =>
      PagesPackDatabase.open(file.path, formatVersion: 5);

  /// A pack whose part 2 has been changed by [editPart], opened.
  Future<PagesPackDatabase> changed(
    void Function(Database db) editPart, {
    bool foreignKeys = true,
  }) async {
    final built = await buildSyntheticPagesPack(
      root,
      version: 100 + builds++,
      only: {_part},
      foreignKeys: foreignKeys,
      editPart: (number, db) {
        if (number == _part) editPart(db);
      },
    );
    return open(built.part(_part));
  }

  void checked(PagesPackDatabase database) =>
      database.check(layout.parts[_part - 1], _part, layout);

  Matcher inconsistent(String reason) => throwsA(
    isA<PackInconsistent>().having((f) => f.reason, 'reason', contains(reason)),
  );

  group('a valid part', () {
    late PagesPackDatabase database;
    setUp(() => database = open(pack.part(_part)));
    tearDown(() => database.close());

    test('passes its checks', () => checked(database));

    test('has the part row the manifest entry names', () {
      final part = database.part();

      expect((part.number, part.firstPage, part.lastPage), (2, 22, 41));
      expect(part.shared, isNotEmpty);
    });

    test('counts its rows', () {
      expect(database.rowCounts(), (ayat: 40, lines: 300, marks: 40));
    });

    test('reads the drawing of a page and its hash', () {
      final row = database.drawingOf(30)!;

      expect(row.blob, isNotEmpty);
      expect(row.dumpSha256, matches(RegExp(r'^[0-9a-f]{64}$')));
      expect(database.drawingOf(21), isNull);
      expect(database.drawingOf(42), isNull);
    });

    test('reads the ayat of a page with their marks, in mushaf order', () {
      final ayat = database.ayatOf(30);

      expect([for (final a in ayat) (a.surah, a.ayah)], [(3, 19), (3, 20)]);
      expect(ayat[0].lineStart, 1);
      expect(ayat[0].lineEnd, syntheticPagesSharedLine(30));
      expect(ayat[1].lineStart, syntheticPagesSharedLine(30));
      expect(ayat[1].lineEnd, 15);
      expect(ayat[0].markLine, ayat[0].lineEnd);
      expect(ayat[0].mark.left, syntheticPagesFirstMark.left);
      expect(database.ayatOf(1), isEmpty);
    });

    test('reads the boxes of the lines of a page by line number', () {
      final lines = database.linesOf(30);

      expect(lines.keys, [for (var l = 1; l <= 15; l++) l]);
      final (top, bottom) = syntheticPagesLineSpan(2);
      expect(
        lines[2],
        PageBox(
          left: syntheticPagesLineLeft,
          right: syntheticPagesLineRight,
          top: top,
          bottom: bottom,
        ),
      );
      expect(database.linesOf(1), isEmpty);
    });

    test('finds the page of an ayah, or none', () {
      expect(database.pageOfAyah(3, 19), 30);
      expect(database.pageOfAyah(3, 20), 30);
      expect(database.pageOfAyah(1, 1), isNull);
    });

    test('says the first and last ayah of the part', () {
      expect(database.ayahRange(), (first: (3, 3), last: (5, 2)));
    });
  });

  group('open', () {
    test('refuses a file that is not there', () {
      expect(
        () => PagesPackDatabase.open(
          '${root.path}/none.sqlite',
          formatVersion: 5,
        ),
        throwsA(isA<FileHashMismatch>()),
      );
    });

    test('refuses a file of another user_version', () async {
      final built = await buildSyntheticPagesPack(
        root,
        version: 90,
        only: {_part},
        userVersion: 4,
      );

      expect(
        () => open(built.part(_part)),
        throwsA(
          isA<UnsupportedPackFormat>().having(
            (f) => f.formatVersion,
            'formatVersion',
            4,
          ),
        ),
      );
    });

    test('refuses a version this reader has no schema for', () {
      expect(
        () => PagesPackDatabase.open(pack.part(_part).path, formatVersion: 4),
        throwsA(isA<UnsupportedPackFormat>()),
      );
    });

    test('refuses a file whose schema has a column more', () async {
      expect(
        () async => await changed(
          (db) => db.execute('ALTER TABLE line ADD COLUMN extra INTEGER'),
        ),
        throwsA(isA<UnsupportedPackFormat>()),
      );
    });

    test('refuses a file with a table more', () async {
      expect(
        () async => await changed(
          (db) => db.execute('CREATE TABLE meta (a INTEGER) STRICT'),
        ),
        throwsA(isA<UnsupportedPackFormat>()),
      );
    });
  });

  group('check refuses', () {
    final cases = <String, (void Function(Database), String)>{
      'a part row of another number': (
        (db) => db.execute('UPDATE part SET number = 3'),
        'not entry 2',
      ),
      'a part row of other pages': (
        (db) => db.execute('UPDATE part SET first_page = first_page + 1'),
        'not entry 2',
      ),
      'a part with two rows': (
        (db) => db.execute("INSERT INTO part VALUES (3, 1, 1, x'00')"),
        'part has 2 rows',
      ),
      'a page missing': (
        (db) => db
          ..execute('DELETE FROM ayah_mark WHERE page = 41')
          ..execute('DELETE FROM ayah_line WHERE page = 41')
          ..execute('DELETE FROM line WHERE page = 41')
          ..execute('DELETE FROM page WHERE number = 41'),
        'page is not the part',
      ),
      'a hash that is not lowercase hex': (
        (db) => db.execute(
          'UPDATE page SET drawing_sha256 = upper(drawing_sha256) '
          'WHERE number = 30',
        ),
        'drawing_sha256',
      ),
      'a hash of the wrong length': (
        (db) => db.execute(
          "UPDATE page SET drawing_sha256 = 'ab' WHERE number = 30",
        ),
        'drawing_sha256',
      ),
      'an ayah with no mark': (
        (db) =>
            db.execute('DELETE FROM ayah_mark WHERE surah = 3 AND ayah = 19'),
        'no mark on their last line',
      ),
      'a mark off its ayah\'s last line': (
        (db) => db.execute('UPDATE ayah_mark SET line = line - 1'),
        'no mark on their last line',
      ),
      'a mark on another page than its ayah': (
        (db) => db.execute(
          'UPDATE ayah_mark SET page = 31 WHERE surah = 3 AND ayah = 19',
        ),
        'no mark on their last line',
      ),
      'a line after line 15': (
        (db) => db.execute(
          'UPDATE ayah_line SET line_end = 16 WHERE surah = 3 AND ayah = 20',
        ),
        'lines outside 1..15',
      ),
      'a line_end before its line_start': (
        (db) => db.execute(
          'UPDATE ayah_line SET line_end = 0 WHERE surah = 3 AND ayah = 20',
        ),
        'lines outside 1..15',
      ),
      'a line row numbered 16': (
        (db) => db.execute(
          'UPDATE line SET line = 16 WHERE page = 30 AND line = 15',
        ),
        'lines are outside 1..15',
      ),
      'an empty line box': (
        (db) => db.execute('UPDATE line SET right = left WHERE page = 30'),
        'boxes of line',
      ),
      'a mark box below the page': (
        (db) => db.execute('UPDATE ayah_mark SET bottom = -1 WHERE page = 30'),
        'boxes of ayah_mark',
      ),
      'a mark box beyond the page width': (
        (db) =>
            db.execute('UPDATE ayah_mark SET right = 382678 WHERE page = 30'),
        'boxes of ayah_mark',
      ),
      'a line box above the page': (
        (db) => db.execute(
          'UPDATE line SET top = 547087 WHERE page = 30 AND line = 1',
        ),
        'boxes of line',
      ),
    };

    for (final MapEntry(key: name, value: (edit, reason)) in cases.entries) {
      test(name, () async {
        final database = await changed(edit);
        addTearDown(database.close);

        expect(() => checked(database), inconsistent(reason));
      });
    }

    test('rows of line, ayah_line and ayah_mark outside the part', () async {
      for (final table in ['line', 'ayah_line', 'ayah_mark']) {
        final database = await changed((db) {
          db.execute('UPDATE $table SET page = 42 WHERE page = 41');
        }, foreignKeys: false);
        addTearDown(database.close);

        expect(
          () => checked(database),
          inconsistent('rows of $table lie outside the part'),
          reason: table,
        );
      }
    });

    test('a mark that no ayah owns', () async {
      final database = await changed((db) {
        db.execute('INSERT INTO ayah_mark VALUES (99, 1, 30, 1, 1, 2, 3, 2)');
      }, foreignKeys: false);
      addTearDown(database.close);

      expect(
        () => checked(database),
        inconsistent('ayah_mark has rows no ayah owns'),
      );
    });
  });
}
