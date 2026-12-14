import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/repositories/spoken_range_repository.dart';
import 'package:holyquran/data/repositories/word_timing_repository.dart';
import 'package:holyquran/domain/models/pack_failure.dart';
import 'package:holyquran/domain/models/playback_plan.dart';
import 'package:holyquran/domain/models/playback_range.dart';
import 'package:holyquran/domain/models/playback_rules.dart';
import 'package:holyquran/domain/models/playback_segment.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/recitation.dart';
import 'package:holyquran/domain/models/repeat_mode.dart';
import 'package:holyquran/domain/models/spoken_range.dart';
import 'package:holyquran/domain/models/word_segment.dart';
import 'package:holyquran/utils/result.dart';

import '../../../testing/fakes/fake_player_repository.dart';

// The words spoken follow the player's position in the ayah's file: placed
// by each report, moved at each boundary in between, at the playback speed
// (SY-02, SY-04, D-221 (4)). The timing is synthetic.

const _recitationId = 'synthetic-recitation';

QuranAddress _ayah(int surah, int ayah) => QuranAddress('hafs', surah, ayah);

WordSegment _words(int first, int last, int startMs, int endMs) => WordSegment(
  firstWord: first,
  lastWord: last,
  start: Duration(milliseconds: startMs),
  end: Duration(milliseconds: endMs),
);

final _timed = [
  _words(1, 1, 0, 500),
  _words(2, 3, 500, 1400),
  _words(5, 5, 1600, 2000),
];

final _plan = PlaybackPlan(
  recitation: Recitation(
    id: _recitationId,
    reciter: 'Synthetic reciter',
    riwaya: 'hafs',
    style: 'Synthetic style',
    unit: RecitationUnit.ayah,
    hasWordTiming: true,
    rightsComplete: true,
  ),
  range: FromAyahTool(_ayah(2, 1), AyahToolEnd.surah),
  repeat: RepeatMode.once,
  silence: Duration.zero,
  continuesToNextSurah: false,
  hasAyahBoundaries: true,
  segments: const [],
);

PlaybackSegment _segment(
  QuranAddress ayah, {
  SegmentKind kind = SegmentKind.ayah,
  PlaybackSource? source,
}) => PlaybackSegment(
  kind: kind,
  address: ayah,
  source: source ?? AyahFile(ayah),
  repeat: 1,
);

/// The timing of each ayah, answered after a microtask, or after [delay]
/// as a first read that verifies the whole pack; an ayah not given has
/// none.
final class _Timing extends ChangeNotifier implements WordTimingRepository {
  Map<QuranAddress, Result<List<WordSegment>>> answers = {};
  final asked = <(String, QuranAddress)>[];
  Duration? delay;

  @override
  Future<bool> hasWordTiming(String recitationId) async => answers.isNotEmpty;

  @override
  Future<Result<List<WordSegment>>> segments(
    String recitationId,
    QuranAddress address,
  ) async {
    asked.add((recitationId, address));
    final answer = answers[address] ?? const Ok([]);
    if (delay case final delay?) await Future<void>.delayed(delay);
    return answer;
  }

  void change() => notifyListeners();
}

SpokenRange _range(QuranAddress ayah, int first, int last) =>
    SpokenRange(ayah: ayah, firstWord: first, lastWord: last);

void main() {
  late FakePlayerRepository player;
  late _Timing timing;
  final ayah = _ayah(2, 1);

  setUp(() {
    player = FakePlayerRepository();
    timing = _Timing()..answers = {ayah: Ok(_timed)};
  });

  /// Runs [body] in fake time over a repository made for it.
  void run(void Function(FakeAsync async, SpokenRangeRepository spoken) body) {
    fakeAsync((async) {
      final spoken = PlayerSpokenRangeRepository(
        player: player,
        timing: timing,
        elapsed: () => async.elapsed,
      );
      body(async, spoken);
      spoken.dispose();
      async.flushTimers();
      player.dispose();
      timing.dispose();
    });
  }

  void play(
    PlaybackSegment segment, {
    int atMs = 0,
    bool playing = true,
    PlaybackSpeed speed = PlaybackSpeed.normal,
  }) => player.state = PlayerState(
    plan: _plan,
    segment: segment,
    segmentIndex: 0,
    ayah: segment.address,
    position: Duration(milliseconds: atMs),
    playing: playing,
    speed: speed,
  );

  test('nothing is spoken while the player holds nothing', () {
    run((async, spoken) {
      async.flushMicrotasks();
      expect(spoken.value, isNull);
      expect(timing.asked, isEmpty);
    });
  });

  test('the segment at the position is spoken, once its timing is read', () {
    run((async, spoken) {
      play(_segment(ayah), atMs: 600);
      expect(spoken.value, isNull);
      async.flushMicrotasks();
      expect(spoken.value, _range(ayah, 2, 3));
      expect(timing.asked, [(_recitationId, ayah)]);
    });
  });

  test('moves at each boundary between reports, and is none between '
      'segments and after the last', () {
    run((async, spoken) {
      final heard = <SpokenRange?>[];
      spoken.addListener(() => heard.add(spoken.value));
      play(_segment(ayah));
      async.flushMicrotasks();

      async.elapse(const Duration(milliseconds: 499));
      expect(spoken.value, _range(ayah, 1, 1));
      async.elapse(const Duration(milliseconds: 1));
      expect(spoken.value, _range(ayah, 2, 3));
      async.elapse(const Duration(milliseconds: 900));
      expect(spoken.value, isNull);
      async.elapse(const Duration(milliseconds: 200));
      expect(spoken.value, _range(ayah, 5, 5));
      async.elapse(const Duration(milliseconds: 400));
      expect(spoken.value, isNull);
      expect(heard, [
        _range(ayah, 1, 1),
        _range(ayah, 2, 3),
        null,
        _range(ayah, 5, 5),
        null,
      ]);
    });
  });

  for (final (speed, ms) in [
    (PlaybackSpeed.all.first, 1000),
    (PlaybackSpeed.all.last, 250),
  ]) {
    test('reaches the next word after $ms ms at ${speed.factor}x (SY-04)', () {
      run((async, spoken) {
        play(_segment(ayah), speed: speed);
        async.flushMicrotasks();
        async.elapse(Duration(milliseconds: ms - 1));
        expect(spoken.value, _range(ayah, 1, 1));
        async.elapse(const Duration(milliseconds: 1));
        expect(spoken.value, _range(ayah, 2, 3));
      });
    });
  }

  test('a report places it again: a seek, and a change of speed', () {
    run((async, spoken) {
      play(_segment(ayah));
      async.flushMicrotasks();
      play(_segment(ayah), atMs: 1700);
      expect(spoken.value, _range(ayah, 5, 5));

      play(_segment(ayah), atMs: 100, speed: PlaybackSpeed.all.last);
      expect(spoken.value, _range(ayah, 1, 1));
      async.elapse(const Duration(milliseconds: 200));
      expect(spoken.value, _range(ayah, 2, 3));
    });
  });

  test('a notice that moves nothing does not take it back from a boundary '
      'the timer reached', () {
    run((async, spoken) {
      play(_segment(ayah), atMs: 400);
      async.flushMicrotasks();
      async.elapse(const Duration(milliseconds: 150));
      expect(spoken.value, _range(ayah, 2, 3));

      player.state = player.state.copyWith(queue: [_plan]);
      expect(spoken.value, _range(ayah, 2, 3));
    });
  });

  test('a change of speed after the timer moved the range goes on from '
      'where the timer took it, by the time played since', () {
    run((async, spoken) {
      play(_segment(ayah), atMs: 400);
      async.flushMicrotasks();
      async.elapse(const Duration(milliseconds: 150));
      expect(spoken.value, _range(ayah, 2, 3));

      // At 550 ms, 850 ms before the next boundary: 425 ms at double speed.
      player.state = player.state.copyWith(speed: PlaybackSpeed.all.last);
      expect(spoken.value, _range(ayah, 2, 3));
      async.elapse(const Duration(milliseconds: 424));
      expect(spoken.value, _range(ayah, 2, 3));
      async.elapse(const Duration(milliseconds: 1));
      expect(spoken.value, isNull);
    });
  });

  test('buffering after the timer moved the range holds it where the '
      'player was, and the range goes on from there', () {
    run((async, spoken) {
      play(_segment(ayah), atMs: 400);
      async.flushMicrotasks();
      async.elapse(const Duration(milliseconds: 150));

      // At 550 ms, 850 ms before the next boundary.
      player.state = player.state.copyWith(buffering: true);
      async.elapse(const Duration(seconds: 5));
      player.state = player.state.copyWith(buffering: false);
      async.elapse(const Duration(milliseconds: 849));
      expect(spoken.value, _range(ayah, 2, 3));
      async.elapse(const Duration(milliseconds: 1));
      expect(spoken.value, isNull);
    });
  });

  test('a repeated ayah is followed again from its start, after a silence '
      'or straight on', () {
    run((async, spoken) {
      for (final silence in [false, true]) {
        play(_segment(ayah), atMs: 1700);
        async.flushMicrotasks();
        expect(spoken.value, _range(ayah, 5, 5));
        if (silence) {
          player.state = player.state.copyWith(inSilence: true);
          expect(spoken.value, isNull);
        }
        player.state = PlayerState(
          plan: _plan,
          segment: PlaybackSegment(
            kind: SegmentKind.ayah,
            address: ayah,
            source: AyahFile(ayah),
            repeat: 2,
          ),
          segmentIndex: 1,
          ayah: ayah,
          playing: true,
        );
        async.flushMicrotasks();
        expect(spoken.value, _range(ayah, 1, 1), reason: 'silence $silence');
        async.elapse(const Duration(milliseconds: 500));
        expect(spoken.value, _range(ayah, 2, 3), reason: 'silence $silence');
      }
    });
  });

  test('a pause holds the range and stops the timer; buffering too', () {
    run((async, spoken) {
      play(_segment(ayah), atMs: 400, playing: false);
      async.flushMicrotasks();
      async.elapse(const Duration(seconds: 5));
      expect(spoken.value, _range(ayah, 1, 1));

      player.state = player.state.copyWith(playing: true, buffering: true);
      async.elapse(const Duration(seconds: 5));
      expect(spoken.value, _range(ayah, 1, 1));

      player.state = player.state.copyWith(buffering: false);
      async.elapse(const Duration(milliseconds: 100));
      expect(spoken.value, _range(ayah, 2, 3));
    });
  });

  test('nothing is spoken once playback stops', () {
    run((async, spoken) {
      play(_segment(ayah), atMs: 600);
      async.flushMicrotasks();
      player.state = player.state.copyWith(
        playing: false,
        stopReason: () => StopReason.user,
      );
      expect(spoken.value, isNull);
      async.elapse(const Duration(seconds: 5));
      expect(spoken.value, isNull);
    });
  });

  for (final (name, segment) in [
    (
      'a basmala',
      _segment(ayah, kind: SegmentKind.basmala, source: const BasmalaFile()),
    ),
    (
      'a whole surah file',
      _segment(ayah, kind: SegmentKind.surah, source: const SurahFile(2)),
    ),
  ]) {
    test('nothing is spoken in $name, whose times are not the ayah\'s', () {
      run((async, spoken) {
        play(segment, atMs: 600);
        async.flushMicrotasks();
        expect(spoken.value, isNull);
        expect(timing.asked, isEmpty);
      });
    });
  }

  test('nothing is spoken in the silence after an ayah', () {
    run((async, spoken) {
      play(_segment(ayah), atMs: 600);
      async.flushMicrotasks();
      player.state = player.state.copyWith(inSilence: true);
      expect(spoken.value, isNull);
    });
  });

  test('nothing is spoken without word timing for the ayah: none in the '
      'pack, or none for the recitation, or a pack that failed', () {
    run((async, spoken) {
      final other = _ayah(2, 2);
      final failed = _ayah(2, 3);
      timing.answers[failed] = const Failure(PackDisabled('synthetic-timing'));
      for (final address in [other, failed]) {
        play(_segment(address), atMs: 600);
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 1));
        expect(spoken.value, isNull, reason: '$address');
      }
    });
  });

  test('the next ayah is read anew, and a late answer for the one before '
      'is dropped', () {
    run((async, spoken) {
      final next = _ayah(2, 2);
      timing.answers[next] = Ok([_words(4, 4, 0, 300)]);
      play(_segment(ayah), atMs: 600);
      play(_segment(next));
      async.flushMicrotasks();

      expect(spoken.value, _range(next, 4, 4));
      expect(timing.asked, [(_recitationId, ayah), (_recitationId, next)]);
    });
  });

  test('a change of the packs reads the timing again, keeping the range '
      'until it is read', () {
    run((async, spoken) {
      play(_segment(ayah), atMs: 600, playing: false);
      async.flushMicrotasks();
      timing.answers[ayah] = Ok([_words(7, 8, 0, 1000)]);

      timing.change();
      expect(spoken.value, _range(ayah, 2, 3));
      async.flushMicrotasks();
      expect(spoken.value, _range(ayah, 7, 8));
    });
  });

  test('a slow first read while playing places the range where the player '
      'is when it is read, not where it was asked for (SY-02)', () {
    run((async, spoken) {
      timing.delay = const Duration(milliseconds: 600);
      play(_segment(ayah));
      async.elapse(const Duration(milliseconds: 600));
      expect(spoken.value, _range(ayah, 2, 3));
      async.elapse(const Duration(milliseconds: 799));
      expect(spoken.value, _range(ayah, 2, 3));
      async.elapse(const Duration(milliseconds: 1));
      expect(spoken.value, isNull);
    });
  });

  test('a slow read after a change of the packs while playing places the '
      'range where the player is when it is read', () {
    run((async, spoken) {
      play(_segment(ayah));
      async.flushMicrotasks();
      async.elapse(const Duration(milliseconds: 300));
      timing
        ..answers[ayah] = Ok([_words(7, 7, 0, 400), _words(8, 8, 400, 2000)])
        ..delay = const Duration(milliseconds: 150);

      timing.change();
      async.elapse(const Duration(milliseconds: 150));
      expect(spoken.value, _range(ayah, 8, 8));
    });
  });

  test('the timer is cancelled with the repository', () {
    fakeAsync((async) {
      final spoken = PlayerSpokenRangeRepository(
        player: player,
        timing: timing,
      );
      play(_segment(ayah));
      async.flushMicrotasks();
      spoken.dispose();
      expect(async.pendingTimers, isEmpty);
      player.dispose();
      timing.dispose();
    });
  });
}
