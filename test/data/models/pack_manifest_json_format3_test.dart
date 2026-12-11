import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/models/pack_manifest_json.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/packs/synthetic_pack.dart';
import '../../../testing/packs/synthetic_tafsir_pack.dart';

typedef Json = Map<String, Object?>;

void main() {
  late Directory root;
  late Json valid;
  late Json formatTwo;
  late Json tafsir;

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('manifest_json_format3');
    valid = (await buildSyntheticPack(
      root,
      surahs: presentedSyntheticSurahs,
      formatVersion: 3,
    )).manifest;
    formatTwo = (await buildSyntheticPack(
      root,
      formatVersion: 2,
      id: 'synthetic-text-v2',
    )).manifest;
    tafsir = (await buildSyntheticTafsirPack(root)).manifest;
  });
  tearDownAll(() => root.delete(recursive: true));

  Json copyOf(Json json) => jsonDecode(jsonEncode(json)) as Json;

  Result<PackManifest> parse(Object? json) =>
      parsePackManifest(utf8.encode(jsonEncode(json)), pack: 'p');

  PackManifest parsed(Json json) => switch (parse(json)) {
    Ok(:final value) => value,
    Failure(:final error) => fail('$error'),
  };

  Matcher unreadableBecause(String reason) =>
      isA<Failure<PackManifest>>().having(
        (failure) => failure.error,
        'error',
        isA<ManifestUnreadable>().having((f) => f.reason, 'reason', reason),
      );

  Json edited(Json base, void Function(Json json) edit) =>
      copyOf(base)..apply(edit);

  Json counts(Json json) => json['counts']! as Json;

  Json font(Json json) => json['font']! as Json;

  test('reads a format 3 text manifest', () {
    final manifest = parsed(valid);
    expect(manifest.formatVersion, 3);
    expect(manifest.kind, PackKind.text);
    expect(manifest.font.family, font(valid)['family']);
    expect(manifest.font.sha256, font(valid)['sha256']);
    expect(manifest.font.copyright, syntheticFontCopyright);
    expect(manifest.font.file, packFontFileName);
    expect(manifest.sources.map((s) => s.role), [
      SourceRole.text,
      SourceRole.editionMap,
      SourceRole.witness,
      SourceRole.searchForms,
    ]);
    expect(manifest.counts.presentations, counts(valid)['presentations']);
    expect(manifest.counts.presentations, 12);
    expect(manifest.counts.searchForms.keys, defaultSyntheticSearchFormKinds);
    expect(manifest.files.map((f) => f.name), [textPackFileName]);
  });

  test('reads a font whose copyright is null', () {
    final manifest = parsed(
      edited(valid, (json) => font(json)['copyright'] = null),
    );
    expect(manifest.font.copyright, isNull);
    expect(manifest.font.file, packFontFileName);
  });

  test('reads search forms of none, with no search_forms source', () {
    final json = edited(valid, (json) {
      counts(json)['search_forms'] = <String, Object?>{};
      (json['sources']! as List).removeLast();
    });
    final manifest = parsed(json);
    expect(manifest.counts.searchForms, isEmpty);
    expect(
      manifest.sources.map((s) => s.role),
      isNot(contains(SourceRole.searchForms)),
    );
  });

  test('a manifest need not name a witness', () {
    final json = edited(valid, (json) {
      (json['sources']! as List).removeAt(2);
    });
    expect(parsed(json).sources.map((s) => s.role), [
      SourceRole.text,
      SourceRole.editionMap,
      SourceRole.searchForms,
    ]);
  });

  test(
    'format 1 and 2 manifests carry no copyright, presentations or font file',
    () {
      final manifest = parsed(formatTwo);
      expect(manifest.formatVersion, 2);
      expect(manifest.font.copyright, isNull);
      expect(manifest.font.file, isNull);
      expect(manifest.counts.presentations, isNull);
    },
  );

  group('refuses', () {
    test('a font without its copyright field', () {
      expect(
        parse(edited(valid, (json) => font(json).remove('copyright'))),
        unreadableBecause('manifest.font lacks field copyright'),
      );
    });

    test('a copyright that is neither a string nor null', () {
      expect(
        parse(edited(valid, (json) => font(json)['copyright'] = 3)),
        unreadableBecause('manifest.font.copyright is not a string or null'),
      );
    });

    test('a font field that is not the format\'s', () {
      expect(
        parse(edited(valid, (json) => font(json)['file'] = 'font.ttf')),
        unreadableBecause('manifest.font has unknown field file'),
      );
    });

    test('counts without presentations', () {
      expect(
        parse(edited(valid, (json) => counts(json).remove('presentations'))),
        unreadableBecause('manifest.counts lacks field presentations'),
      );
    });

    test('negative or non-integer presentations', () {
      expect(
        parse(edited(valid, (json) => counts(json)['presentations'] = -1)),
        unreadableBecause('manifest.counts.presentations is negative'),
      );
      expect(
        parse(edited(valid, (json) => counts(json)['presentations'] = 1.5)),
        unreadableBecause('manifest.counts.presentations is not an integer'),
      );
    });

    test('a font file among the files', () {
      expect(
        parse(
          edited(valid, (json) {
            (json['files']! as List).add({
              'name': packFontFileName,
              'sha256': font(json)['sha256'],
              'bytes': 1,
            });
          }),
        ),
        unreadableBecause('files of a text pack is not exactly text.sqlite'),
      );
    });

    test('a source role of another kind', () {
      expect(
        parse(
          edited(valid, (json) {
            ((json['sources']! as List)[1]! as Json)['role'] = 'tafsir';
          }),
        ),
        unreadableBecause('sources of a text pack name the role tafsir'),
      );
    });

    test('a tafsir manifest of format 3', () {
      expect(
        parse(edited(tafsir, (json) => json['format_version'] = 3)),
        unreadableBecause('kind tafsir is not a kind of format version 3'),
      );
    });
  });

  group('refuses, in formats 1 and 2,', () {
    test('a witness source', () {
      expect(
        parse(
          edited(formatTwo, (json) {
            (json['sources']! as List).add(
              ((json['sources']! as List)[1]! as Json)..['role'] = 'witness',
            );
          }),
        ),
        unreadableBecause('sources of a text pack name the role witness'),
      );
    });

    test('a copyright in the font', () {
      expect(
        parse(edited(formatTwo, (json) => font(json)['copyright'] = null)),
        unreadableBecause('manifest.font has unknown field copyright'),
      );
    });

    test('presentations in the counts', () {
      expect(
        parse(edited(formatTwo, (json) => counts(json)['presentations'] = 0)),
        unreadableBecause('manifest.counts has unknown field presentations'),
      );
    });
  });
}

extension on Json {
  void apply(void Function(Json json) edit) => edit(this);
}
