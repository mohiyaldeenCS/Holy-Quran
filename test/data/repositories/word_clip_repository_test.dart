import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/data/repositories/word_clip_repository.dart';
import 'package:holyquran/data/repositories/word_timing_repository.dart';
import 'package:holyquran/domain/models/catalogue_entry.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/playback_segment.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/recitation.dart';
import 'package:holyquran/domain/models/word_segment.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/fakes/fake_chosen_recitation_repository.dart';

QuranAddress _word(String source) => QuranAddress.parse(source);

WordSegment _segment(int first, int last, int startMs, int endMs) =>
    WordSegment(
      firstWord: first,
      lastWord: last,
      start: Duration(milliseconds: startMs),
      end: Duration(milliseconds: endMs),
    );

/// Synthetic timing of `hafs:1:1`: words 1 and 2 have their own segments,
/// 3 and 4 share one. `hafs:1:2` has no row, as a dropped ayah has none.
final _timing = {
  _word('hafs:1:1'): [
    _segment(1, 1, 120, 480),
    _segment(2, 2, 480, 990),
    _segment(3, 4, 1010, 1700),
  ],
};

final class _FakeTiming extends ChangeNotifier implements WordTimingRepository {
  _FakeTiming(this.rows);

  final Map<QuranAddress, List<WordSegment>> rows;
  Result<List<WordSegment>>? failure;
  final asked = <(String, QuranAddress)>[];

  @override
  Future<bool> hasWordTiming(String recitationId) async => true;

  @override
  Future<Result<List<WordSegment>>> segments(
    String recitationId,
    QuranAddress address,
  ) async {
    asked.add((recitationId, address));
    return failure ?? Ok(rows[address] ?? const []);
  }
}

CatalogueRecitation _listed({
  RecitationUnit unit = RecitationUnit.ayah,
  String riwaya = 'hafs',
  String? timingPackId = 'synthetic-recitation-timing',
}) => CatalogueRecitation(
  recitation: Recitation(
    id: 'synthetic-listed',
    reciter: 'Synthetic reciter',
    riwaya: riwaya,
    style: 'Synthetic style',
    unit: unit,
    hasWordTiming: timingPackId != null,
    rightsComplete: true,
  ),
  qualities: const [64, 128],
  packId: 'synthetic-recitation',
  timingPackId: timingPackId,
);

void main() {
  late FakeChosenRecitationRepository chosen;
  late _FakeTiming timing;
  late List<PlaybackSource> located;
  Future<LocatedAudio?> Function() fileIs = () async =>
      (uri: Uri.parse('https://audio.test/1-1'), streamed: true);
  late WordClipRepository repository;

  setUp(() {
    chosen = FakeChosenRecitationRepository(recitations: [_listed()]);
    timing = _FakeTiming(_timing);
    located = [];
    fileIs = () async =>
        (uri: Uri.parse('https://audio.test/1-1'), streamed: true);
    repository = PlayerWordClipRepository(
      chosen: chosen,
      timing: timing,
      locate: (recitation, source) {
        located.add(source);
        return fileIs();
      },
    );
  });

  test('gives the bounds of a word that has its own segment', () async {
    final clip = await repository.clipOf(_word('hafs:1:1:2'));

    expect(clip?.start, const Duration(milliseconds: 480));
    expect(clip?.end, const Duration(milliseconds: 990));
    expect(clip?.word, _word('hafs:1:1:2'));
    expect(clip?.ayah, _word('hafs:1:1'));
    expect(clip?.recitation.id, 'synthetic-listed');
    expect(timing.asked, [('synthetic-listed', _word('hafs:1:1'))]);
    expect(located, [AyahFile(_word('hafs:1:1'))]);
  });

  test('gives the first word its bounds from the file start', () async {
    final clip = await repository.clipOf(_word('hafs:1:1:1'));

    expect(clip?.start, const Duration(milliseconds: 120));
    expect(clip?.end, const Duration(milliseconds: 480));
  });

  group('gives none', () {
    test('for a word merged with another (D-221 (1))', () async {
      expect(await repository.clipOf(_word('hafs:1:1:3')), isNull);
      expect(await repository.clipOf(_word('hafs:1:1:4')), isNull);
    });

    test('for a dropped ayah, which has no segments (D-221 (2))', () async {
      expect(await repository.clipOf(_word('hafs:1:2:1')), isNull);
    });

    test('for a word the timing has no segment for', () async {
      expect(await repository.clipOf(_word('hafs:1:1:9')), isNull);
    });

    test('for a recitation without word timing (D-033)', () async {
      chosen.recitations = [_listed(timingPackId: null)];

      expect(await repository.clipOf(_word('hafs:1:1:2')), isNull);
      expect(timing.asked, isEmpty);
    });

    test('for a timing pack that is installed but unsound', () async {
      timing.failure = const Failure<List<WordSegment>>(
        PackDisabled('synthetic-recitation-timing'),
      );

      expect(await repository.clipOf(_word('hafs:1:1:2')), isNull);
    });

    test('when no recitation is listed', () async {
      chosen.recitations = const [];

      expect(await repository.clipOf(_word('hafs:1:1:2')), isNull);
      expect(timing.asked, isEmpty);
    });

    test('for an ayah address, which is no word', () async {
      expect(await repository.clipOf(_word('hafs:1:1')), isNull);
    });

    test('for a recitation cut by surah', () async {
      chosen.recitations = [_listed(unit: RecitationUnit.surah)];

      expect(await repository.clipOf(_word('hafs:1:1:2')), isNull);
      expect(timing.asked, isEmpty);
    });

    test('for a word of another riwaya than the recitation\'s', () async {
      chosen.recitations = [_listed(riwaya: 'warsh')];

      expect(await repository.clipOf(_word('hafs:1:1:2')), isNull);
      expect(timing.asked, isEmpty);
    });

    test('when the recitation has no file for the ayah', () async {
      fileIs = () async => null;

      expect(await repository.clipOf(_word('hafs:1:1:2')), isNull);
    });

    test('when the file cannot be had now', () async {
      fileIs = () async =>
          throw const AudioUnavailable(PlayerError.connectionFailed);

      expect(await repository.clipOf(_word('hafs:1:1:2')), isNull);
    });
  });

  test('follows the recitation chosen now', () async {
    final other = CatalogueRecitation(
      recitation: Recitation(
        id: 'synthetic-other',
        reciter: 'Other reciter',
        riwaya: 'hafs',
        style: 'Synthetic style',
        unit: RecitationUnit.ayah,
        hasWordTiming: true,
        rightsComplete: true,
      ),
      qualities: const [128],
      packId: 'synthetic-other-pack',
      timingPackId: 'synthetic-other-timing',
    );
    chosen.recitations = [_listed(), other];
    chosen.chosenId = 'synthetic-other';

    final clip = await repository.clipOf(_word('hafs:1:1:1'));

    expect(clip?.recitation.id, 'synthetic-other');
    expect(timing.asked.single.$1, 'synthetic-other');
  });
}
