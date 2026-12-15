import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/models/pack_manifest_json.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/packs/synthetic_pages_manifest.dart';
import '../../../testing/packs/synthetic_tafsir_pack.dart';

typedef Json = Map<String, Object?>;

void main() {
  Json copyOf(Json json) => jsonDecode(jsonEncode(json)) as Json;

  Result<PackManifest> parse(Object? json) =>
      parsePackManifest(utf8.encode(jsonEncode(json)), pack: 'p');

  PackManifest parsed(Json json) => switch (parse(json)) {
    Ok(:final value) => value,
    Failure(:final error) => fail('$error'),
  };

  Json edited(void Function(Json json) edit) =>
      copyOf(syntheticPagesManifest())..apply(edit);

  Matcher unreadable([String? reason]) => isA<Failure<PackManifest>>().having(
    (failure) => failure.error,
    'error',
    isA<ManifestUnreadable>().having(
      (f) => f.reason,
      'reason',
      reason == null ? anything : contains(reason),
    ),
  );

  List<Json> parts(Json json) => (json['parts']! as List).cast<Json>();

  List<Json> sources(Json json) => (json['sources']! as List).cast<Json>();

  group('a valid pages manifest', () {
    late PackManifest manifest;
    setUp(() => manifest = parsed(syntheticPagesManifest()));

    test('has the kind, format, id and riwaya', () {
      expect(manifest.kind, PackKind.pages);
      expect(manifest.formatVersion, 5);
      expect(manifest.id, 'pages-kfgqpc-1441');
      expect(manifest.riwaya, 'hafs');
    });

    test('lists its thirty parts in order, as its files too', () {
      final layout = manifest.pagesLayout;
      expect(layout.parts, hasLength(30));
      expect(layout.parts.first.file, 'pages-01.sqlite');
      expect(layout.parts.last.file, 'pages-30.sqlite');
      expect(layout.parts.first.firstPage, 1);
      expect(layout.parts.last.lastPage, 604);
      expect(
        [for (final file in manifest.files) file.name],
        [for (final part in layout.parts) part.file],
      );
      expect(manifest.files.first.sha256, layout.parts.first.sha256);
      expect(manifest.files.first.bytes, layout.parts.first.bytes);
    });

    test('has the page geometry and edition', () {
      final layout = manifest.pagesLayout;
      expect(layout.edition, 'kfgqpc-madinah-1441');
      expect(layout.pages, 604);
      expect(layout.lines, 15);
      expect((layout.pageWidth, layout.pageHeight), (382677, 547086));
    });

    test('finds the part of a page', () {
      final layout = manifest.pagesLayout;
      expect(layout.partOf(1)?.file, 'pages-01.sqlite');
      expect(layout.partOf(21)?.file, 'pages-01.sqlite');
      expect(layout.partOf(22)?.file, 'pages-02.sqlite');
      expect(layout.partOf(604)?.file, 'pages-30.sqlite');
      expect(layout.partOf(0), isNull);
      expect(layout.partOf(605), isNull);
    });

    test('names its text pack and the 114 digests', () {
      expect(manifest.textPack.id, pagesTextPackId);
      expect(manifest.textPack.surahSha256, hasLength(114));
      expect(manifest.textPack.surahSha256[1], pagesTextDigests()['1']);
    });

    test('has two sources and the counts', () {
      expect(
        [for (final s in manifest.sources) s.role],
        [SourceRole.pages, SourceRole.pageLines],
      );
      expect(manifest.sources.first.licence.allowsExport, isFalse);
      expect(manifest.kindCounts, isA<PagesCounts>());
      final counts = manifest.kindCounts as PagesCounts;
      expect(
        (counts.pages, counts.ayat, counts.lines, counts.marks),
        (604, 1208, 9060, 1208),
      );
    });

    test('is not a text, timing or other manifest', () {
      expect(() => manifest.edition, throwsStateError);
      expect(() => manifest.font, throwsStateError);
      expect(() => manifest.surahSha256, throwsStateError);
      expect(() => manifest.recitationPack, throwsStateError);
      expect(() => manifest.counts, throwsStateError);
    });
  });

  group('refuses', () {
    test('a `files` list, which `parts` replaces', () {
      expect(
        parse(edited((j) => j['files'] = <Object?>[])),
        unreadable('unknown field files'),
      );
    });

    test('a font', () {
      expect(
        parse(edited((j) => j['font'] = <String, Object?>{})),
        unreadable('unknown field font'),
      );
    });

    test('a top-level surah_sha256', () {
      expect(
        parse(edited((j) => j['surah_sha256'] = pagesTextDigests())),
        unreadable('unknown field surah_sha256'),
      );
    });

    test('an unknown field', () {
      expect(
        parse(edited((j) => j['extra'] = 1)),
        unreadable('unknown field extra'),
      );
    });

    test('a missing field', () {
      for (final key in [
        'text_pack',
        'edition',
        'page_size',
        'drawing',
        'parts',
        'counts',
        'sources',
      ]) {
        expect(
          parse(edited((j) => j.remove(key))),
          unreadable('lacks field $key'),
          reason: key,
        );
      }
    });

    test('kind pages in a format before 5', () {
      for (final version in [1, 2, 3, 4]) {
        expect(
          parse(edited((j) => j['format_version'] = version)),
          isA<Failure<PackManifest>>(),
          reason: '$version',
        );
      }
      expect(
        parse(edited((j) => j['format_version'] = 4)),
        unreadable('kind pages is not a kind of format version 4'),
      );
    });

    test('a format after 5 as unsupported', () {
      expect(
        parse(edited((j) => j['format_version'] = 6)),
        isA<Failure<PackManifest>>().having(
          (f) => f.error,
          'error',
          isA<UnsupportedPackFormat>(),
        ),
      );
    });

    test('another kind in format 5', () async {
      final tafsir = copyOf(await _tafsirManifest())..['format_version'] = 5;
      expect(
        parse(tafsir),
        unreadable('kind tafsir is not a kind of format version 5'),
      );
    });

    test('another id', () {
      expect(
        parse(edited((j) => j['id'] = 'pages-other')),
        unreadable('id of a pages pack'),
      );
    });

    test('another riwaya, or none', () {
      expect(
        parse(edited((j) => j['riwaya'] = 'warsh')),
        unreadable('riwaya of a pages pack'),
      );
      expect(
        parse(edited((j) => j['riwaya'] = null)),
        unreadable('riwaya of a pages pack'),
      );
    });

    test('another edition', () {
      final bad = <void Function(Json edition)>[
        (e) => e['id'] = 'kfgqpc-madinah-1421',
        (e) => e['pages'] = 603,
        (e) => e['lines'] = 16,
        (e) => e['extra'] = 1,
        (e) => e.remove('lines'),
      ];
      for (final (index, change) in bad.indexed) {
        expect(
          parse(edited((j) => change(j['edition']! as Json))),
          unreadable(),
          reason: '$index',
        );
      }
    });

    test('an edition given as a string, as format 1 writes it', () {
      expect(
        parse(edited((j) => j['edition'] = 'kfgqpc-1441')),
        unreadable('edition is not an object'),
      );
    });

    test('another page size', () {
      for (final (key, value) in [('width', 382678), ('height', 547085)]) {
        expect(
          parse(edited((j) => (j['page_size']! as Json)[key] = value)),
          unreadable('page_size.$key'),
          reason: key,
        );
      }
    });

    test('another drawing encoding, version or scale', () {
      for (final (key, value) in <(String, Object)>[
        ('encoding', 'zlib'),
        ('version', 2),
        ('scale', 100),
      ]) {
        expect(
          parse(edited((j) => (j['drawing']! as Json)[key] = value)),
          unreadable('drawing.$key'),
          reason: key,
        );
      }
    });

    test('sources other than the two the format names, in order', () {
      final bad = <String, void Function(Json json)>{
        'none': (j) => j['sources'] = <Object?>[],
        'one': (j) => sources(j).removeLast(),
        'swapped': (j) =>
            (j['sources']! as List).setAll(0, sources(j).reversed),
        'a third': (j) => sources(j).add(copyOf(sources(j).first)),
        'a text role': (j) => sources(j)[1]['role'] = 'text',
      };
      for (final MapEntry(:key, :value) in bad.entries) {
        expect(parse(edited(value)), unreadable(), reason: key);
      }
    });

    test('a pages source that is not D-260 zip', () {
      final bad = <String, void Function(Json source)>{
        'row': (s) => s['registry_row'] = 4,
        'url': (s) => s['url'] = 'https://example.invalid/pages.zip',
        'hash': (s) => s['file_sha256'] = 'a' * 64,
        'trust': (s) => s['trust_grade'] = 'B',
        'options': (s) => s['options'] = {'a': 1},
        'export': (s) => (s['licence']! as Json)['allows_export'] = true,
      };
      for (final MapEntry(:key, :value) in bad.entries) {
        expect(
          parse(edited((j) => value(sources(j).first))),
          unreadable('the pages source is not the one of D-260'),
          reason: key,
        );
      }
    });

    test('a page_lines source of another registry row', () {
      expect(
        parse(edited((j) => sources(j)[1]['registry_row'] = 3)),
        unreadable('page_lines source is not registry row 2'),
      );
    });

    test('a parts list that is not thirty entries', () {
      expect(
        parse(edited((j) => parts(j).removeLast())),
        unreadable('parts is not exactly 30'),
      );
      expect(
        parse(edited((j) => parts(j).add(copyOf(parts(j).last)))),
        unreadable('parts is not exactly 30'),
      );
    });

    test('a part file out of order or misnamed', () {
      expect(
        parse(edited((j) => parts(j)[2]['file'] = 'pages-04.sqlite')),
        unreadable('file is not pages-03.sqlite'),
      );
      expect(
        parse(edited((j) => parts(j)[0]['file'] = 'pages-1.sqlite')),
        unreadable('file is not pages-01.sqlite'),
      );
    });

    test('parts that start after page 1, leave a gap or overlap', () {
      expect(
        parse(edited((j) => parts(j)[0]['first_page'] = 2)),
        unreadable('first_page'),
      );
      expect(
        parse(edited((j) => parts(j)[4]['last_page'] = 90)),
        unreadable('first_page'),
      );
      expect(
        parse(edited((j) => parts(j)[4]['last_page'] = 105)),
        unreadable('first_page'),
      );
    });

    test('a part whose last page is before its first', () {
      expect(
        parse(edited((j) => parts(j)[3]['last_page'] = 61)),
        unreadable('last_page'),
      );
    });

    test('parts that end before or beyond page 604', () {
      expect(
        parse(edited((j) => parts(j).last['last_page'] = 603)),
        unreadable('parts do not end on the last page'),
      );
      expect(
        parse(edited((j) => parts(j).last['last_page'] = 605)),
        unreadable('last_page'),
      );
    });

    test('a part with an empty size or a bad hash', () {
      expect(
        parse(edited((j) => parts(j)[0]['bytes'] = 0)),
        unreadable('bytes is not positive'),
      );
      expect(
        parse(edited((j) => parts(j)[0]['sha256'] = 'A' * 64)),
        unreadable('not lowercase hex SHA-256'),
      );
    });

    test('a part with an unknown or missing field', () {
      expect(
        parse(edited((j) => parts(j)[0]['extra'] = 1)),
        unreadable('unknown field extra'),
      );
      expect(
        parse(edited((j) => parts(j)[0].remove('bytes'))),
        unreadable('lacks field bytes'),
      );
    });

    test('counts that are not 604 pages or whose marks differ from ayat', () {
      expect(
        parse(edited((j) => (j['counts']! as Json)['pages'] = 603)),
        unreadable('counts.pages'),
      );
      expect(
        parse(edited((j) => (j['counts']! as Json)['marks'] = 1207)),
        unreadable('counts.marks is not counts.ayat'),
      );
      expect(
        parse(edited((j) => (j['counts']! as Json)['lines'] = 0)),
        unreadable('counts.lines is not positive'),
      );
      expect(
        parse(edited((j) => (j['counts']! as Json)['extra'] = 1)),
        unreadable('unknown field extra'),
      );
    });

    test('a text_pack with fewer or more than 114 digests, or a bad one', () {
      expect(
        parse(
          edited(
            (j) => ((j['text_pack']! as Json)['surah_sha256']! as Json).remove(
              '114',
            ),
          ),
        ),
        unreadable('lacks field 114'),
      );
      expect(
        parse(
          edited(
            (j) => ((j['text_pack']! as Json)['surah_sha256']! as Json)['115'] =
                'a' * 64,
          ),
        ),
        unreadable('unknown field 115'),
      );
      expect(
        parse(
          edited(
            (j) => ((j['text_pack']! as Json)['surah_sha256']! as Json)['1'] =
                'xyz',
          ),
        ),
        unreadable('not lowercase hex SHA-256'),
      );
      expect(
        parse(edited((j) => (j['text_pack']! as Json)['id'] = 'Bad Id')),
        unreadable('not a pack id'),
      );
    });
  });
}

Future<Json> _tafsirManifest() async {
  final directory = await Directory.systemTemp.createTemp('pages_manifest');
  try {
    return (await buildSyntheticTafsirPack(directory)).manifest;
  } finally {
    await directory.delete(recursive: true);
  }
}

extension on Json {
  void apply(void Function(Json json) edit) => edit(this);
}
