import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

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
  tearDownAll(() => root.delete(recursive: true));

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

  Future<PagesPackUnderTest> faulty({
    void Function(int number, Database db)? editPart,
    Map<String, String>? digests,
    bool foreignKeys = true,
  }) async => load(
    await buildSyntheticPagesPack(
      root,
      version: built++,
      digests: digests ?? text.surahSha256,
      foreignKeys: foreignKeys,
      editPart: editPart == null ? null : (n, db) => editPart(n, db),
    ),
  );

  test('the synthetic text pack names the ayat of the pages', () async {
    final pack = await load(valid);
    expect(pack.textAyatCount, 2 * 604);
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
    expect(await manifestProblems(pack), [
      contains('counts.ayat'),
      contains('counts.marks'),
    ]);
  });
}
