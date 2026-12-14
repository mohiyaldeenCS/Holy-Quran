import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/models/pack_manifest_json.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/utils/result.dart';

import 'timing_pack_fixture.dart';

// A timing manifest of format 4 (D-221 (3)): each accepted case and each
// refusal.

Result<PackManifest> _parse(Map<String, Object?> manifest) =>
    parsePackManifest(utf8.encode(jsonEncode(manifest)), pack: 'synthetic');

void main() {
  PackManifest accepted(Map<String, Object?> manifest) =>
      (_parse(manifest) as Ok<PackManifest>).value;

  Matcher refused([Matcher? reason]) => isA<Failure<PackManifest>>().having(
    (failure) => failure.error,
    'error',
    isA<ManifestUnreadable>().having(
      (failure) => failure.reason,
      'reason',
      reason ?? isA<String>(),
    ),
  );

  Map<String, Object?> changed(
    void Function(Map<String, Object?> manifest) edit,
  ) {
    final manifest = timingManifest();
    edit(manifest);
    return manifest;
  }

  group('accepts', () {
    test('a timing manifest of format 4', () {
      final manifest = accepted(timingManifest());
      expect(manifest.kind, PackKind.timing);
      expect(manifest.formatVersion, 4);
      expect(manifest.id, timingPackId);
      expect(manifest.riwaya, 'hafs');
      expect(manifest.recitationPack.id, timingRecitationPackId);
      expect(manifest.recitationPack.version, 1);
      expect(manifest.textPack.id, timingTextPackId);
      expect(manifest.textPack.surahSha256, hasLength(114));
      expect(manifest.textPack.surahSha256[114], surahDigests()['114']);
      expect(manifest.files.single.name, timingFile);
      expect(manifest.sources.single.role, SourceRole.timing);
      expect(manifest.kindCounts, isA<TimingCounts>());
      final counts = manifest.kindCounts as TimingCounts;
      expect((counts.ayat, counts.segments), (3, 5));
    });

    test('has no text pack fields', () {
      final manifest = accepted(timingManifest());
      expect(() => manifest.edition, throwsStateError);
      expect(() => manifest.font, throwsStateError);
      expect(() => manifest.surahSha256, throwsStateError);
      expect(() => manifest.counts, throwsStateError);
    });
  });

  group('refuses', () {
    test('a timing manifest of format 2 or 3', () {
      for (final version in [1, 2, 3]) {
        expect(
          _parse(changed((m) => m['format_version'] = version)),
          refused(contains('not a kind of format version $version')),
        );
      }
    });

    test('a format 5 manifest', () {
      expect(
        _parse(changed((m) => m['format_version'] = 5)),
        isA<Failure<PackManifest>>().having(
          (f) => f.error,
          'error',
          isA<UnsupportedPackFormat>(),
        ),
      );
    });

    for (final kind in ['text', 'tafsir', 'recitation']) {
      test('kind $kind at format 4', () {
        expect(
          _parse(changed((m) => m['kind'] = kind)),
          refused(contains('not a kind of format version 4')),
        );
      });
    }

    for (final key in ['edition', 'font', 'surah_sha256']) {
      test('$key at the top level', () {
        expect(
          _parse(changed((m) => m[key] = key == 'edition' ? 'x' : {})),
          refused(contains('unknown field $key')),
        );
      });
    }

    for (final key in ['recitation_pack', 'text_pack', 'counts', 'riwaya']) {
      test('a manifest without $key', () {
        expect(
          _parse(changed((m) => m.remove(key))),
          refused(contains('lacks field $key')),
        );
      });
    }

    test('an unknown field', () {
      expect(
        _parse(changed((m) => m['other'] = 1)),
        refused(contains('unknown field other')),
      );
    });

    test('a riwaya other than hafs', () {
      expect(
        _parse(changed((m) => m['riwaya'] = 'warsh')),
        refused(contains('riwaya')),
      );
    });

    test('a null riwaya', () {
      expect(_parse(changed((m) => m['riwaya'] = null)), refused());
    });

    group('files', () {
      Map<String, Object?> file(String name) => {
        'name': name,
        'sha256': '0' * 64,
        'bytes': 1,
      };

      test('with another name', () {
        expect(
          _parse(changed((m) => m['files'] = [file('text.sqlite')])),
          refused(contains('exactly $timingFile')),
        );
      });

      test('with an extra file', () {
        expect(
          _parse(
            changed((m) => m['files'] = [file(timingFile), file('b.sqlite')]),
          ),
          refused(contains('exactly $timingFile')),
        );
      });

      test('with none', () {
        expect(_parse(changed((m) => m['files'] = [])), refused());
      });
    });

    group('counts', () {
      for (final (name, value) in [
        ('ayat', 0),
        ('segments', 0),
        ('ayat', -1),
      ]) {
        test('$name of $value', () {
          expect(
            _parse(
              changed(
                (m) => (m['counts']! as Map<String, Object?>)[name] = value,
              ),
            ),
            refused(contains(name)),
          );
        });
      }

      test('another key', () {
        expect(
          _parse(
            changed((m) => (m['counts']! as Map<String, Object?>)['files'] = 1),
          ),
          refused(contains('unknown field files')),
        );
      });

      test('a text pack count missing', () {
        expect(
          _parse(
            changed(
              (m) => (m['counts']! as Map<String, Object?>).remove('ayat'),
            ),
          ),
          refused(contains('lacks field ayat')),
        );
      });
    });

    group('sources', () {
      List<Map<String, Object?>> sources(Map<String, Object?> m) =>
          (m['sources']! as List).cast<Map<String, Object?>>();

      test('with another role', () {
        expect(
          _parse(changed((m) => sources(m).single['role'] = 'recitation')),
          refused(contains('role recitation')),
        );
      });

      test('with two sources', () {
        expect(
          _parse(changed((m) => sources(m).add({...sources(m).single}))),
          refused(contains('exactly one')),
        );
      });

      test('with none', () {
        expect(_parse(changed((m) => m['sources'] = [])), refused());
      });
    });

    group('recitation_pack', () {
      Map<String, Object?> pack(Map<String, Object?> m) =>
          m['recitation_pack']! as Map<String, Object?>;

      test('with another key', () {
        expect(
          _parse(changed((m) => pack(m)['unit'] = 'ayah')),
          refused(contains('unknown field unit')),
        );
      });

      test('with a version below 1', () {
        expect(
          _parse(changed((m) => pack(m)['version'] = 0)),
          refused(contains('not positive')),
        );
      });

      test('with an id that is not a pack id', () {
        expect(
          _parse(changed((m) => pack(m)['id'] = 'Bad Id')),
          refused(contains('not a pack id')),
        );
      });

      test('when the manifest id is not its id and -timing', () {
        expect(
          _parse(changed((m) => m['id'] = 'other-timing')),
          refused(contains('-timing')),
        );
      });
    });

    group('text_pack', () {
      Map<String, Object?> pack(Map<String, Object?> m) =>
          m['text_pack']! as Map<String, Object?>;
      Map<String, Object?> digests(Map<String, Object?> m) =>
          pack(m)['surah_sha256']! as Map<String, Object?>;

      test('with 113 digests', () {
        expect(
          _parse(changed((m) => digests(m).remove('114'))),
          refused(contains('lacks field 114')),
        );
      });

      test('with 115 digests', () {
        expect(
          _parse(changed((m) => digests(m)['115'] = '0' * 64)),
          refused(contains('unknown field 115')),
        );
      });

      test('with a digest that is not lowercase hex', () {
        expect(
          _parse(changed((m) => digests(m)['7'] = 'A' * 64)),
          refused(contains('lowercase hex')),
        );
      });

      test('with another key', () {
        expect(
          _parse(changed((m) => pack(m)['version'] = 1)),
          refused(contains('unknown field version')),
        );
      });

      test('with an id that is not a pack id', () {
        expect(
          _parse(changed((m) => pack(m)['id'] = '')),
          refused(contains('not a pack id')),
        );
      });
    });
  });
}
