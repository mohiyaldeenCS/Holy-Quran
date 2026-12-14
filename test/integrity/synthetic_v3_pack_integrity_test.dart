import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/utils/result.dart';

import '../../testing/packs/raw_pack.dart';
import '../../testing/packs/synthetic_pack.dart';
import '../../testing/packs/synthetic_pack_font.dart';
import '../../testing/packs/synthetic_recitation_pack.dart';
import '../../testing/packs/synthetic_tafsir_pack.dart';
import '../data/timing/timing_pack_fixture.dart';
import 'pack_integrity_suite.dart';
import 'recitation_pack_integrity_suite.dart';
import 'tafsir_pack_integrity_suite.dart';
import 'timing_pack_integrity_suite.dart';

// The integrity suites on synthetic packs of format 3 (D-206), each fault of
// a format 3 pack shown to be caught by the check written for it, and the
// signature the suite can require (HOLYQURAN_REQUIRE_SIGNATURE). Synthetic
// text only.

/// The public key of the Ed25519 key pair of the seed of 32 bytes of 1: a
/// synthetic key of these tests, never a key the app holds.
const _testPublicKey = [
  138, 136, 227, 221, 116, 9, 241, 149, 253, 82, 219, 45, 60, 186, 93, 114, //
  202, 103, 9, 191, 29, 148, 18, 27, 243, 116, 136, 1, 180, 15, 111, 92,
];

void main() {
  late Directory root;
  var built = 0;
  final algorithm = Ed25519();

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('synthetic_v3_integrity');
  });
  tearDownAll(() => root.delete(recursive: true));

  Future<SyntheticPack> build({
    List<SyntheticSurah>? surahs,
    SyntheticFormat3Fault? fault,
    List<SyntheticPresentation> Function(
      List<SyntheticPresentation> rows,
      SyntheticAyah ayah,
    )?
    editPresentation,
    List<String> searchFormKinds = defaultSyntheticSearchFormKinds,
  }) => buildSyntheticPack(
    Directory('${root.path}/${built++}'),
    formatVersion: presentedPackFormatVersion,
    surahs: surahs ?? presentedSyntheticSurahs,
    format3Fault: fault,
    editPresentation: editPresentation,
    searchFormKinds: searchFormKinds,
  );

  Future<PackUnderTest> open(
    SyntheticPack pack, {
    bool requireSignature = false,
    List<List<int>> publicKeys = const [],
    bool synthetic = true,
  }) async {
    final loaded = await PackUnderTest.load(
      pack.directory.path,
      requireSignature: requireSignature,
      publicKeys: publicKeys,
      synthetic: synthetic,
    );
    addTearDown(loaded.close);
    return loaded;
  }

  Future<List<String>> problemsOf(
    SyntheticPack pack,
    PackCheck check, {
    bool requireSignature = false,
    bool synthetic = true,
  }) async => check(
    await open(pack, requireSignature: requireSignature, synthetic: synthetic),
  );

  definePackIntegritySuite(
    'a synthetic format 3 text pack',
    () async => (await build()).directory.path,
    synthetic: true,
  );

  definePackIntegritySuite(
    'a synthetic format 3 text pack without search forms',
    () async => (await build(searchFormKinds: const [])).directory.path,
    synthetic: true,
  );

  definePackIntegritySuite(
    'a synthetic format 3 text pack with no presentation span',
    () async => (await build(surahs: defaultSyntheticSurahs)).directory.path,
    synthetic: true,
  );

  group('a format 3 text pack the other suites read', () {
    late String textPack;
    setUpAll(() async => textPack = (await build()).directory.path);

    defineTafsirPackIntegritySuite(
      'a synthetic tafsir pack over it',
      () async =>
          (await buildSyntheticTafsirPack(Directory('${root.path}/tafsir')))
              .directory
              .path,
      textPackDirectory: () async => textPack,
    );

    defineRecitationPackIntegritySuite(
      'a synthetic recitation pack over it',
      () async => (await buildSyntheticRecitationPack(
        Directory('${root.path}/recitation'),
      )).directory.path,
      textPackDirectory: () async => textPack,
    );

    defineTimingPackIntegritySuite('a synthetic timing pack over it', () async {
      final text = RawPack.open(File('$textPack/$textFileName'));
      final ayat = text.rows(
        'SELECT surah, ayah, max(number) FROM word '
        'GROUP BY surah, ayah ORDER BY surah, ayah LIMIT 3',
      );
      text.close();
      final rows = <SegmentRow>[
        for (final [surah, ayah, words] in ayat)
          (surah! as int, ayah! as int, 1, words! as int, 0, 400),
      ];
      return (await buildTimingPack(
        Directory('${root.path}/timing'),
        rows: rows,
        fields: timingManifestFields(ayat: rows.length, segments: rows.length),
      )).path;
    }, textPackDirectory: () async => textPack);
  });

  group('what is shown is the own span', () {
    test(
      'the stored text of a presented ayah is longer than its own',
      () async {
        final pack = await open(await build());
        final surah = pack.raw.surahs().first.number;
        final stored = {
          for (final (number, bytes) in pack.raw.ayat(surah)) number: bytes,
        };
        var shorter = 0;
        for (final (number, own) in pack.ownAyat(surah)) {
          if (own.length < stored[number]!.length) shorter++;
          expect(own, isNotEmpty);
        }
        expect(shorter, greaterThan(0));
      },
    );

    test('the repository gives the own span, not the stored text', () async {
      final pack = await open(await build());
      expect(await storedTextProblems(pack), isEmpty);
      final repository = pack.openRepository();
      final address = QuranAddress(repository.riwaya, 1, 1);
      final shown = switch (await repository.ayahText(address)) {
        Ok(:final value) => utf8.encode(value.verbatim),
        Failure(:final error) => fail('$error'),
      };
      final stored = pack.raw.ayat(1).first.$2;
      expect(shown.length, lessThan(stored.length));
      expect(shown, pack.ownAyat(1).first.$2);
    });
  });

  group('the format 3 checks find the fault', () {
    final checks = <SyntheticFormat3Fault, PackCheck>{
      SyntheticFormat3Fault.wrongPresentationCount: countProblems,
      SyntheticFormat3Fault.presentationNotAtEdge: presentationProblemsOfPack,
      SyntheticFormat3Fault.presentationOverlapsWord:
          presentationProblemsOfPack,
      SyntheticFormat3Fault.presentationWrongAfterWord:
          presentationProblemsOfPack,
      SyntheticFormat3Fault.presentationEmptyBody: presentationProblemsOfPack,
      SyntheticFormat3Fault.missingFont: fontProblems,
      SyntheticFormat3Fault.changedFont: fontProblems,
    };

    test('every fault has a check', () {
      expect(checks.keys.toSet(), SyntheticFormat3Fault.values.toSet());
    });

    for (final MapEntry(key: fault, value: check) in checks.entries) {
      test(fault.name, () async {
        final pack = await build(fault: fault);
        expect(await problemsOf(pack, check), isNotEmpty);
      });
    }

    test('a font the engine is given is the one the manifest names', () async {
      for (final fault in [
        SyntheticFormat3Fault.missingFont,
        SyntheticFormat3Fault.changedFont,
      ]) {
        final problems = await problemsOf(
          await build(fault: fault),
          fontLoadProblems,
        );
        expect(problems, hasLength(1), reason: fault.name);
      }
    });

    test('an offset of the ending span moved into the own span', () async {
      final pack = await build(
        editPresentation: (rows, ayah) => [
          for (final row in rows)
            row.afterWord == 0
                ? row
                : (
                    afterWord: row.afterWord,
                    start: row.start - 1,
                    end: row.end,
                  ),
        ],
      );
      final loaded = await open(pack);
      expect(await spanProblemsOfPack(loaded), isNotEmpty);
    });

    test('a pack of format 3 that counts no presentation', () async {
      final pack = await build(surahs: defaultSyntheticSurahs);
      final loaded = await open(pack);
      expect(loaded.manifest.counts.presentations, 0);
      expect(await countProblems(loaded), isEmpty);
    });

    test('a pack that is not synthetic may not carry the synthetic family '
        'name', () async {
      final pack = await build();
      expect(await problemsOf(pack, fontProblems), isEmpty);
      final real = await problemsOf(pack, fontProblems, synthetic: false);
      expect(real, [
        startsWith('font.family is $syntheticPackFontFamily; $fontFileName'),
      ]);
    });

    test('a format 3 manifest without the font file entry', () async {
      final pack = await build();
      await pack.fontFile.delete();
      expect(await problemsOf(pack, fontProblems), [
        '$fontFileName is missing',
      ]);
    });
  });

  group('readPresentation', () {
    const text = '0123456789';
    const opening = (1, 0, 0, 2);
    const ending = (2, 3, 8, 10);

    ({int start, int end}) own(
      List<StoredPresentation> spans, [
      int words = 3,
    ]) {
      final (span, problems) = readPresentation('a', text, spans, words);
      expect(problems, isEmpty, reason: '$spans');
      return span;
    }

    List<String> problems(List<StoredPresentation> spans, [int words = 3]) =>
        readPresentation('a', text, spans, words).$2;

    test('reads no span, an opening, an ending and both', () {
      expect(own([]), (start: 0, end: 10));
      expect(own([opening]), (start: 2, end: 10));
      expect(own([(1, 3, 8, 10)]), (start: 0, end: 8));
      expect(own([opening, ending]), (start: 2, end: 8));
    });

    test('names a span that is numbered wrong, empty or outside', () {
      expect(problems([(2, 0, 0, 2)]), isNotEmpty);
      expect(problems([(1, 0, 2, 2)]), isNotEmpty);
      expect(problems([(1, 0, 0, 11)]), isNotEmpty);
      expect(problems([(1, 0, -1, 2)]), isNotEmpty);
    });

    test('names a span in the middle, and a third span', () {
      expect(problems([(1, 1, 3, 5)]), isNotEmpty);
      expect(problems([opening, (2, 1, 4, 6), ending]), isNotEmpty);
    });

    test('names an opening after a word and an ending after too few', () {
      expect(problems([(1, 1, 0, 2)]), isNotEmpty);
      expect(problems([opening, (2, 2, 8, 10)]), isNotEmpty);
    });

    test('names an ending that overlaps the opening', () {
      expect(problems([opening, (2, 3, 1, 10)]), isNotEmpty);
    });

    test('names an ayah that is nothing but presentation', () {
      expect(problems([(1, 0, 0, 10)]), isNotEmpty);
      expect(problems([(1, 0, 0, 5), (2, 3, 5, 10)]), isNotEmpty);
    });

    test('names an offset inside a surrogate pair', () {
      final (_, found) = readPresentation('a', 'a\u{1F600}b', [
        (1, 0, 0, 2),
      ], 0);
      expect(found, isNotEmpty);
    });
  });

  group('the signature the suite can require', () {
    Future<SimpleKeyPair> keyOf(int seed) =>
        algorithm.newKeyPairFromSeed(List.filled(32, seed));

    Future<List<int>> publicKeyOf(SimpleKeyPair key) async =>
        (await key.extractPublicKey()).bytes;

    Future<SyntheticPack> signed(SimpleKeyPair key) async {
      final pack = await build();
      await File('${pack.manifestFile.path}.sig').writeAsBytes(
        (await algorithm.sign(
          await pack.manifestFile.readAsBytes(),
          keyPair: key,
        )).bytes,
      );
      return pack;
    }

    void expectRejected(PackUnderTest pack) {
      expect(
        pack.verification,
        isA<Failure<Object?>>().having(
          (failure) => failure.error,
          'error',
          isA<SignatureRejected>(),
        ),
      );
      expect(() => pack.verified, throwsA(isA<TestFailure>()));
    }

    test('the test key is the one the suite below is given', () async {
      expect(await publicKeyOf(await keyOf(1)), _testPublicKey);
    });

    definePackIntegritySuite(
      'a pack signed with the key it is checked against passes the suite',
      () async => (await signed(await keyOf(1))).directory.path,
      requireSignature: true,
      publicKeys: [_testPublicKey],
      synthetic: true,
    );

    test('a signed pack is verified as signed', () async {
      final pack = await open(
        await signed(await keyOf(1)),
        requireSignature: true,
        publicKeys: [_testPublicKey],
      );
      expect(pack.verified.signatureChecked, isTrue);
    });

    test('a pack with no signature file fails', () async {
      final pack = await open(
        await build(),
        requireSignature: true,
        publicKeys: [_testPublicKey],
      );
      expectRejected(pack);
    });

    test('a pack signed with another key fails', () async {
      final pack = await open(
        await signed(await keyOf(2)),
        requireSignature: true,
        publicKeys: [_testPublicKey],
      );
      expectRejected(pack);
    });

    test('a manifest changed after signing fails', () async {
      final pack = await signed(await keyOf(1));
      await pack.manifestFile.writeAsBytes([
        ...await pack.manifestFile.readAsBytes(),
        0x20,
      ]);
      final loaded = await open(
        pack,
        requireSignature: true,
        publicKeys: [_testPublicKey],
      );
      expectRejected(loaded);
    });

    test('with no embedded key a signed pack fails', () async {
      final pack = await open(
        await signed(await keyOf(1)),
        requireSignature: true,
      );
      expectRejected(pack);
    });

    test('without the requirement an unsigned pack passes as before', () async {
      final pack = await open(await build());
      expect(pack.verification, isA<Ok<Object?>>());
      expect(pack.verified.signatureChecked, isFalse);
    });

    test('without the requirement a signature is not checked', () async {
      final pack = await open(await signed(await keyOf(2)));
      expect(pack.verification, isA<Ok<Object?>>());
      expect(pack.verified.signatureChecked, isFalse);
    });
  });

  test('the manifest of a format 3 pack lists no font file', () async {
    final pack = await open(await build());
    expect(pack.manifest.files.map((f) => f.name), [textFileName]);
    expect(pack.manifest.font.file, fontFileName);
    expect(pack.manifest.kind, PackKind.text);
  });
}
