import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/domain/models/pack_manifest.dart';
import 'package:holyquran/domain/models/timing_binding.dart';
import 'package:holyquran/domain/models/word_segment.dart';

import '../../data/timing/timing_manifests.dart';

PackManifest _timing({
  String textId = 'text',
  String textSeed = 'text',
  String recitationId = 'rec',
  int recitationVersion = 1,
}) => PackManifest(
  formatVersion: 4,
  id: 'rec-timing',
  kind: PackKind.timing,
  version: 1,
  changelog: const [],
  riwaya: 'hafs',
  sources: [syntheticSource(SourceRole.timing)],
  files: const [syntheticFile],
  recitationPack: TimingRecitationRef(
    id: recitationId,
    version: recitationVersion,
  ),
  textPack: TimingTextRef(id: textId, surahSha256: syntheticDigests(textSeed)),
  counts: const TimingCounts(ayat: 1, segments: 1),
  reviews: const [],
);

void main() {
  group('timingBinds', () {
    test('holds when the text and recitation packs are the named ones', () {
      expect(
        timingBinds(
          timing: _timing(),
          text: syntheticTextManifest(),
          recitation: syntheticRecitationManifest(),
        ),
        isTrue,
      );
    });

    test('fails for another text pack id', () {
      expect(
        timingBinds(
          timing: _timing(),
          text: syntheticTextManifest(id: 'other'),
          recitation: syntheticRecitationManifest(),
        ),
        isFalse,
      );
    });

    test('fails when one surah digest differs', () {
      final text = PackManifest(
        formatVersion: 3,
        id: 'text',
        kind: PackKind.text,
        version: 1,
        changelog: const [],
        riwaya: 'hafs',
        edition: 'synthetic',
        font: const PackFont(family: 'f', version: '1', sha256: ''),
        sources: [syntheticSource(SourceRole.text)],
        files: const [syntheticFile],
        surahSha256: {...syntheticDigests(), 114: 'changed'},
        counts: syntheticTextManifest().counts,
        reviews: const [],
      );
      expect(
        timingBinds(
          timing: _timing(),
          text: text,
          recitation: syntheticRecitationManifest(),
        ),
        isFalse,
      );
    });

    test('fails for another recitation pack id', () {
      expect(
        timingBinds(
          timing: _timing(),
          text: syntheticTextManifest(),
          recitation: syntheticRecitationManifest(id: 'other'),
        ),
        isFalse,
      );
    });

    test('fails for another recitation pack version', () {
      expect(
        timingBinds(
          timing: _timing(),
          text: syntheticTextManifest(),
          recitation: syntheticRecitationManifest(version: 2),
        ),
        isFalse,
      );
    });

    test('fails when a manifest is of the wrong kind', () {
      expect(
        timingBinds(
          timing: syntheticRecitationManifest(),
          text: syntheticTextManifest(),
          recitation: syntheticRecitationManifest(),
        ),
        isFalse,
      );
      expect(
        timingBinds(
          timing: _timing(),
          text: syntheticRecitationManifest(),
          recitation: syntheticRecitationManifest(),
        ),
        isFalse,
      );
      expect(
        timingBinds(
          timing: _timing(),
          text: syntheticTextManifest(),
          recitation: syntheticTextManifest(),
        ),
        isFalse,
      );
    });
  });

  group('PackManifest of kind timing', () {
    test('is refused without its recitation and text packs', () {
      expect(
        () => PackManifest(
          formatVersion: 4,
          id: 'rec-timing',
          kind: PackKind.timing,
          version: 1,
          changelog: const [],
          riwaya: 'hafs',
          sources: [syntheticSource(SourceRole.timing)],
          files: const [syntheticFile],
          counts: const TimingCounts(ayat: 1, segments: 1),
          reviews: const [],
        ),
        throwsArgumentError,
      );
    });

    test('is refused with the counts of another kind', () {
      expect(
        () => PackManifest(
          formatVersion: 4,
          id: 'rec-timing',
          kind: PackKind.timing,
          version: 1,
          changelog: const [],
          riwaya: 'hafs',
          sources: [syntheticSource(SourceRole.timing)],
          files: const [syntheticFile],
          recitationPack: const TimingRecitationRef(id: 'rec', version: 1),
          textPack: TimingTextRef(id: 'text', surahSha256: syntheticDigests()),
          counts: const RecitationCounts(files: 1),
          reviews: const [],
        ),
        throwsArgumentError,
      );
    });

    test('is the only kind with a recitation or text pack reference', () {
      expect(
        () => PackManifest(
          formatVersion: 2,
          id: 'rec',
          kind: PackKind.recitation,
          version: 1,
          changelog: const [],
          riwaya: 'hafs',
          sources: [syntheticSource(SourceRole.recitation)],
          files: const [syntheticFile],
          recitationPack: const TimingRecitationRef(id: 'rec', version: 1),
          counts: const RecitationCounts(files: 1),
          reviews: const [],
        ),
        throwsArgumentError,
      );
      expect(
        () => syntheticRecitationManifest().recitationPack,
        throwsStateError,
      );
      expect(() => syntheticRecitationManifest().textPack, throwsStateError);
    });

    test('keeps the digests it was given, unmodifiable', () {
      final ref = _timing().textPack;
      expect(() => ref.surahSha256[1] = 'x', throwsUnsupportedError);
    });
  });

  group('WordSegment', () {
    WordSegment segment({
      int first = 1,
      int last = 2,
      int start = 0,
      int end = 5,
    }) => WordSegment(
      firstWord: first,
      lastWord: last,
      start: Duration(milliseconds: start),
      end: Duration(milliseconds: end),
    );

    test('equals a segment of the same words and times', () {
      expect(segment(), segment());
      expect(segment().hashCode, segment().hashCode);
      expect(segment(), isNot(segment(end: 6)));
      expect(segment(), isNot(segment(first: 2)));
    });

    test('refuses words below 1, words out of order and an empty time', () {
      expect(() => segment(first: 0), throwsA(isA<AssertionError>()));
      expect(() => segment(first: 3), throwsA(isA<AssertionError>()));
      expect(() => segment(start: 5), throwsA(isA<AssertionError>()));
      expect(() => segment(start: -1), throwsA(isA<AssertionError>()));
    });
  });
}
