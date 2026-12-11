import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/models/pack_manifest_json.dart';
import 'package:holyquran/data/repositories/local_pack_repository.dart';
import 'package:holyquran/data/repositories/pack_quran_text_repository.dart';
import 'package:holyquran/data/services/manifest_signature.dart';
import 'package:holyquran/data/services/pack_database.dart';
import 'package:holyquran/data/services/pack_file_service.dart';
import 'package:holyquran/domain/models/mark_span.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/verified_pack.dart';
import 'package:holyquran/domain/models/word_span.dart';
import 'package:holyquran/utils/result.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../../testing/packs/raw_pack.dart';
import '../../../testing/packs/synthetic_files.dart' show syntheticArabic;
import '../../../testing/packs/synthetic_pack.dart';

// Format 3 (docs/CONTENT_PACKS.md): what is shown, copied and searched is
// each ayah's own span of the stored text. Every string is synthetic.

const _id = 'synthetic-text';

QuranAddress _at(String address) => QuranAddress.parse(address);

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('format3_text_repository');
  });
  tearDown(() => root.delete(recursive: true));

  /// The repository over [pack] without verifying its files, so that a
  /// defect the file hash would catch reaches the reading checks.
  PackQuranTextRepository unverified(SyntheticPack pack) {
    final manifest = (parsePackManifest(
      pack.manifestFile.readAsBytesSync(),
      pack: pack.directory.path,
    ) as Ok<PackManifest>).value;
    final database = PackDatabase.open(
      pack.textFile.path,
      formatVersion: manifest.formatVersion,
    );
    addTearDown(database.close);
    return PackQuranTextRepository(
      pack: VerifiedPack(
        directory: pack.directory.path,
        manifest: manifest,
        signatureChecked: false,
      ),
      database: database,
    );
  }

  T ok<T>(Result<T> result) => switch (result) {
    Ok(:final value) => value,
    Failure(:final error) => fail('$error'),
  };

  Matcher inconsistent(String reason) => isA<Failure<Object?>>().having(
    (failure) => failure.error,
    'error',
    isA<PackInconsistent>()
        .having((f) => f.pack, 'pack', _id)
        .having((f) => f.reason, 'reason', reason),
  );

  group('a pack stored with its presentation', () {
    late SyntheticPack pack;
    late PackQuranTextRepository repository;

    setUp(() async {
      pack = await buildSyntheticPack(
        root,
        surahs: presentedSyntheticSurahs,
        formatVersion: 3,
      );
      repository = unverified(pack);
    });

    test('is a format 3 pack that verifies as it is, font outside files', () {
      expect(pack.manifest['format_version'], 3);
      final files = pack.manifest['files']! as List<Object?>;
      expect(files, hasLength(1));
      expect(repository.font.file, packFontFileName);
      expect(repository.font.copyright, syntheticFontCopyright);
    });

    test('shows each ayah as its own span, byte for byte', () async {
      final raw = RawPack.open(pack.textFile);
      addTearDown(raw.close);
      for (final (s, surah) in pack.surahs.indexed) {
        for (final (number, stored) in raw.ayat(s + 1)) {
          final ayah = surah.ayat[number - 1];
          final shown = ok(
            await repository.ayahText(QuranAddress('hafs', s + 1, number)),
          );
          expect(
            utf8.encode(shown.verbatim),
            utf8.encode(ayah.text),
            reason: '${s + 1}:$number',
          );
          expect([
            ...utf8.encode(ayah.opening),
            ...utf8.encode(shown.verbatim),
            ...utf8.encode(ayah.ending),
          ], stored);
        }
      }
    });

    test('stores presentation outside every shown text', () async {
      final shown = ok(await repository.ayahText(_at('hafs:1:1')));
      expect(shown.verbatim, isNot(contains(syntheticOpening)));
      expect(shown.verbatim, isNot(contains(syntheticEnding)));
      expect(shown.verbatim, isNot(contains('\u{E000}')));
      expect(shown.verbatim, isNot(contains('\u{E001}')));
      expect(shown.verbatim.runes.first, isNot(0xA0));
      expect(shown.verbatim.runes.last, isNot(0xA0));
    });

    test(
      'leaves the text of an ayah the way it is stored in its span',
      () async {
        // Edge spaces and a decomposed letter survive: nothing is trimmed,
        // rejoined or normalised.
        expect(
          ok(await repository.ayahText(_at('hafs:1:4'))).verbatim,
          ' $syntheticArabic  ',
        );
        expect(
          ok(await repository.ayahText(_at('hafs:1:3'))).verbatim,
          '\u{6DA} Synthetic e\u{301} three',
        );
      },
    );

    test(
      'gives word and mark spans relative to the ayah\'s own span',
      () async {
        final raw = RawPack.open(pack.textFile);
        addTearDown(raw.close);
        for (final (s, surah) in pack.surahs.indexed) {
          for (final (a, ayah) in surah.ayat.indexed) {
            final at = QuranAddress('hafs', s + 1, a + 1);
            final words = ok(await repository.words(at));
            final marks = ok(await repository.marks(at));
            expect(
              [for (final w in words) (w.start, w.end)],
              ayah.spans,
              reason: '$at',
            );
            expect(
              [for (final m in marks) (m.afterWord, m.start, m.end)],
              [for (final m in ayah.markSpans) (m.afterWord, m.start, m.end)],
            );
            // The stored offsets are shifted by the opening span.
            expect(raw.words(s + 1, a + 1).map((w) => w.$2), [
              for (final (start, _) in ayah.spans) start + ayah.shift,
            ]);
          }
        }
      },
    );

    test('slices every word and mark out of the shown text', () async {
      final at = _at('hafs:1:5');
      final shown = ok(await repository.ayahText(at)).verbatim;
      expect(shown, 'Synthetic\u{6D6} joined');
      expect(ok(await repository.words(at)), const [
        WordSpan(number: 1, start: 0, end: 9),
        WordSpan(number: 2, start: 11, end: 17),
      ]);
      expect(ok(await repository.marks(at)), const [
        MarkSpan(number: 1, afterWord: 1, start: 9, end: 10),
      ]);
      expect(shown.substring(9, 10), '\u{6D6}');
    });

    test('shifts a mark by the opening span stored before its ayah', () async {
      final at = _at('hafs:1:5');
      final raw = RawPack.open(pack.textFile);
      addTearDown(raw.close);
      final stored = raw.marks(1, 5).single;
      // The ayah opens with a presentation span, so the mark is stored
      // that many code units later than it is read.
      expect(stored.$3 - 9, syntheticOpening.length);
      final mark = ok(await repository.marks(at)).single;
      expect((mark.start, mark.end), (9, 10));
      expect(
        ok(await repository.ayahText(at)).verbatim
            .substring(mark.start, mark.end),
        '\u{6D6}',
      );
    });

    test('finds an ayah or a word by address', () async {
      expect(ok(await repository.contains(_at('hafs:1:5'))), isTrue);
      expect(ok(await repository.contains(_at('hafs:1:5:2'))), isTrue);
      expect(ok(await repository.contains(_at('hafs:1:5:3'))), isFalse);
      expect(ok(await repository.contains(_at('hafs:1:6'))), isFalse);
    });

    test('counts the presentation rows against the manifest', () async {
      final counts = pack.manifest['counts']! as Map<String, Object?>;
      // Every ayah has an ending; the first of each surah, and the ayah that
      // also has a mark, an opening.
      expect(counts['presentations'], 9 + 3 + 1);
      expect(ok(await repository.surahs()), hasLength(3));
    });
  });

  group('a format 3 pack with no presentation', () {
    test(
      'shows each ayah as it is stored and has empty search forms',
      () async {
        final pack = await buildSyntheticPack(
          root,
          formatVersion: 3,
          searchFormKinds: const [],
        );
        final repository = unverified(pack);
        expect(
          (pack.manifest['counts']! as Map<String, Object?>)['presentations'],
          0,
        );
        expect(
          (pack.manifest['counts']! as Map<String, Object?>)['search_forms'],
          isEmpty,
        );
        for (final (s, surah) in pack.surahs.indexed) {
          for (final (a, ayah) in surah.ayat.indexed) {
            expect(
              ok(await repository.ayahText(QuranAddress('hafs', s + 1, a + 1)))
                  .verbatim,
              ayah.text,
            );
          }
        }
      },
    );
  });

  group('a corrupted format 3 pack', () {
    final faults = {
      SyntheticFormat3Fault.wrongPresentationCount:
          'counts.presentations is 14; the pack holds 13',
      SyntheticFormat3Fault.presentationNotAtEdge:
          'hafs:1:1: presentation span 1 is not at an edge of the ayah',
      SyntheticFormat3Fault.presentationOverlapsWord:
          'hafs:1:1: word 1 is outside the ayah or splits a character: [-1, 8)',
      SyntheticFormat3Fault.presentationWrongAfterWord:
          'hafs:1:1: presentation span 2 has after_word 4, not 3',
      SyntheticFormat3Fault.presentationEmptyBody:
          'hafs:1:1 holds nothing but its presentation',
    };

    for (final MapEntry(key: fault, value: reason) in faults.entries) {
      test('${fault.name} is refused and disables the pack', () async {
        final pack = await buildSyntheticPack(
          root,
          surahs: presentedSyntheticSurahs,
          formatVersion: 3,
          format3Fault: fault,
        );
        final failures = <PackFailure>[];
        final repository = PackQuranTextRepository(
          pack: VerifiedPack(
            directory: pack.directory.path,
            manifest: (parsePackManifest(
              pack.manifestFile.readAsBytesSync(),
              pack: _id,
            ) as Ok<PackManifest>).value,
            signatureChecked: false,
          ),
          database: PackDatabase.open(pack.textFile.path, formatVersion: 3),
          onDisabled: failures.add,
        );
        addTearDown(repository.close);
        final first = fault == SyntheticFormat3Fault.wrongPresentationCount
            ? await repository.surahs()
            : await repository.ayahText(_at('hafs:1:1'));
        expect(first, inconsistent(reason));
        expect(failures, hasLength(1));
        expect(
          await repository.ayahText(_at('hafs:2:1')),
          isA<Failure<Object?>>().having(
            (f) => f.error,
            'error',
            isA<PackDisabled>(),
          ),
        );
      });
    }

    test(
      'a changed byte of a presentation span fails the surah digest',
      () async {
        final pack = await buildSyntheticPack(
          root,
          surahs: presentedSyntheticSurahs,
          formatVersion: 3,
          fault: SyntheticFault.flippedByte,
        );
        final repository = unverified(pack);
        expect(
          await repository.ayahText(_at('hafs:1:1')),
          isA<Failure<Object?>>().having(
            (f) => f.error,
            'error',
            isA<SurahHashMismatch>().having((f) => f.surah, 'surah', 1),
          ),
        );
      },
    );

    test('a leading U+FEFF before the opening span is refused', () async {
      final pack = await buildSyntheticPack(
        root,
        surahs: presentedSyntheticSurahs,
        formatVersion: 3,
        fault: SyntheticFault.leadingBom,
      );
      final repository = unverified(pack);
      expect(
        await repository.ayahText(_at('hafs:1:1')),
        isA<Failure<Object?>>().having(
          (f) => f.error,
          'error',
          isA<TextEncodingRejected>(),
        ),
      );
    });
  });

  group('tokens of a format 3 ayah, as the integrity suite reads them', () {
    Future<PackQuranTextRepository> withAyah(
      String text,
      List<(int, int)> words,
      List<SyntheticMark> marks,
    ) async => unverified(
      await buildSyntheticPack(
        root,
        surahs: [
          SyntheticSurah(
            name: 'Synthetic surah',
            ayat: [
              SyntheticAyah(
                text,
                words: words,
                marks: marks,
                opening: syntheticOpening,
                ending: syntheticEnding,
              ),
            ],
          ),
        ],
        divisions: const [],
        sajdas: const [],
        formatVersion: 3,
      ),
    );

    String touching(String kinds, int at) => 'hafs:1:1: $kinds: [$at]';

    test('a mark that touches the word before it is read', () async {
      final repository = await withAyah(
        'ab\u{6DA} cd',
        const [(0, 2), (4, 6)],
        [(afterWord: 1, start: 2, end: 3)],
      );
      expect(ok(await repository.ayahText(_at('hafs:1:1'))).length, 6);
      expect(ok(await repository.words(_at('hafs:1:1'))), hasLength(2));
      expect(ok(await repository.marks(_at('hafs:1:1'))), hasLength(1));
    });

    test('a word that holds a space is refused', () async {
      final repository = await withAyah('ab cd', const [(0, 5)], const []);
      expect(
        await repository.ayahText(_at('hafs:1:1')),
        inconsistent('hafs:1:1: word 1 holds U+0020: [0, 5)'),
      );
    });

    test('a mark that spans a space is refused', () async {
      final repository = await withAyah(
        'ab \u{6DA}cd',
        const [(0, 2), (4, 6)],
        [(afterWord: 1, start: 2, end: 4)],
      );
      expect(
        await repository.ayahText(_at('hafs:1:1')),
        inconsistent('hafs:1:1: mark 1 holds U+0020: [2, 4)'),
      );
    });

    test('two words that touch are refused', () async {
      final repository = await withAyah('abcd', const [
        (0, 2),
        (2, 4),
      ], const []);
      expect(
        await repository.ayahText(_at('hafs:1:1')),
        inconsistent(touching('word touches the word after it', 2)),
      );
    });

    test('a mark that touches the word after it is refused', () async {
      final repository = await withAyah(
        '\u{6DA}ab',
        const [(1, 3)],
        [(afterWord: 0, start: 0, end: 1)],
      );
      expect(
        await repository.ayahText(_at('hafs:1:1')),
        inconsistent(touching('mark touches the word after it', 1)),
      );
    });

    test('two marks that touch are refused', () async {
      final repository = await withAyah(
        'ab \u{6DA}\u{6D6}',
        const [(0, 2)],
        [(afterWord: 1, start: 3, end: 4), (afterWord: 1, start: 4, end: 5)],
      );
      expect(
        await repository.ayahText(_at('hafs:1:1')),
        inconsistent(touching('mark touches the mark after it', 4)),
      );
    });

    test('a word that touches the mark after it is read', () async {
      final repository = await withAyah(
        'ab\u{6DA}',
        const [(0, 2)],
        [(afterWord: 1, start: 2, end: 3)],
      );
      expect(ok(await repository.marks(_at('hafs:1:1'))), hasLength(1));
    });
  });

  group('presentation rows that break the layout, text and digest intact', () {
    // 1:1 is stored as an opening span of 2 code units, 18 of its own and an
    // ending span of 2; it has three words.
    const surah = 1;
    final cases =
        <
          String,
          ({
            List<SyntheticPresentation> Function(
              List<SyntheticPresentation> rows,
              SyntheticAyah ayah,
            )
            edit,
            String reason,
          })
        >{
          'an opening span that follows a word': (
            edit: (rows, _) => [
              (afterWord: 1, start: rows[0].start, end: rows[0].end),
              rows[1],
            ],
            reason: 'hafs:1:1: presentation span 1 opens after a word',
          ),
          'a span in the middle of the ayah': (
            edit: (rows, _) => [
              rows[0],
              (afterWord: 3, start: 5, end: 6),
              rows[1],
            ],
            reason:
                'hafs:1:1: presentation span 2 is not at an edge of the ayah',
          ),
          'an ending span that overlaps the opening span': (
            edit: (rows, ayah) => [
              rows[0],
              (afterWord: 3, start: 1, end: ayah.stored.length),
            ],
            reason: 'hafs:1:1: presentation span 2 overlaps the span before',
          ),
          'an opening span with no ending span': (
            edit: (rows, _) => [rows[0]],
            reason:
                'hafs:1:1: text other than U+0020 outside every word and mark: '
                '[18, 20)',
          ),
          'an ending span that starts one code unit late': (
            edit: (rows, _) => [
              rows[0],
              (afterWord: 3, start: rows[1].start + 1, end: rows[1].end),
            ],
            reason:
                'hafs:1:1: text other than U+0020 outside every word and mark: '
                '[18, 19)',
          ),
          'an opening span that ends one code unit early': (
            edit: (rows, _) => [
              (afterWord: 0, start: 0, end: rows[0].end - 1),
              rows[1],
            ],
            reason:
                'hafs:1:1: text other than U+0020 outside every word and mark: '
                '[0, 1)',
          ),
          'an ending span that ends before the text does': (
            edit: (rows, _) => [
              rows[0],
              (afterWord: 3, start: rows[1].start, end: rows[1].end - 1),
            ],
            reason:
                'hafs:1:1: presentation span 2 is not at an edge of the ayah',
          ),
          'a span that is empty': (
            edit: (rows, _) => [(afterWord: 0, start: 0, end: 0), rows[1]],
            reason:
                'hafs:1:1: presentation span 1 is empty, outside the ayah or '
                'splits a character: [0, 0)',
          ),
          'a span past the end of the text': (
            edit: (rows, ayah) => [
              rows[0],
              (afterWord: 3, start: rows[1].start, end: ayah.stored.length + 1),
            ],
            reason:
                'hafs:1:1: presentation span 2 is empty, outside the ayah or '
                'splits a character: [20, 23)',
          ),
        };

    for (final MapEntry(key: name, value: (:edit, :reason)) in cases.entries) {
      test('$name is refused', () async {
        final pack = await buildSyntheticPack(
          root,
          surahs: presentedSyntheticSurahs,
          formatVersion: 3,
          editPresentation: edit,
        );
        final repository = unverified(pack);
        expect(
          await repository.ayahText(_at('hafs:$surah:1')),
          inconsistent(reason),
        );
      });
    }

    test('a span that splits a surrogate pair is refused', () async {
      final pack = await buildSyntheticPack(
        root,
        surahs: [
          const SyntheticSurah(
            name: 'Synthetic surah',
            ayat: [
              SyntheticAyah(
                'Synthetic ayah',
                opening: '\u{1F600}',
                ending: syntheticEnding,
              ),
            ],
          ),
        ],
        divisions: const [],
        sajdas: const [],
        formatVersion: 3,
        editPresentation: (rows, _) => [
          (afterWord: 0, start: 0, end: 1),
          rows[1],
        ],
      );
      expect(
        await unverified(pack).ayahText(_at('hafs:1:1')),
        inconsistent(
          'hafs:1:1: presentation span 1 is empty, outside the ayah or '
          'splits a character: [0, 1)',
        ),
      );
    });

    test('a span number that skips is refused', () async {
      final pack = await buildSyntheticPack(
        root,
        surahs: presentedSyntheticSurahs,
        formatVersion: 3,
      );
      sqlite3.open(pack.textFile.path)
        ..execute(
          'UPDATE presentation SET number = 3 '
          'WHERE surah = 1 AND ayah = 1 AND number = 2',
        )
        ..close();
      expect(
        await unverified(pack).ayahText(_at('hafs:1:1')),
        inconsistent('hafs:1:1: presentation span 2 is numbered 3'),
      );
    });

    test(
      'a pack that opens a surah nowhere keeps the layout of the others',
      () async {
        final pack = await buildSyntheticPack(
          root,
          surahs: presentedSyntheticSurahs,
          formatVersion: 3,
        );
        final repository = unverified(pack);
        expect(
          ok(await repository.ayahText(_at('hafs:2:2'))).verbatim,
          'ab \u{1F600} cd',
        );
      },
    );
  });

  group('formats 1 and 2', () {
    for (final version in [1, 2]) {
      test(
        'read text outside the words as before, in format $version',
        () async {
          // The gap rule is format 3's: older packs are read unchanged.
          final pack = await buildSyntheticPack(
            root,
            formatVersion: version,
            surahs: const [
              SyntheticSurah(
                name: 'Synthetic surah',
                ayat: [
                  SyntheticAyah(
                    'Synthetic ayah one',
                    words: [(0, 9)],
                    marks: [],
                  ),
                ],
              ),
            ],
            divisions: const [],
            sajdas: const [],
          );
          final repository = unverified(pack);
          expect(
            ok(await repository.ayahText(_at('hafs:1:1'))).verbatim,
            'Synthetic ayah one',
          );
          expect(ok(await repository.words(_at('hafs:1:1'))), const [
            WordSpan(number: 1, start: 0, end: 9),
          ]);
        },
      );
    }
  });

  group('verification of a format 3 pack', () {
    test(
      'checks the text file only: the font is not among the files',
      () async {
        final pack = await buildSyntheticPack(
          root,
          surahs: presentedSyntheticSurahs,
          formatVersion: 3,
        );
        final verified = await const LocalPackRepository(
          files: PackFileService(),
          signatures: SignatureNotConfigured(),
        ).verify(pack.directory.path);
        final value = switch (verified) {
          Ok(:final value) => value,
          Failure(:final error) => fail('$error'),
        };
        expect(value.manifest.formatVersion, 3);
        expect([for (final f in value.manifest.files) f.name], [textFileName]);
        expect(value.manifest.font.file, packFontFileName);

        final opened = PackQuranTextRepository.open(value);
        final repository = switch (opened) {
          Ok(:final value) => value,
          Failure(:final error) => fail('$error'),
        };
        addTearDown(repository.close);
        expect(
          ok(await repository.ayahText(_at('hafs:1:2'))).verbatim,
          'Synthetic \u{E9} \u{6D6} two \u{6D7} \u{6E9}',
        );
      },
    );
  });
}
