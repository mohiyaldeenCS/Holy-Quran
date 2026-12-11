import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../testing/packs/raw_pack.dart';
import '../../testing/packs/synthetic_pack.dart';

// The synthetic builder in format 3 (docs/CONTENT_PACKS.md): it is the
// reference for the reading tests, so it is checked against an independent
// reader of the file.

void main() {
  late Directory root;
  var built = 0;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('synthetic_format3');
  });
  tearDown(() => root.delete(recursive: true));

  Future<SyntheticPack> build({
    List<SyntheticSurah>? surahs,
    int formatVersion = 3,
    SyntheticFormat3Fault? fault,
    List<String> searchFormKinds = defaultSyntheticSearchFormKinds,
  }) => buildSyntheticPack(
    Directory('${root.path}/${built++}'),
    surahs: surahs ?? presentedSyntheticSurahs,
    formatVersion: formatVersion,
    format3Fault: fault,
    searchFormKinds: searchFormKinds,
  );

  RawPack open(SyntheticPack pack) {
    final raw = RawPack.open(pack.textFile);
    addTearDown(raw.close);
    return raw;
  }

  test('writes a format 3 file: header, tables and counts', () async {
    final pack = await build();
    final raw = open(pack);
    expect(pack.manifest['format_version'], 3);
    expect(raw.userVersion, 3);
    expect(raw.applicationId, hqpkApplicationId);
    expect(
      [for (final t in raw.tables()) t.name],
      [
        'ayah',
        'division',
        'mark',
        'presentation',
        'sajda',
        'search_form',
        'surah',
        'word',
      ],
    );
    expect(raw.tables().every((t) => t.strict), isTrue);
    expect(raw.count('presentation'), 13);
    final counts = pack.manifest['counts']! as Map<String, Object?>;
    expect(counts['presentations'], 13);
    expect(
      counts.keys,
      containsAllInOrder(['marks', 'presentations', 'divisions']),
    );
    expect(raw.integrityCheck(), ['ok']);
    expect(raw.foreignKeyViolations(), 0);
  });

  test(
    'stores each ayah with its presentation, and its spans shifted',
    () async {
      final pack = await build();
      final raw = open(pack);
      final ayah = pack.surahs[0].ayat[0];
      final stored = raw.ayat(1).first.$2;
      expect(utf8.decode(stored), ayah.stored);
      expect(ayah.stored, startsWith(syntheticOpening));
      expect(ayah.stored, endsWith(syntheticEnding));
      expect(raw.words(1, 1), [
        for (final (i, (start, end)) in ayah.spans.indexed)
          (i + 1, start + ayah.shift, end + ayah.shift),
      ]);
      expect(raw.presentation(1, 1), [
        (1, 0, 0, syntheticOpening.length),
        (
          2,
          ayah.spans.length,
          ayah.shift + ayah.text.length,
          ayah.stored.length,
        ),
      ]);
      // Only the first ayah of a surah opens with a span.
      expect(raw.presentation(1, 2), hasLength(1));
    },
  );

  test('digests the stored text, presentation included', () async {
    final pack = await build();
    final raw = open(pack);
    for (var surah = 1; surah <= 3; surah++) {
      expect(pack.surahSha256['$surah'], raw.surahDigestOf(surah));
    }
  });

  test(
    'writes the font beside the pack, outside its files, with its entry',
    () async {
      final pack = await build();
      final manifest = pack.manifest;
      final font = manifest['font']! as Map<String, Object?>;
      expect(font['copyright'], syntheticFontCopyright);
      expect(
        font['sha256'],
        sha256.convert(await pack.fontFile.readAsBytes()).toString(),
      );
      expect(
        [for (final f in manifest['files']! as List) (f! as Map)['name']],
        [textFileName],
      );
      expect(
        [for (final s in manifest['sources']! as List) (s! as Map)['role']],
        ['text', 'edition_map', 'witness', 'search_forms'],
      );
    },
  );

  test('names no search_forms source for a pack with no forms', () async {
    final pack = await build(searchFormKinds: const []);
    expect((pack.manifest['counts']! as Map)['search_forms'], isEmpty);
    expect(
      [for (final s in pack.manifest['sources']! as List) (s! as Map)['role']],
      ['text', 'edition_map', 'witness'],
    );
    expect(open(pack).count('search_form'), 0);
  });

  test(
    'a pack of format 1 or 2 has no presentation, witness or font file',
    () async {
      for (final version in [1, 2]) {
        final pack = await build(
          surahs: defaultSyntheticSurahs,
          formatVersion: version,
        );
        expect(
          open(pack).tables().map((t) => t.name),
          isNot(contains('presentation')),
        );
        expect(pack.fontFile.existsSync(), isFalse);
        final font = pack.manifest['font']! as Map<String, Object?>;
        expect(font.keys, ['family', 'version', 'sha256']);
        expect(
          (pack.manifest['counts']! as Map<String, Object?>).containsKey(
            'presentations',
          ),
          isFalse,
        );
      }
    },
  );

  test(
    'refuses presentation spans, and their faults, before format 3',
    () async {
      await expectLater(build(formatVersion: 2), throwsArgumentError);
      await expectLater(
        build(
          surahs: defaultSyntheticSurahs,
          formatVersion: 2,
          fault: SyntheticFormat3Fault.missingFont,
        ),
        throwsArgumentError,
      );
    },
  );

  group('faults', () {
    test('wrongPresentationCount counts one row too many', () async {
      final pack = await build(
        fault: SyntheticFormat3Fault.wrongPresentationCount,
      );
      expect((pack.manifest['counts']! as Map)['presentations'], 14);
      expect(open(pack).count('presentation'), 13);
    });

    test('presentationNotAtEdge moves the opening span inward', () async {
      final raw = open(
        await build(fault: SyntheticFormat3Fault.presentationNotAtEdge),
      );
      expect(raw.presentation(1, 1).first, (1, 0, 1, 3));
    });

    test(
      'presentationOverlapsWord ends the opening span inside a word',
      () async {
        final raw = open(
          await build(fault: SyntheticFormat3Fault.presentationOverlapsWord),
        );
        expect(raw.presentation(1, 1).first, (1, 0, 0, 3));
        expect(raw.words(1, 1).first.$2, 2);
      },
    );

    test(
      'presentationWrongAfterWord gives the ending span one word too many',
      () async {
        final raw = open(
          await build(fault: SyntheticFormat3Fault.presentationWrongAfterWord),
        );
        expect(raw.presentation(1, 1).last.$2, 4);
      },
    );

    test('presentationEmptyBody covers the whole ayah with one span', () async {
      final pack = await build(
        fault: SyntheticFormat3Fault.presentationEmptyBody,
      );
      final raw = open(pack);
      expect(raw.presentation(1, 1), [
        (1, 0, 0, pack.surahs[0].ayat[0].stored.length),
      ]);
      expect((pack.manifest['counts']! as Map)['presentations'], 12);
      expect(raw.count('presentation'), 12);
    });

    test('missingFont deletes the font file', () async {
      final pack = await build(fault: SyntheticFormat3Fault.missingFont);
      expect(pack.fontFile.existsSync(), isFalse);
    });

    test(
      'changedFont changes one byte of the font file after hashing',
      () async {
        final pack = await build(fault: SyntheticFormat3Fault.changedFont);
        final font = pack.manifest['font']! as Map<String, Object?>;
        expect(
          sha256.convert(await pack.fontFile.readAsBytes()).toString(),
          isNot(font['sha256']),
        );
      },
    );
  });
}
