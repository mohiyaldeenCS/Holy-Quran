import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/data/repositories/spoken_range_repository.dart';
import 'package:holyquran/data/repositories/word_timing_repository.dart';
import 'package:holyquran/data/services/audio_engine_service.dart';
import 'package:holyquran/domain/models/edition_map.dart';
import 'package:holyquran/domain/models/listening_position.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/playback_plan.dart';
import 'package:holyquran/domain/models/playback_plan_builder.dart';
import 'package:holyquran/domain/models/playback_range.dart';
import 'package:holyquran/domain/models/playback_rules.dart';
import 'package:holyquran/domain/models/playback_segment.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/quran_range.dart';
import 'package:holyquran/domain/models/recitation.dart';
import 'package:holyquran/domain/models/repeat_mode.dart';
import 'package:holyquran/domain/models/sleep_timer.dart';
import 'package:holyquran/domain/models/spoken_range.dart';
import 'package:holyquran/domain/models/stop_after.dart';
import 'package:holyquran/domain/models/word_clip.dart';
import 'package:holyquran/domain/models/word_clip_state.dart';
import 'package:holyquran/domain/models/word_segment.dart';
import 'package:holyquran/domain/use_cases/record_listening_position.dart';
import 'package:holyquran/utils/result.dart';

QuranAddress _a(String source) => QuranAddress.parse('x:$source');

/// A synthetic edition of three surahs of 3, 5 and 2 ayat; page 2 runs
/// from 1:3 to 2:2.
final _builder = PlaybackPlanBuilder(
  edition: EditionMap(
    edition: 'synthetic',
    starts: {
      Division.page: [_a('1:1'), _a('1:3'), _a('2:3'), _a('3:1')],
      Division.juz: [_a('1:1')],
      Division.hizb: [_a('1:1'), _a('2:3')],
    },
    sajdas: const {},
  ),
  ayahCounts: const [3, 5, 2],
  basmalaSurahs: const {2, 3},
);

Recitation _recitation(RecitationUnit unit, {String reciter = 'Reciter A'}) =>
    Recitation(
      id: 'synthetic-${unit.name}-$reciter',
      reciter: reciter,
      riwaya: 'x',
      style: 'Style A',
      unit: unit,
      hasWordTiming: false,
      rightsComplete: true,
      hasBasmalaFile: true,
    );

/// Ten seconds per ayah, from the start of each surah file.
final class _Timings implements AyahTimings {
  @override
  SurahClip clipOf(QuranAddress ayah) => SurahClip(
    ayah.surah,
    Duration(seconds: 10 * ayah.ayah),
    Duration(seconds: 10 * ayah.ayah + 10),
  );

  @override
  SurahClip? basmalaOf(int surah) =>
      SurahClip(surah, Duration.zero, const Duration(seconds: 10));
}

PlaybackPlan _plan(
  PlaybackRange range, {
  RecitationUnit unit = RecitationUnit.ayah,
  RepeatMode repeat = RepeatMode.once,
  Duration silence = Duration.zero,
  bool continueToNextSurah = false,
  AyahTimings? timings,
  String reciter = 'Reciter A',
}) => switch (_builder.build(
  _recitation(unit, reciter: reciter),
  range,
  repeat: repeat,
  silence: silence,
  continueToNextSurah: continueToNextSurah,
  timings: timings,
)) {
  PlanReady(:final plan) => plan,
  PlanRefused(:final reason) => fail('refused: $reason'),
};

AyahSpan _span(String start, String end) =>
    AyahSpan(QuranRange(_a(start), _a(end)));

String _file(PlaybackSource source) => switch (source) {
  AyahFile(:final ayah) => '${ayah.surah}-${ayah.ayah}',
  SurahFile(:final surah) || SurahClip(:final surah) => 's$surah',
  BasmalaFile() => 'basmala',
  IstiadhaFile() => 'istiadha',
};

String _brief(EngineTrack track) => switch ((track.start, track.end)) {
  (final start?, final end?) =>
    '${track.uri.pathSegments.last} ${start.inSeconds}-${end.inSeconds}',
  _ => track.uri.pathSegments.last,
};

final class _ActivationFailed implements Exception {
  const _ActivationFailed();
}

/// Plays what it is told at once; [finish] ends the current track and moves
/// into the next one, as a gapless playlist does.
final class _FakeEngine implements AudioEngineService {
  final _controller = StreamController<EngineEvent>.broadcast();
  final List<String> log = [];

  /// Every track the listener heard, in order.
  final List<String> heard = [];
  final List<double> volumes = [];
  final List<MediaInfo> infos = [];

  EngineTrack? current;
  EngineTrack? next;
  bool playing = false;
  double speed = 1;
  bool _held = false;

  @override
  Stream<EngineEvent> get events => _controller.stream;

  void emit(EngineEvent event) => _controller.add(event);

  void finish() {
    final ended = current!;
    current = next;
    next = null;
    if (current case final track?) {
      heard.add(_brief(track));
    } else {
      playing = false;
    }
    emit(TrackEnded(ended.id));
  }

  /// Thrown by [activate] while set.
  Exception? activation;

  @override
  Future<void> activate() async {
    if (activation case final error?) throw error;
    log.add('activate');
  }

  @override
  Future<void> play(
    EngineTrack track, {
    EngineTrack? next,
    Duration from = Duration.zero,
  }) async {
    current = track;
    this.next = next;
    playing = true;
    _held = false;
    heard.add(_brief(track));
    log.add('play ${_brief(track)} from ${from.inSeconds}');
  }

  @override
  Future<void> load(EngineTrack track) async {
    current = track;
    next = null;
    playing = false;
    _held = true;
    log.add('load ${_brief(track)}');
  }

  @override
  Future<void> setNext(EngineTrack? next) async {
    this.next = next;
    log.add('next ${next == null ? '-' : _brief(next)}');
  }

  @override
  Future<void> pause() async {
    playing = false;
    log.add('pause');
  }

  @override
  Future<void> resume() async {
    if (_held) heard.add(_brief(current!));
    _held = false;
    playing = true;
    log.add('resume');
  }

  @override
  Future<void> setSessionPlaying(bool playing) async =>
      log.add('session ${playing ? 'playing' : 'paused'}');

  @override
  Future<void> stop() async {
    current = null;
    next = null;
    playing = false;
    _held = false;
    log.add('stop');
  }

  @override
  Future<void> setVolume(double volume) async => volumes.add(volume);

  /// The track each seek was given for, in order.
  final List<int> seekTracks = [];

  @override
  Future<void> seek(Duration position, {required int track}) async {
    seekTracks.add(track);
    log.add('seek ${position.inSeconds}');
  }

  /// While set, [setSpeed] waits for it, and every command after it waits
  /// too.
  Completer<void>? speedGate;

  @override
  Future<void> setSpeed(double factor) async {
    await speedGate?.future;
    speed = factor;
  }

  @override
  Future<void> setMediaInfo(MediaInfo info) async => infos.add(info);

  /// Every clip the engine was given, in order, and the one playing.
  final List<EngineTrack> clips = [];
  EngineTrack? clip;

  @override
  Future<void> playClip(EngineTrack clip) async {
    this.clip = clip;
    clips.add(clip);
    log.add('clip ${_brief(clip)}');
  }

  @override
  Future<void> stopClip() async {
    clip = null;
    log.add('stopClip');
  }

  @override
  Future<void> dispose() => _controller.close();
}

LocatedAudio _streamed(PlaybackSource source) =>
    (uri: Uri.parse('https://audio.test/${_file(source)}'), streamed: true);

final class _Harness {
  _Harness(
    this.async, {
    this._missing = const {},
    RecitationFileLocator? locate,
  }) {
    repository = EnginePlayerRepository(
      engine: engine,
      locate:
          locate ??
          (recitation, source) async =>
              _missing.contains(_file(source)) ? null : _streamed(source),
      surahName: (surah) async => PackText.fromPack('synthetic name $surah'),
      now: () => DateTime.utc(2026).add(async.elapsed),
    )..addListener(_record);
  }

  final FakeAsync async;
  final Set<String> _missing;
  final engine = _FakeEngine();
  late final EnginePlayerRepository repository;

  /// Each segment the repository started.
  final List<PlaybackSegment> started = [];

  PlayerState get state => repository.state;

  void _record() {
    final segment = state.segment;
    if (segment != null && !identical(segment, started.lastOrNull)) {
      started.add(segment);
    }
  }

  void settle() => async.flushMicrotasks();

  void run(Future<void> Function(EnginePlayerRepository) action) {
    unawaited(action(repository));
    settle();
  }

  /// Plays every track to its end, waiting out silences, until playback
  /// stops.
  void playToEnd({int limit = 200}) {
    for (var step = 0; step < limit; step++) {
      settle();
      if (state.inSilence) {
        async.elapse(_builderMaxSilence);
        continue;
      }
      if (engine.current == null || !engine.playing) return;
      engine.finish();
    }
    fail('playback did not stop');
  }
}

const _builderMaxSilence = PlaybackPlanBuilder.maxSilence;

void main() {
  test('an ayah range plays in order, each ayah chained without a gap', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.run((p) => p.play(_plan(_span('1:1', '1:3'))));
      expect(h.state.ayah, _a('1:1'));
      expect(h.state.playing, isTrue);
      h.playToEnd();
      expect(h.engine.heard, ['1-1', '1-2', '1-3']);
      expect(h.engine.log.where((line) => line.startsWith('play')), [
        'play 1-1 from 0',
      ]);
      expect(h.state.stopReason, StopReason.endOfPlan);
      expect(h.state.playing, isFalse);
      expect(h.state.ayah, _a('1:3'));
      expect(h.engine.log.first, 'activate');
    });
  });

  test('a repeat count of n plays exactly n times and counts each', () {
    fakeAsync((async) {
      for (final count in [1, 2, 3, 7]) {
        final h = _Harness(async);
        final repeats = <int?>[];
        h.repository.addListener(() {
          if (repeats.lastOrNull != h.state.repeat) repeats.add(h.state.repeat);
        });
        h.run(
          (p) => p.play(
            _plan(
              SingleAyah(_a('1:2')),
              repeat: RepeatMode(RepeatUnit.ayah, count),
            ),
          ),
        );
        h.playToEnd();
        expect(h.engine.heard, List.filled(count, '1-2'), reason: '$count');
        expect(repeats, [for (var i = 1; i <= count; i++) i]);
      }
    });
  });

  test('stop-after ayah stops at the end of the ayah, with nothing queued '
      'behind it', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.run((p) => p.play(_plan(_span('1:1', '1:3'))));
      expect(h.engine.next, isNotNull);
      h.run((p) => p.setStopAfter(StopAfter.ayah));
      expect(h.engine.next, isNull);
      expect(h.repository.stopAfter, StopAfter.ayah);
      h.playToEnd();
      expect(h.engine.heard, ['1-1']);
      expect(h.state.stopReason, StopReason.stopAfter);
    });
  });

  test('stop-after page stops at the last ayah of the page', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.run((p) => p.play(_plan(_span('1:3', '2:4'))));
      h.run((p) => p.setStopAfter(StopAfter.page));
      h.playToEnd();
      expect(h.engine.heard, ['1-3', 'basmala', '2-1', '2-2']);
      expect(h.state.stopReason, StopReason.stopAfter);
    });
  });

  test('the sleep timer comes before stop-after and repeat', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.run(
        (p) => p.play(
          _plan(_span('1:1', '1:3'), repeat: RepeatMode(RepeatUnit.ayah, 3)),
        ),
      );
      h.run((p) => p.setStopAfter(StopAfter.surah));
      h.run((p) => p.setSleepTimer(const SleepAtEndOfAyah()));
      h.playToEnd();
      expect(h.engine.heard, ['1-1']);
      expect(h.state.stopReason, StopReason.sleepTimer);
      expect(h.repository.sleepTimer, isNull);
    });
  });

  test('a sleep timer in minutes fades out mid-ayah, then stops', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.run((p) => p.play(_plan(WholeSurah(2))));
      h.run((p) => p.setSleepTimer(SleepAfter(5)));
      expect(h.repository.sleepRemaining, const Duration(minutes: 5));
      async.elapse(const Duration(minutes: 5));
      expect(h.state.stopReason, StopReason.sleepTimer);
      expect(h.engine.log.last, isNot('stop'));
      async.elapse(EnginePlayerRepository.sleepFade);
      expect(h.engine.log.last, 'stop');
      final [...fade, restored] = h.engine.volumes;
      expect(fade, hasLength(greaterThan(1)));
      for (var i = 1; i < fade.length; i++) {
        expect(fade[i], lessThan(fade[i - 1]));
      }
      expect(fade.first, lessThan(1));
      expect(restored, 1);
      expect(h.engine.heard, ['basmala']);
    });
  });

  test('the fade lets no further ayah start', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.run((p) => p.play(_plan(_span('1:1', '1:3'))));
      h.run((p) => p.setSleepTimer(SleepAfter(5)));
      async.elapse(const Duration(minutes: 5, seconds: 1));
      expect(h.engine.next, isNull);
      h.engine.finish();
      async.elapse(EnginePlayerRepository.sleepFade);
      expect(h.engine.heard, ['1-1']);
      expect(h.engine.log.last, 'stop');
    });
  });

  test('playing again during the fade cancels it at full volume', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.run((p) => p.play(_plan(WholeSurah(2))));
      h.run((p) => p.setSleepTimer(SleepAfter(5)));
      async.elapse(const Duration(minutes: 5, seconds: 2));
      h.run((p) => p.play(_plan(WholeSurah(3))));
      expect(h.engine.volumes.last, 1);
      final played = h.engine.log.length;
      async.elapse(EnginePlayerRepository.sleepFade * 2);
      expect(h.engine.log.sublist(played), isNot(contains('stop')));
      expect(h.state.playing, isTrue);
    });
  });

  test('a surah continues into the next ones, announcing each surah', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.run((p) => p.play(_plan(WholeSurah(2), continueToNextSurah: true)));
      h.playToEnd();
      expect(h.engine.heard, [
        'basmala', '2-1', '2-2', '2-3', '2-4', '2-5', //
        'basmala', '3-1', '3-2',
      ]);
      expect(h.engine.infos, [
        const MediaInfo(
          surahName: PackText.fromPack('synthetic name 2'),
          reciter: 'Reciter A',
        ),
        const MediaInfo(
          surahName: PackText.fromPack('synthetic name 3'),
          reciter: 'Reciter A',
        ),
      ]);
    });
  });

  test('ayat of a surah file play as chained clips of the one file', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.run(
        (p) => p.play(
          _plan(
            _span('2:2', '2:4'),
            unit: RecitationUnit.surah,
            timings: _Timings(),
          ),
        ),
      );
      h.playToEnd();
      expect(h.engine.heard, ['s2 20-30', 's2 30-40', 's2 40-50']);
      expect(
        h.engine.log.where((line) => line.startsWith('play')),
        hasLength(1),
      );
    });
  });

  test(
    'a silence holds the next ayah loaded, and a pause holds the silence',
    () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run(
          (p) => p.play(
            _plan(_span('1:1', '1:2'), silence: const Duration(seconds: 4)),
          ),
        );
        expect(h.engine.next, isNull);
        h.engine.finish();
        h.settle();
        expect(h.state.inSilence, isTrue);
        expect(h.engine.log.last, 'load 1-2');
        async.elapse(const Duration(seconds: 1));
        h.run((p) => p.pause());
        expect(h.engine.log.last, 'session paused');
        async.elapse(const Duration(seconds: 30));
        expect(h.state.inSilence, isTrue);
        h.run((p) => p.resume());
        expect(h.engine.log.last, 'session playing');
        async.elapse(const Duration(seconds: 2));
        expect(h.state.inSilence, isTrue);
        async.elapse(const Duration(seconds: 1));
        expect(h.state.inSilence, isFalse);
        expect(h.state.ayah, _a('1:2'));
        expect(h.engine.heard, ['1-1', '1-2']);
        expect(
          h.engine.log.where((line) => line.startsWith('play')),
          hasLength(1),
        );
      });
    },
  );

  group('the queue', () {
    test('adds, reorders and removes plans', () {
      fakeAsync((async) {
        final h = _Harness(async);
        final one = _plan(WholeSurah(1));
        final two = _plan(WholeSurah(2));
        final three = _plan(WholeSurah(3));
        h.repository
          ..enqueue(one)
          ..enqueue(two)
          ..enqueue(three);
        expect(h.state.queue, [one, two, three]);
        h.repository.moveInQueue(2, 0);
        expect(h.state.queue, [three, one, two]);
        h.repository.moveInQueue(0, 2);
        expect(h.state.queue, [one, two, three]);
        h.repository.removeFromQueue(1);
        expect(h.state.queue, [one, three]);
        expect(() => h.repository.moveInQueue(0, 2), throwsRangeError);
        expect(() => h.state.queue.add(two), throwsUnsupportedError);
      });
    });

    test('plays the next queued plan when a plan ends', () {
      fakeAsync((async) {
        final h = _Harness(async);
        final next = _plan(SingleAyah(_a('3:2')));
        h.repository.enqueue(next);
        h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
        h.playToEnd();
        expect(h.engine.heard, ['1-1', '3-2']);
        expect(h.state.plan, same(next));
        expect(h.state.queue, isEmpty);
        expect(
          h.engine.log.where((line) => line == 'stop'),
          hasLength(1),
          reason: 'only at the end of the last plan',
        );
      });
    });

    test('is handed over in three states the reader follows (SY-05, D-267): '
        'the stop with the queue full, the queue taken with the plan left '
        'held, then the next plan', () {
      fakeAsync((async) {
        final h = _Harness(async);
        final first = _plan(SingleAyah(_a('1:1')));
        final next = _plan(SingleAyah(_a('3:2')));
        h.repository.enqueue(next);
        h.run((p) => p.play(first));
        final seen = <(bool, bool, int, bool)>[];
        h.repository.addListener(() {
          final state = h.state;
          seen.add((
            state.stopReason == StopReason.endOfPlan,
            identical(state.plan, first),
            state.queue.length,
            identical(state.plan, next),
          ));
        });

        h.playToEnd();

        expect(seen.take(3), [
          (true, true, 1, false),
          (true, true, 0, false),
          (false, false, 0, true),
        ]);
      });
    });

    test('is kept when the user or stop-after stops playback', () {
      fakeAsync((async) {
        final h = _Harness(async);
        final next = _plan(SingleAyah(_a('3:2')));
        h.repository.enqueue(next);
        h.run((p) => p.play(_plan(_span('1:1', '1:3'))));
        h.run((p) => p.stop());
        expect(h.state.stopReason, StopReason.user);
        expect(h.state.queue, [next]);
        expect(h.engine.heard, ['1-1']);
      });
    });
  });

  test('a lost connection keeps the position and resumes from it', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.run((p) => p.play(_plan(_span('2:1', '2:3'))));
      h.engine.finish();
      h.settle();
      h.engine.emit(const PositionChanged(Duration(seconds: 7)));
      h.settle();
      h.engine.emit(const EngineFailed(EngineFailure.connection));
      h.settle();
      expect(h.state.error, PlayerError.connectionFailed);
      expect(h.state.playing, isFalse);
      expect(h.state.position, const Duration(seconds: 7));
      expect(h.state.ayah, _a('2:1'));
      h.engine.emit(const PositionChanged(Duration.zero));
      h.settle();
      expect(h.state.position, const Duration(seconds: 7));
      h.run((p) => p.resume());
      expect(h.state.error, isNull);
      expect(h.state.playing, isTrue);
      expect(
        h.engine.log.where((line) => line.startsWith('play')).last,
        'play 2-1 from 7',
      );
      expect(h.engine.next, isNotNull);
    });
  });

  test('a lost connection during a silence lets the silence end, and the '
      'next ayah is fetched again', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.run(
        (p) => p.play(
          _plan(_span('1:1', '1:2'), silence: const Duration(seconds: 2)),
        ),
      );
      h.engine.finish();
      h.settle();
      expect(h.engine.log.last, 'load 1-2');
      h.engine.emit(const EngineFailed(EngineFailure.connection));
      h.settle();
      expect(h.state.error, isNull);
      async.elapse(const Duration(seconds: 2));
      expect(h.state.ayah, _a('1:2'));
      expect(h.engine.log.last, 'play 1-2 from 0');
    });
  });

  test('another recitation of the same surah renews the media metadata', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.run((p) => p.play(_plan(SingleAyah(_a('2:1')))));
      h.run((p) => p.play(_plan(SingleAyah(_a('2:2')), reciter: 'Reciter B')));
      expect(h.engine.infos.map((info) => info.reciter), [
        'Reciter A',
        'Reciter B',
      ]);
    });
  });

  group('a pause while the end of an ayah is on its way', () {
    test('holds the next ayah, and resuming plays it with the one after '
        'queued', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run((p) => p.play(_plan(_span('1:1', '1:3'))));
        h.engine.log.clear();

        h.engine.finish();
        h.run((p) => p.pause());

        expect(h.state.ayah, _a('1:2'));
        expect(h.state.playing, isFalse);
        expect(h.engine.playing, isFalse);
        expect(h.engine.log, ['pause', 'next 1-3']);

        h.run((p) => p.resume());

        expect(h.state.playing, isTrue);
        expect(h.engine.playing, isTrue);
        expect(h.engine.log.last, 'resume');
        expect(_brief(h.engine.next!), '1-3');
      });
    });

    test('loads the next ayah held when it was not queued', () {
      fakeAsync((async) {
        final missing = {'1-2'};
        final h = _Harness(async, missing: missing);
        h.run((p) => p.play(_plan(_span('1:1', '1:3'))));
        expect(h.engine.next, isNull);
        missing.clear();
        h.engine.log.clear();

        h.engine.finish();
        h.run((p) => p.pause());

        expect(h.state.ayah, _a('1:2'));
        expect(h.state.playing, isFalse);
        expect(h.engine.log, ['pause', 'load 1-2', 'next 1-3']);

        h.run((p) => p.resume());

        expect(h.state.playing, isTrue);
        expect(h.engine.heard, ['1-1', '1-2']);
        expect(_brief(h.engine.next!), '1-3');
      });
    });

    test('holds the silence that follows it', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run(
          (p) => p.play(
            _plan(_span('1:1', '1:2'), silence: const Duration(seconds: 4)),
          ),
        );

        h.engine.finish();
        h.run((p) => p.pause());
        async.elapse(const Duration(seconds: 30));

        expect(h.state.inSilence, isTrue);
        expect(h.state.playing, isFalse);
        expect(h.engine.log, contains('session paused'));

        h.run((p) => p.resume());
        async.elapse(const Duration(seconds: 4));

        expect(h.state.inSilence, isFalse);
        expect(h.state.ayah, _a('1:2'));
        expect(h.engine.heard, ['1-1', '1-2']);
      });
    });
  });

  group('a pause while the end of a plan is on its way', () {
    test('loads the next queued plan held, and resuming plays it', () {
      fakeAsync((async) {
        final h = _Harness(async);
        final next = _plan(WholeSurah(2));
        h.repository.enqueue(next);
        h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
        h.engine.log.clear();

        h.engine.finish();
        h.run((p) => p.pause());

        expect(h.state.plan, same(next));
        expect(h.state.playing, isFalse);
        expect(h.engine.playing, isFalse);
        expect(h.engine.log.take(2), ['pause', 'load basmala']);
        expect(h.engine.heard, ['1-1']);

        h.run((p) => p.resume());

        expect(h.state.playing, isTrue);
        expect(h.engine.heard, ['1-1', 'basmala']);
      });
    });
  });

  test('a pause just before a silence ends holds the next ayah', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.run(
        (p) => p.play(
          _plan(_span('1:1', '1:2'), silence: const Duration(seconds: 4)),
        ),
      );
      h.engine.finish();
      h.settle();
      expect(h.engine.log.last, 'load 1-2');
      final gate = h.engine.speedGate = Completer<void>();
      unawaited(h.repository.setSpeed(PlaybackSpeed.normal.faster));
      unawaited(h.repository.pause());

      async.elapse(const Duration(seconds: 4));
      gate.complete();
      h.settle();

      expect(h.state.playing, isFalse);
      expect(h.engine.playing, isFalse);
      expect(h.engine.log.last, 'session paused');
      expect(h.engine.heard, ['1-1']);

      h.run((p) => p.resume());

      expect(h.state.ayah, _a('1:2'));
      expect(h.state.playing, isTrue);
      expect(h.engine.heard, ['1-1', '1-2']);
    });
  });

  test('a failed activation is reported, and resuming retries it', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.engine.activation = const _ActivationFailed();
      h.run((p) => p.play(_plan(_span('1:1', '1:3'))));
      expect(h.state.error, PlayerError.playbackFailed);
      expect(h.state.playing, isFalse);
      h.run((p) => p.resume());
      h.run((p) => p.pause());
      expect(h.engine.log, isEmpty);
      h.engine.activation = null;
      h.run((p) => p.resume());
      expect(h.state.error, isNull);
      expect(h.engine.heard, ['1-1']);
    });
  });

  test('a file that fails to play is reported, and stops the engine', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.run((p) => p.play(_plan(_span('1:1', '1:3'))));
      h.engine.emit(const EngineFailed(EngineFailure.playback));
      h.settle();
      expect(h.state.error, PlayerError.playbackFailed);
      expect(h.state.playing, isFalse);
      expect(h.engine.log.last, 'stop');
    });
  });

  test('a recitation file that cannot be found is reported', () {
    fakeAsync((async) {
      final h = _Harness(async, missing: {'1-2'});
      h.run((p) => p.play(_plan(_span('1:1', '1:3'))));
      expect(h.engine.next, isNull);
      h.engine.finish();
      h.settle();
      expect(h.state.error, PlayerError.fileMissing);
      expect(h.state.playing, isFalse);
    });
  });

  group('while the pack of the file installs (D-224)', () {
    test('the player shows itself buffering, then plays', () {
      fakeAsync((async) {
        final installed = Completer<void>();
        final h = _Harness(
          async,
          locate: (recitation, source) async {
            await installed.future;
            return _streamed(source);
          },
        );
        h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
        expect(h.state.buffering, isTrue);
        expect(h.state.playing, isTrue);
        expect(h.engine.heard, isEmpty);

        installed.complete();
        h.settle();
        expect(h.state.buffering, isFalse);
        expect(h.engine.heard, ['1-1']);
      });
    });

    test('stop ends the wait at once, and nothing plays after', () {
      fakeAsync((async) {
        final installed = Completer<void>();
        final h = _Harness(
          async,
          locate: (recitation, source) async {
            await installed.future;
            return _streamed(source);
          },
        );
        h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
        var stopped = false;
        h.run((p) => p.stop().then((_) => stopped = true));
        expect(stopped, isTrue);
        expect(h.state.stopReason, StopReason.user);
        expect(h.state.playing, isFalse);
        expect(h.state.buffering, isFalse);

        installed.complete();
        h.settle();
        expect(h.engine.heard, isEmpty);
      });
    });

    test('dispose ends the wait, and nothing follows it', () {
      fakeAsync((async) {
        final installed = Completer<void>();
        final h = _Harness(
          async,
          locate: (recitation, source) async {
            await installed.future;
            return _streamed(source);
          },
        );
        var ended = false;
        Object? error;
        unawaited(
          h.repository
              .play(_plan(SingleAyah(_a('1:1'))))
              .then((_) => ended = true, onError: (Object e) => error = e),
        );
        h.settle();
        expect(h.state.buffering, isTrue);
        final logged = [...h.engine.log];

        h.repository.dispose();
        h.settle();
        expect(ended, isTrue);

        installed.complete();
        h.settle();
        expect(error, isNull);
        expect(h.engine.log, logged);
        expect(h.engine.heard, isEmpty);
      });
    });

    test('pause ends the wait, and resume looks for the file again', () {
      fakeAsync((async) {
        final installed = Completer<void>();
        final h = _Harness(
          async,
          locate: (recitation, source) async {
            await installed.future;
            return _streamed(source);
          },
        );
        h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
        h.run((p) => p.pause());
        expect(h.state.playing, isFalse);
        expect(h.state.buffering, isFalse);
        expect(h.state.error, isNull);

        installed.complete();
        h.run((p) => p.resume());
        expect(h.state.playing, isTrue);
        expect(h.engine.heard, ['1-1']);
      });
    });

    test('a later play wins: the earlier one never sounds', () {
      fakeAsync((async) {
        final installed = Completer<void>();
        final h = _Harness(
          async,
          locate: (recitation, source) async {
            if (recitation.reciter == 'Reciter A') await installed.future;
            return (
              uri: Uri.parse(
                'https://audio.test/${recitation.reciter.split(' ').last}',
              ),
              streamed: true,
            );
          },
        );
        h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
        h.run(
          (p) => p.play(_plan(SingleAyah(_a('1:1')), reciter: 'Reciter B')),
        );
        expect(h.engine.heard, ['B']);

        installed.complete();
        h.settle();
        expect(h.engine.heard, ['B']);
        expect(h.state.plan!.recitation.reciter, 'Reciter B');
        expect(h.state.playing, isTrue);
      });
    });

    test('a next ayah from the last one leaves the player paused there, '
        'and resume plays it once installed', () {
      fakeAsync((async) {
        final installed = Completer<void>();
        final h = _Harness(
          async,
          locate: (recitation, source) async {
            await installed.future;
            return _streamed(source);
          },
        );
        h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
        h.run((p) => p.nextAyah());
        expect(h.state.playing, isFalse);
        expect(h.state.buffering, isFalse);
        expect(h.state.error, isNull);

        installed.complete();
        h.run((p) => p.resume());
        expect(h.engine.heard, ['1-1']);
      });
    });

    test('pause from the system media controls ends the wait too', () {
      fakeAsync((async) {
        final h = _Harness(
          async,
          locate: (recitation, source) => Completer<LocatedAudio?>().future,
        );
        h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
        h.engine.emit(const RemoteCommandReceived(RemotePause()));
        h.settle();

        expect(h.state.playing, isFalse);
        expect(h.state.buffering, isFalse);
      });
    });

    test('a locator that fails leaves no buffering behind', () {
      fakeAsync((async) {
        final h = _Harness(
          async,
          locate: (recitation, source) async => throw StateError('synthetic'),
        );
        h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))).catchError((_) {}));

        expect(h.state.buffering, isFalse);
      });
    });

    test('of three plays asked for at once, only the last sounds', () {
      fakeAsync((async) {
        final installed = Completer<void>();
        final h = _Harness(
          async,
          locate: (recitation, source) async {
            if (recitation.reciter != 'Reciter D') await installed.future;
            return (
              uri: Uri.parse(
                'https://audio.test/${recitation.reciter.split(' ').last}',
              ),
              streamed: true,
            );
          },
        );
        h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
        h.run((p) async {
          unawaited(p.play(_plan(SingleAyah(_a('1:1')), reciter: 'Reciter B')));
          unawaited(p.play(_plan(SingleAyah(_a('1:1')), reciter: 'Reciter C')));
          await p.play(_plan(SingleAyah(_a('1:1')), reciter: 'Reciter D'));
        });
        installed.complete();
        h.settle();

        expect(h.engine.heard, ['D']);
        expect(h.state.plan!.recitation.reciter, 'Reciter D');
      });
    });

    test('a pack that cannot be fetched is a connection error, and resume '
        'tries again', () {
      fakeAsync((async) {
        var online = false;
        final h = _Harness(
          async,
          locate: (recitation, source) async {
            if (!online) {
              throw const AudioUnavailable(PlayerError.connectionFailed);
            }
            return _streamed(source);
          },
        );
        h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
        expect(h.state.error, PlayerError.connectionFailed);
        expect(h.state.playing, isFalse);
        expect(h.state.buffering, isFalse);

        online = true;
        h.run((p) => p.resume());
        expect(h.state.error, isNull);
        expect(h.engine.heard, ['1-1']);
      });
    });
  });

  group('speed', () {
    test('runs from 0.5 to 2.0 in steps of 0.25', () {
      expect(PlaybackSpeed.all.map((speed) => speed.factor), [
        0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, //
      ]);
      var speed = PlaybackSpeed.normal;
      for (var i = 0; i < 10; i++) {
        speed = speed.faster;
      }
      expect(speed.factor, 2.0);
      expect(speed.isFastest, isTrue);
      for (var i = 0; i < 10; i++) {
        speed = speed.slower;
      }
      expect(speed.factor, 0.5);
      expect(speed.isSlowest, isTrue);
    });

    test('is set on the engine and kept in the state', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run((p) => p.setSpeed(PlaybackSpeed.normal.faster));
        expect(h.engine.speed, 1.25);
        expect(h.state.speed, PlaybackSpeed.normal.faster);
      });
    });
  });

  group('next and previous', () {
    test('ayah skip the repeats of an ayah', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run(
          (p) => p.play(
            _plan(_span('1:1', '1:3'), repeat: RepeatMode(RepeatUnit.ayah, 2)),
          ),
        );
        h.engine.finish();
        h.settle();
        expect((h.state.ayah, h.state.repeat), (_a('1:1'), 2));
        h.run((p) => p.nextAyah());
        expect((h.state.ayah, h.state.repeat), (_a('1:2'), 1));
        h.run((p) => p.nextAyah());
        expect(h.state.ayah, _a('1:3'));
        h.run((p) => p.previousAyah());
        expect((h.state.ayah, h.state.repeat), (_a('1:2'), 1));
        h.run((p) => p.previousAyah());
        h.run((p) => p.previousAyah());
        expect((h.state.ayah, h.state.repeat), (_a('1:1'), 1));
      });
    });

    test('ayah does nothing in an ayah repeated without end', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run(
          (p) => p.play(
            _plan(
              _span('1:1', '1:3'),
              repeat: const RepeatMode.unlimited(RepeatUnit.ayah),
            ),
          ),
        );
        final index = h.state.segmentIndex;
        h.run((p) => p.nextAyah());
        expect(h.state.segmentIndex, index);
      });
    });

    test('surah moves within the plan, to the basmala first', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run((p) => p.play(_plan(SurahSet(const [1, 2, 3]))));
        h.run((p) => p.nextSurah());
        expect(h.state.segment!.kind, SegmentKind.basmala);
        expect(h.state.segment!.address, _a('2:1'));
        h.run((p) => p.nextSurah());
        expect(h.state.segment!.address, _a('3:1'));
        h.run((p) => p.previousSurah());
        expect(h.state.segment!.address, _a('2:1'));
        h.run((p) => p.nextSurah());
        h.run((p) => p.nextSurah());
        expect(h.state.segment!.address, _a('3:1'));
      });
    });

    test('keep the sleep timer and stop-after', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run((p) => p.play(_plan(_span('1:1', '2:5'))));
        h.run((p) => p.setStopAfter(StopAfter.surah));
        h.run((p) => p.setSleepTimer(SleepAfter(10)));
        async.elapse(const Duration(minutes: 1));
        h.run((p) => p.nextAyah());
        expect(h.repository.stopAfter, StopAfter.surah);
        expect(h.repository.sleepRemaining, const Duration(minutes: 9));
      });
    });
  });

  test('commands from the lock screen, notification and headset', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.run((p) => p.play(_plan(_span('1:1', '1:3'))));
      h.engine.emit(const RemoteCommandReceived(RemotePause()));
      h.settle();
      expect(h.state.playing, isFalse);
      expect(h.engine.playing, isFalse);
      h.engine.emit(const RemoteCommandReceived(RemotePlay()));
      h.settle();
      expect(h.state.playing, isTrue);
      h.engine.emit(const RemoteCommandReceived(RemoteNext()));
      h.settle();
      expect(h.state.ayah, _a('1:2'));
      h.engine.emit(const RemoteCommandReceived(RemotePrevious()));
      h.settle();
      expect(h.state.ayah, _a('1:1'));
      h.engine.emit(
        DurationChanged(h.engine.current!.id, const Duration(seconds: 8)),
      );
      h.settle();
      h.engine.emit(
        const RemoteCommandReceived(RemoteSeek(Duration(seconds: 3))),
      );
      h.settle();
      expect(h.state.position, const Duration(seconds: 3));
      h.engine.emit(const RemoteCommandReceived(RemoteStop()));
      h.settle();
      expect(h.state.stopReason, StopReason.user);
      h.run((p) => p.resume());
      expect(h.state.playing, isTrue);
      expect(h.state.ayah, _a('1:1'));
    });
  });

  test('the end of a track that is no longer playing is ignored', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.run((p) => p.play(_plan(_span('1:1', '1:3'))));
      final first = h.engine.current!.id;
      h.run((p) => p.nextAyah());
      h.engine.emit(TrackEnded(first));
      h.settle();
      expect(h.state.ayah, _a('1:2'));
    });
  });

  test('setting a rule with nothing playing is refused', () {
    fakeAsync((async) {
      final h = _Harness(async);
      final errors = <Object>[];
      void attempt() {
        h.repository.setStopAfter(StopAfter.ayah).catchError(errors.add);
        h.repository
            .setSleepTimer(const SleepAtEndOfSurah())
            .catchError(errors.add);
        h.settle();
      }

      attempt();
      h.run((p) => p.play(_plan(_span('1:1', '1:3'))));
      h.run((p) => p.stop());
      attempt();
      expect(errors, hasLength(4));
      expect(errors, everyElement(isStateError));
      expect(h.repository.stopAfter, isNull);
    });
  });

  test('a rule set right after play applies to that plan', () {
    fakeAsync((async) {
      final h = _Harness(async);
      unawaited(h.repository.play(_plan(_span('1:1', '1:3'))));
      unawaited(h.repository.setStopAfter(StopAfter.ayah));
      h.playToEnd();
      expect(h.engine.heard, ['1-1']);
    });
  });

  test('the listener hears only the segments the rules start, whatever the '
      'rules', () {
    final timers = <SleepTimer?>[
      null,
      const SleepAtEndOfAyah(),
      const SleepAtEndOfSurah(),
    ];
    for (final stopAfter in [null, ...StopAfter.values]) {
      for (final sleep in timers) {
        for (final silence in [Duration.zero, const Duration(seconds: 1)]) {
          fakeAsync((async) {
            final h = _Harness(async);
            h.run(
              (p) => p.play(
                _plan(
                  _span('1:2', '3:1'),
                  repeat: RepeatMode(RepeatUnit.ayah, 2),
                  silence: silence,
                ),
              ),
            );
            h.run((p) => p.setStopAfter(stopAfter));
            h.run((p) => p.setSleepTimer(sleep));
            h.playToEnd();
            final label = '$stopAfter $sleep $silence';
            expect(h.engine.heard, [
              for (final segment in h.started) _file(segment.source),
            ], reason: label);
            if (silence == Duration.zero) {
              expect(
                h.engine.log.where((line) => line.startsWith('play')),
                hasLength(1),
                reason: label,
              );
            }
          });
        }
      }
    }
  });

  group('seeking within an ayah file (AU-05)', () {
    void reportLength(_Harness h, EngineTrack track, int seconds) {
      h.engine.emit(DurationChanged(track.id, Duration(seconds: seconds)));
      h.settle();
    }

    List<String> seeks(_Harness h) => [
      for (final line in h.engine.log)
        if (line.startsWith('seek')) line,
    ];

    test('the file length shows once the engine reports it, and a seek '
        'moves within it, held to its ends', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
        expect(h.state.fileDuration, isNull);
        expect(h.state.seekable, isFalse);

        reportLength(h, h.engine.current!, 8);
        expect(h.state.fileDuration, const Duration(seconds: 8));
        expect(h.state.seekLength, const Duration(seconds: 8));
        expect(h.state.seekable, isTrue);

        final segment = h.state.segment;
        h.run((p) => p.seek(const Duration(seconds: 3)));
        expect(h.state.position, const Duration(seconds: 3));
        h.run((p) => p.seek(const Duration(seconds: 20)));
        expect(h.state.position, const Duration(seconds: 8));
        h.run((p) => p.seek(const Duration(seconds: -1)));
        expect(h.state.position, Duration.zero);
        expect(seeks(h), ['seek 3', 'seek 8', 'seek 0']);
        expect(h.state.segment, same(segment));
        expect(h.state.ayah, _a('1:1'));
      });
    });

    test('a length reported for the next file shows when it starts; a '
        'basmala has none', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run((p) => p.play(_plan(_span('2:1', '2:2'))));
        expect(h.state.segment!.kind, SegmentKind.basmala);
        reportLength(h, h.engine.current!, 5);
        reportLength(h, h.engine.next!, 6);
        expect(h.state.fileDuration, isNull);
        expect(h.state.seekable, isFalse);

        h.engine.finish();
        h.settle();
        expect(h.state.ayah, _a('2:1'));
        expect(h.state.fileDuration, const Duration(seconds: 6));

        h.engine.finish();
        h.settle();
        expect(h.state.ayah, _a('2:2'));
        expect(h.state.fileDuration, isNull);
      });
    });

    test('a seek during a repeat stays in that hearing, and the next one '
        'follows', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run(
          (p) => p.play(
            _plan(
              SingleAyah(_a('1:2')),
              repeat: RepeatMode(RepeatUnit.ayah, 3),
            ),
          ),
        );
        h.engine.finish();
        h.settle();
        expect(h.state.repeat, 2);
        final index = h.state.segmentIndex;
        reportLength(h, h.engine.current!, 8);

        h.run((p) => p.seek(const Duration(seconds: 4)));
        expect(h.state.repeat, 2);
        expect(h.state.segmentIndex, index);
        expect(h.state.position, const Duration(seconds: 4));

        h.playToEnd();
        expect(h.engine.heard, ['1-2', '1-2', '1-2']);
        expect(h.started.map((s) => s.repeat), [1, 2, 3]);
      });
    });

    test('at speed 1.5 a seek is to the same time in the file', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
        h.run((p) => p.setSpeed(PlaybackSpeed.all[4]));
        expect(h.state.speed.factor, 1.5);
        reportLength(h, h.engine.current!, 8);

        h.run((p) => p.seek(const Duration(seconds: 6)));
        expect(seeks(h), ['seek 6']);
        expect(h.state.position, const Duration(seconds: 6));
        expect(h.engine.speed, 1.5);
      });
    });

    test('nothing is sought in a silence', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run(
          (p) => p.play(
            _plan(_span('1:1', '1:2'), silence: const Duration(seconds: 1)),
          ),
        );
        reportLength(h, h.engine.current!, 8);
        h.engine.finish();
        h.settle();
        expect(h.state.inSilence, isTrue);
        expect(h.state.seekable, isFalse);

        h.run((p) => p.seek(const Duration(seconds: 3)));
        expect(seeks(h), isEmpty);
      });
    });

    test('a lost connection keeps the length for the file played again', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
        reportLength(h, h.engine.current!, 8);
        h.engine.emit(const EngineFailed(EngineFailure.connection));
        h.settle();
        expect(h.state.seekable, isFalse);

        h.run((p) => p.resume());
        expect(h.state.fileDuration, const Duration(seconds: 8));
        expect(h.state.seekable, isTrue);
      });
    });

    test('a seek to the end ends the ayah, and that counts as a hearing', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run(
          (p) => p.play(
            _plan(
              SingleAyah(_a('1:2')),
              repeat: RepeatMode(RepeatUnit.ayah, 2),
            ),
          ),
        );
        reportLength(h, h.engine.current!, 8);

        h.run((p) => p.seek(const Duration(seconds: 30)));
        expect(seeks(h), ['seek 8']);
        expect(h.state.repeat, 1);
        // The player reaches the end it was moved to.
        h.engine.finish();
        h.settle();
        expect(h.state.repeat, 2);
        expect(h.state.position, Duration.zero);

        h.playToEnd();
        expect(h.engine.heard, ['1-2', '1-2']);
        expect(h.started.map((s) => s.repeat), [1, 2]);
        expect(h.state.stopReason, StopReason.endOfPlan);
      });
    });

    test('nothing is sought once stopped, or after a failure', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
        reportLength(h, h.engine.current!, 8);
        h.run((p) => p.stop());
        h.run((p) => p.seek(const Duration(seconds: 3)));
        h.engine.emit(
          const RemoteCommandReceived(RemoteSeek(Duration(seconds: 4))),
        );
        h.settle();
        expect(seeks(h), isEmpty);
        expect(h.state.position, Duration.zero);

        h.run((p) => p.play(_plan(SingleAyah(_a('1:2')))));
        reportLength(h, h.engine.current!, 8);
        h.engine.emit(const EngineFailed(EngineFailure.playback));
        h.settle();
        h.run((p) => p.seek(const Duration(seconds: 3)));
        expect(seeks(h), isEmpty);
        expect(h.state.position, Duration.zero);

        final missing = _Harness(async, missing: const {'1-1'});
        missing.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
        expect(missing.state.error, PlayerError.fileMissing);
        missing.run((p) => p.seek(const Duration(seconds: 3)));
        expect(seeks(missing), isEmpty);
        expect(missing.state.position, Duration.zero);
      });
    });

    test('a seek in a clip of a surah file is held within its timing '
        'bounds', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run(
          (p) => p.play(
            _plan(
              SingleAyah(_a('1:2')),
              unit: RecitationUnit.surah,
              timings: _Timings(),
            ),
          ),
        );
        expect(h.state.seekLength, const Duration(seconds: 10));
        expect(h.state.seekable, isTrue);

        h.run((p) => p.seek(const Duration(seconds: 4)));
        h.run((p) => p.seek(const Duration(seconds: 25)));
        expect(h.state.position, const Duration(seconds: 10));
        h.run((p) => p.seek(const Duration(seconds: -3)));
        expect(seeks(h), ['seek 4', 'seek 10', 'seek 0']);
        expect(h.engine.seekTracks.toSet(), {h.engine.current!.id});
      });
    });

    test('a seek from the lock screen follows the same rule: none in a '
        'basmala, none before the length is known, then held to it', () {
      fakeAsync((async) {
        final h = _Harness(async);
        void remoteSeek(int seconds) {
          h.engine.emit(
            RemoteCommandReceived(RemoteSeek(Duration(seconds: seconds))),
          );
          h.settle();
        }

        h.run((p) => p.play(_plan(_span('2:1', '2:2'))));
        expect(h.state.segment!.kind, SegmentKind.basmala);
        reportLength(h, h.engine.current!, 5);
        remoteSeek(40);
        expect(seeks(h), isEmpty);

        h.engine.finish();
        h.settle();
        expect(h.state.ayah, _a('2:1'));
        expect(h.state.seekable, isFalse);
        remoteSeek(50);
        expect(seeks(h), isEmpty);
        expect(h.state.position, Duration.zero);
        expect(h.state.ayah, _a('2:1'));

        reportLength(h, h.engine.current!, 6);
        remoteSeek(50);
        expect(seeks(h), ['seek 6']);
        expect(h.state.position, const Duration(seconds: 6));
        expect(h.state.ayah, _a('2:1'));
      });
    });

    test('a seek while the engine buffers applies within the known '
        'length', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
        reportLength(h, h.engine.current!, 8);
        h.engine.emit(const BufferingChanged(true));
        h.settle();
        expect(h.state.buffering, isTrue);

        h.run((p) => p.seek(const Duration(seconds: 12)));
        expect(seeks(h), ['seek 8']);
        expect(h.state.position, const Duration(seconds: 8));
      });
    });

    test('a seek asked for while the pack of the file installs does '
        'nothing, even in a clip whose bounds are known', () {
      for (final unit in [RecitationUnit.ayah, RecitationUnit.surah]) {
        fakeAsync((async) {
          final installed = Completer<void>();
          final h = _Harness(
            async,
            locate: (recitation, source) async {
              await installed.future;
              return _streamed(source);
            },
          );
          h.run(
            (p) => p.play(
              _plan(
                SingleAyah(_a('1:2')),
                unit: unit,
                timings: unit == RecitationUnit.surah ? _Timings() : null,
              ),
            ),
          );
          expect(h.state.buffering, isTrue);
          h.run((p) => p.seek(const Duration(seconds: 30)));
          h.engine.emit(
            const RemoteCommandReceived(RemoteSeek(Duration(seconds: 30))),
          );
          h.settle();

          installed.complete();
          h.settle();
          expect(h.engine.heard, hasLength(1), reason: '$unit');
          expect(seeks(h), isEmpty, reason: '$unit');
          expect(h.state.position, Duration.zero, reason: '$unit');
          expect(h.engine.playing, isTrue, reason: '$unit');
          expect(h.state.repeat, 1, reason: '$unit');
        });
      }
    });

    test('a seek asked for before the end of its ayah is handled does not '
        'reach the next ayah', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run((p) => p.play(_plan(_span('1:1', '1:2'))));
        reportLength(h, h.engine.current!, 8);
        reportLength(h, h.engine.next!, 6);
        final gate = h.engine.speedGate = Completer<void>();
        unawaited(h.repository.setSpeed(PlaybackSpeed.all[4]));
        h.engine.finish();
        h.settle();
        expect(h.state.ayah, _a('1:1'));

        unawaited(h.repository.seek(const Duration(seconds: 7)));
        gate.complete();
        h.settle();

        expect(h.state.ayah, _a('1:2'));
        expect(seeks(h), isEmpty);
        expect(h.state.position, Duration.zero);
        expect(h.engine.current, isNotNull);
      });
    });

    test('a seek is given to the engine for the track playing', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run((p) => p.play(_plan(_span('1:1', '1:2'))));
        h.engine.finish();
        h.settle();
        reportLength(h, h.engine.current!, 6);

        h.run((p) => p.seek(const Duration(seconds: 2)));
        expect(h.engine.seekTracks, [h.engine.current!.id]);
      });
    });

    test('the hearing of an earlier plan is not shown with a new one', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run(
          (p) => p.play(
            _plan(
              SingleAyah(_a('1:2')),
              repeat: RepeatMode(RepeatUnit.ayah, 3),
            ),
          ),
        );
        h.engine.finish();
        h.settle();
        expect(h.state.repeat, 2);

        final next = _plan(SingleAyah(_a('1:3')));
        final shown = <int?>[];
        h.repository.addListener(() {
          if (identical(h.state.plan, next)) shown.add(h.state.repeat);
        });
        h.run((p) => p.play(next));
        expect(shown, isNot(contains(2)));
        expect(shown.first, isNull);
        expect(h.state.repeat, 1);
      });
    });

    test('a seek keeps the recited ayah and moves the spoken range to the '
        'words at the new position (D-112, D-242 (3))', () {
      fakeAsync((async) {
        final h = _Harness(async);
        final timing = _WordTiming({
          _a('1:1'): [_words(1, 1, 0, 2000), _words(2, 2, 2000, 6000)],
        });
        final spoken = PlayerSpokenRangeRepository(
          player: h.repository,
          timing: timing,
          elapsed: () => async.elapsed,
        );
        final ayat = <QuranAddress?>[];
        h.repository.addListener(() {
          if (ayat.lastOrNull != h.state.ayah) ayat.add(h.state.ayah);
        });
        h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
        reportLength(h, h.engine.current!, 8);
        expect(
          spoken.value,
          SpokenRange(ayah: _a('1:1'), firstWord: 1, lastWord: 1),
        );

        h.run((p) => p.seek(const Duration(seconds: 3)));
        expect(
          spoken.value,
          SpokenRange(ayah: _a('1:1'), firstWord: 2, lastWord: 2),
        );
        async.elapse(const Duration(seconds: 3));
        expect(spoken.value, isNull);
        expect(ayat, [_a('1:1')]);

        spoken.dispose();
        timing.dispose();
      });
    });
  });

  group('starting inside the first segment, as listening goes on '
      '(AU-05, D-245)', () {
    void reportLength(_Harness h, EngineTrack track, int seconds) {
      h.engine.emit(DurationChanged(track.id, Duration(seconds: seconds)));
      h.settle();
    }

    List<String> plays(_Harness h) => [
      for (final line in h.engine.log)
        if (line.startsWith('play')) line,
    ];

    List<String> seeks(_Harness h) => [
      for (final line in h.engine.log)
        if (line.startsWith('seek')) line,
    ];

    test('an ayah file starts at the offset, in the first hearing of its '
        'ayah, and stays there once its length is known', () {
      fakeAsync((async) {
        final h = _Harness(async);
        final ayat = <QuranAddress?>[];
        h.repository.addListener(() {
          if (ayat.lastOrNull != h.state.ayah) ayat.add(h.state.ayah);
        });
        h.run(
          (p) => p.play(
            _plan(
              SingleAyah(_a('1:2')),
              repeat: RepeatMode(RepeatUnit.ayah, 2),
            ),
            from: const Duration(seconds: 3),
          ),
        );
        expect(plays(h), ['play 1-2 from 3']);
        expect(h.state.position, const Duration(seconds: 3));
        expect(h.state.repeat, 1);

        reportLength(h, h.engine.current!, 8);
        expect(seeks(h), isEmpty);
        expect(h.state.position, const Duration(seconds: 3));

        h.engine.finish();
        h.settle();
        expect(h.state.repeat, 2);
        expect(h.state.position, Duration.zero);
        h.playToEnd();
        expect(h.started.map((s) => s.repeat), [1, 2]);
        expect(ayat, [_a('1:2')]);
      });
    });

    test('an offset beyond the end of the file is held to its length once '
        'known, and ends the ayah as a hearing', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run(
          (p) => p.play(
            _plan(
              SingleAyah(_a('1:2')),
              repeat: RepeatMode(RepeatUnit.ayah, 2),
            ),
            from: const Duration(seconds: 20),
          ),
        );
        final first = h.engine.current!;
        expect(h.state.position, const Duration(seconds: 20));

        reportLength(h, first, 8);
        expect(seeks(h), ['seek 8']);
        expect(h.engine.seekTracks, [first.id]);
        expect(h.state.position, const Duration(seconds: 8));
        expect(h.state.repeat, 1);

        h.engine.finish();
        h.settle();
        expect(h.state.repeat, 2);
        reportLength(h, h.engine.current!, 8);
        expect(seeks(h), ['seek 8'], reason: 'the next hearing starts at 0');
      });
    });

    test('the spoken range starts at the words of the offset (D-242 (3))', () {
      fakeAsync((async) {
        final h = _Harness(async);
        final timing = _WordTiming({
          _a('1:1'): [_words(1, 1, 0, 2000), _words(2, 2, 2000, 6000)],
        });
        final spoken = PlayerSpokenRangeRepository(
          player: h.repository,
          timing: timing,
          elapsed: () => async.elapsed,
        );
        final ranges = <SpokenRange?>[];
        spoken.addListener(() => ranges.add(spoken.value));

        h.run(
          (p) => p.play(
            _plan(SingleAyah(_a('1:1'))),
            from: const Duration(seconds: 3),
          ),
        );
        expect(
          spoken.value,
          SpokenRange(ayah: _a('1:1'), firstWord: 2, lastWord: 2),
        );
        expect(ranges, [
          SpokenRange(ayah: _a('1:1'), firstWord: 2, lastWord: 2),
        ]);

        spoken.dispose();
        timing.dispose();
      });
    });

    test('a clip of a surah file starts at the offset, held within its '
        'timing bounds', () {
      fakeAsync((async) {
        for (final (from, at) in [(4, 4), (25, 10)]) {
          final h = _Harness(async);
          h.run(
            (p) => p.play(
              _plan(
                SingleAyah(_a('1:2')),
                unit: RecitationUnit.surah,
                timings: _Timings(),
              ),
              from: Duration(seconds: from),
            ),
          );
          expect(plays(h), ['play s1 20-30 from $at']);
          expect(h.state.position, Duration(seconds: at));
        }
      });
    });

    test('a whole surah file starts at the offset', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run(
          (p) => p.play(
            _plan(WholeSurah(1), unit: RecitationUnit.surah),
            from: const Duration(seconds: 30),
          ),
        );
        expect(plays(h), ['play s1 from 30']);
        expect(h.state.position, const Duration(seconds: 30));
      });
    });

    test('a basmala starts at its beginning, and so does the ayah after '
        'it', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run(
          (p) => p.play(
            _plan(SingleAyah(_a('2:1'))),
            from: const Duration(seconds: 3),
          ),
        );
        expect(h.state.segment!.kind, SegmentKind.basmala);
        expect(plays(h), ['play basmala from 0']);
        expect(h.state.position, Duration.zero);

        h.engine.finish();
        h.settle();
        expect(h.state.segment!.kind, SegmentKind.ayah);
        expect(h.state.position, Duration.zero);
        reportLength(h, h.engine.current!, 8);
        expect(seeks(h), isEmpty);
      });
    });

    test('a start offset applies to the first segment only', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run(
          (p) => p.play(
            _plan(_span('1:1', '1:2'), silence: const Duration(seconds: 1)),
            from: const Duration(seconds: 3),
          ),
        );
        expect(plays(h), ['play 1-1 from 3']);
        h.engine.finish();
        h.settle();
        async.elapse(const Duration(seconds: 1));
        h.settle();
        expect(h.state.ayah, _a('1:2'));
        expect(h.state.position, Duration.zero);
        expect(plays(h), ['play 1-1 from 3']);
      });
    });
  });

  test('buffering reported by the engine is in the state', () {
    fakeAsync((async) {
      final h = _Harness(async);
      h.run((p) => p.play(_plan(SingleAyah(_a('1:1')))));
      expect(h.state.buffering, isFalse);
      h.engine.emit(const BufferingChanged(true));
      h.settle();
      expect(h.state.buffering, isTrue);
      expect(h.state.playing, isTrue);
      h.engine.emit(const BufferingChanged(false));
      h.settle();
      expect(h.state.buffering, isFalse);
    });
  });

  group('the hearing of the repeat (AU-09, D-204)', () {
    test('a basmala counts in the hearing of the ayah after it', () {
      fakeAsync((async) {
        final h = _Harness(async);
        final heard = <(SegmentKind, int?)>[];
        h.repository.addListener(() {
          final segment = h.state.segment;
          if (segment == null) return;
          final now = (segment.kind, h.state.repeat);
          if (heard.lastOrNull != now) heard.add(now);
        });
        h.run(
          (p) => p.play(
            _plan(_span('2:1', '2:2'), repeat: RepeatMode(RepeatUnit.range, 2)),
          ),
        );
        h.playToEnd();
        expect(heard, [
          (SegmentKind.basmala, 1),
          (SegmentKind.ayah, 1),
          (SegmentKind.basmala, 2),
          (SegmentKind.ayah, 2),
        ]);
        expect(h.state.repeatCount, 2);
        expect(h.state.repeatUnlimited, isFalse);
      });
    });

    test('a repeat without end counts on past the largest count', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run(
          (p) => p.play(
            _plan(
              SingleAyah(_a('1:1')),
              repeat: const RepeatMode.unlimited(RepeatUnit.ayah),
            ),
          ),
        );
        expect(h.state.repeatUnlimited, isTrue);
        expect(h.state.repeatCount, isNull);
        final hearings = <int?>[h.state.repeat];
        for (var i = 0; i < RepeatMode.maxCount + 1; i++) {
          h.engine.finish();
          h.settle();
          hearings.add(h.state.repeat);
        }
        expect(hearings, [
          for (var i = 1; i <= RepeatMode.maxCount + 2; i++) i,
        ]);
      });
    });
  });

  group('a word clip (AU-20)', () {
    WordClip clipOf(
      String ayah,
      int word, {
      int startMs = 1200,
      int endMs = 1800,
    }) {
      final address = _a(ayah);
      return WordClip(
        recitation: _recitation(RecitationUnit.ayah),
        word: QuranAddress(address.riwaya, address.surah, address.ayah, word),
        start: Duration(milliseconds: startMs),
        end: Duration(milliseconds: endMs),
      );
    }

    WordClipStatus? statusOf(_Harness h) => h.repository.clip?.status;

    void endClip(_Harness h) {
      h.engine.emit(ClipEnded(h.engine.clip!.id));
      h.settle();
    }

    test('plays the stretch of the ayah\'s own file from the clip\'s '
        'recitation, with nothing else going on', () {
      fakeAsync((async) {
        final located = <(String, PlaybackSource)>[];
        final h = _Harness(
          async,
          locate: (recitation, source) async {
            located.add((recitation.id, source));
            return _streamed(source);
          },
        );
        final clip = clipOf('1:2', 3);

        h.run((p) => p.playClip(clip));

        expect(located, [('synthetic-ayah-Reciter A', AyahFile(_a('1:2')))]);
        final track = h.engine.clip!;
        expect(track.uri, Uri.parse('https://audio.test/1-2'));
        expect(track.streamed, isTrue);
        expect(track.start, const Duration(milliseconds: 1200));
        expect(track.end, const Duration(milliseconds: 1800));
        expect(h.repository.clip, WordClipState(clip, WordClipStatus.playing));
        expect(h.engine.log, ['clip 1-2 1-1']);
        expect(h.state, PlayerState.idle);
      });
    });

    test('plays a downloaded file from the device', () {
      fakeAsync((async) {
        final h = _Harness(
          async,
          locate: (recitation, source) async =>
              (uri: Uri.file('/audio/1-2.mp3'), streamed: false),
        );

        h.run((p) => p.playClip(clipOf('1:2', 1)));

        expect(h.engine.clip!.uri, Uri.file('/audio/1-2.mp3'));
        expect(h.engine.clip!.streamed, isFalse);
      });
    });

    test('ends when the engine reports its end', () {
      fakeAsync((async) {
        final h = _Harness(async);
        final clip = clipOf('1:2', 1);
        h.run((p) => p.playClip(clip));

        endClip(h);

        expect(h.repository.clip, WordClipState(clip, WordClipStatus.ended));
      });
    });

    test('stopClip silences it, and does nothing when none plays', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run((p) => p.stopClip());
        expect(h.engine.log, isEmpty);
        expect(h.repository.clip, isNull);

        final clip = clipOf('1:2', 1);
        h.run((p) => p.playClip(clip));
        h.run((p) => p.stopClip());

        expect(h.engine.clip, isNull);
        expect(h.repository.clip, WordClipState(clip, WordClipStatus.ended));
      });
    });

    test('pauses a recitation and leaves its plan, queue, position and '
        'hearing as they are, so that it resumes where it paused', () {
      fakeAsync((async) {
        final h = _Harness(async);
        final plan = _plan(_span('1:1', '1:3'));
        final queued = _plan(SingleAyah(_a('2:1')));
        h.run((p) => p.play(plan));
        h.repository.enqueue(queued);
        h.engine.emit(const PositionChanged(Duration(seconds: 4)));
        h.settle();
        final before = h.state;
        h.engine.log.clear();

        h.run((p) => p.playClip(clipOf('1:1', 2)));

        expect(h.engine.log, ['pause', 'clip 1-1 1-1']);
        expect(h.state.playing, isFalse);
        expect(identical(h.state.plan, plan), isTrue);
        expect(h.state.segment, before.segment);
        expect(h.state.segmentIndex, before.segmentIndex);
        expect(h.state.ayah, before.ayah);
        expect(h.state.position, const Duration(seconds: 4));
        expect(h.state.repeat, before.repeat);
        expect(h.state.queue, [queued]);
        expect(h.state.error, isNull);
        expect(h.state.stopReason, isNull);
        expect(h.engine.current, isNotNull);

        endClip(h);
        expect(h.state.playing, isFalse);
        h.engine.log.clear();
        h.run((p) => p.resume());

        expect(h.engine.log, ['resume']);
        expect(h.state.playing, isTrue);
        expect(h.state.segmentIndex, before.segmentIndex);
        h.playToEnd();
        // The queued plan follows, as it would have without the clip.
        expect(h.engine.heard, ['1-1', '1-2', '1-3', 'basmala', '2-1']);
      });
    });

    test('saves no listening position of its own', () {
      fakeAsync((async) {
        final h = _Harness(async);
        final saved = <ListeningPosition>[];
        final recorder = RecordListeningPosition(
          save: (position) async => saved.add(position),
        );
        h.repository.addListener(() => recorder.update(h.state));
        h.run((p) => p.play(_plan(_span('1:1', '1:3'))));
        h.engine.emit(const PositionChanged(Duration(seconds: 4)));
        h.settle();

        h.run((p) => p.playClip(clipOf('1:2', 1)));
        endClip(h);
        async.elapse(const Duration(seconds: 30));

        expect(saved, [
          ListeningPosition(
            address: _a('1:1'),
            recitationId: 'synthetic-ayah-Reciter A',
            offset: const Duration(seconds: 4),
          ),
        ]);
        recorder.dispose();
      });
    });

    test('during a repeat keeps the hearing, and the next one follows '
        'the resume', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run(
          (p) => p.play(
            _plan(
              SingleAyah(_a('1:2')),
              repeat: RepeatMode(RepeatUnit.ayah, 3),
            ),
          ),
        );
        h.engine.finish();
        h.settle();
        expect(h.state.repeat, 2);
        h.engine.log.clear();

        h.run((p) => p.playClip(clipOf('1:2', 1)));
        endClip(h);

        expect(h.state.repeat, 2);
        expect(h.state.playing, isFalse);
        h.run((p) => p.resume());
        expect(h.state.repeat, 2);
        h.playToEnd();
        expect(h.engine.heard, ['1-2', '1-2', '1-2']);
        expect(h.state.stopReason, StopReason.endOfPlan);
      });
    });

    test('during the silence between hearings holds the silence, which '
        'resumes with what was left of it', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run(
          (p) => p.play(
            _plan(
              SingleAyah(_a('1:1')),
              repeat: RepeatMode(RepeatUnit.ayah, 2),
              silence: const Duration(seconds: 4),
            ),
          ),
        );
        h.engine.finish();
        h.settle();
        async.elapse(const Duration(seconds: 1));
        expect(h.state.inSilence, isTrue);

        h.run((p) => p.playClip(clipOf('1:1', 1)));
        async.elapse(const Duration(seconds: 30));

        // The silence still shows the hearing just heard.
        expect(h.state.inSilence, isTrue);
        expect(h.state.playing, isFalse);
        expect(h.state.repeat, 1);
        expect(h.engine.heard, ['1-1']);

        endClip(h);
        h.run((p) => p.resume());
        async.elapse(const Duration(seconds: 2));
        expect(h.state.inSilence, isTrue);
        async.elapse(const Duration(seconds: 1));

        expect(h.state.inSilence, isFalse);
        expect(h.state.repeat, 2);
        expect(h.engine.heard, ['1-1', '1-1']);
      });
    });

    test('a second clip replaces the first, and the first one\'s end is '
        'not the second\'s', () {
      fakeAsync((async) {
        final h = _Harness(async);
        final first = clipOf('1:1', 1);
        final second = clipOf('1:2', 2, startMs: 300, endMs: 700);
        h.run((p) => p.playClip(first));
        final firstTrack = h.engine.clip!;

        h.run((p) => p.playClip(second));

        expect(h.engine.clips.length, 2);
        expect(h.engine.clip!.uri, Uri.parse('https://audio.test/1-2'));
        expect(h.engine.clip!.start, const Duration(milliseconds: 300));
        expect(
          h.repository.clip,
          WordClipState(second, WordClipStatus.playing),
        );

        h.engine.emit(ClipEnded(firstTrack.id));
        h.settle();
        expect(statusOf(h), WordClipStatus.playing);
        expect(h.repository.clip?.clip, second);

        endClip(h);
        expect(h.repository.clip, WordClipState(second, WordClipStatus.ended));
      });
    });

    test('a second clip asked while the first one\'s file is looked for '
        'is the only one played', () {
      fakeAsync((async) {
        final gate = Completer<void>();
        final h = _Harness(
          async,
          locate: (recitation, source) async {
            await gate.future;
            return _streamed(source);
          },
        );
        h.run((p) => p.playClip(clipOf('1:1', 1)));
        h.run((p) => p.playClip(clipOf('1:2', 1)));

        gate.complete();
        h.settle();

        expect(h.engine.clips.map((t) => t.uri.pathSegments.last), ['1-2']);
        expect(h.repository.clip?.clip.ayah, _a('1:2'));
      });
    });

    test('is a failure when the recitation has no file for the ayah', () {
      fakeAsync((async) {
        final h = _Harness(async, missing: const {'1-2'});
        final clip = clipOf('1:2', 1);

        h.run((p) => p.playClip(clip));

        expect(
          h.repository.clip,
          WordClipState(
            clip,
            WordClipStatus.failed,
            error: PlayerError.fileMissing,
          ),
        );
        expect(h.engine.clips, isEmpty);
      });
    });

    test('is a failure, with its reason, when the file cannot be had '
        'now', () {
      fakeAsync((async) {
        final h = _Harness(
          async,
          locate: (recitation, source) async =>
              throw const AudioUnavailable(PlayerError.connectionFailed),
        );
        final clip = clipOf('1:2', 1);

        h.run((p) => p.playClip(clip));

        expect(h.repository.clip?.status, WordClipStatus.failed);
        expect(h.repository.clip?.error, PlayerError.connectionFailed);
      });
    });

    test('is a failure when the engine cannot play it, and leaves the '
        'paused recitation to resume', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run((p) => p.play(_plan(_span('1:1', '1:2'))));
        h.run((p) => p.playClip(clipOf('1:2', 1)));
        final id = h.engine.clip!.id;

        h.engine.emit(ClipFailed(id, EngineFailure.connection));
        h.settle();

        expect(h.repository.clip?.status, WordClipStatus.failed);
        expect(h.repository.clip?.error, PlayerError.connectionFailed);
        expect(h.state.error, isNull);
        expect(h.state.playing, isFalse);

        h.run((p) => p.playClip(clipOf('1:2', 2)));
        h.engine.emit(ClipFailed(h.engine.clip!.id, EngineFailure.playback));
        h.settle();
        expect(h.repository.clip?.error, PlayerError.playbackFailed);

        h.run((p) => p.resume());
        expect(h.state.playing, isTrue);
        expect(h.state.error, isNull);
      });
    });

    test('ends when a recitation is resumed or started, which the engine '
        'is told', () {
      fakeAsync((async) {
        final h = _Harness(async);
        h.run((p) => p.play(_plan(_span('1:1', '1:2'))));
        h.run((p) => p.playClip(clipOf('1:1', 1)));

        h.run((p) => p.resume());

        expect(h.engine.clip, isNull);
        expect(statusOf(h), WordClipStatus.ended);
        expect(h.state.playing, isTrue);

        h.run((p) => p.playClip(clipOf('1:1', 1)));
        h.run((p) => p.play(_plan(SingleAyah(_a('2:1')))));

        expect(h.engine.clip, isNull);
        expect(statusOf(h), WordClipStatus.ended);
        expect(h.state.playing, isTrue);
      });
    });

    test('notifies its listeners of each change of the clip', () {
      fakeAsync((async) {
        final h = _Harness(async);
        final seen = <WordClipStatus?>[];
        h.repository.addListener(() {
          if (seen.lastOrNull != statusOf(h)) seen.add(statusOf(h));
        });

        h.run((p) => p.playClip(clipOf('1:1', 1)));
        endClip(h);

        expect(seen, [WordClipStatus.playing, WordClipStatus.ended]);
      });
    });
  });
}

WordSegment _words(int first, int last, int startMs, int endMs) => WordSegment(
  firstWord: first,
  lastWord: last,
  start: Duration(milliseconds: startMs),
  end: Duration(milliseconds: endMs),
);

/// Synthetic word timing of each ayah, answered at once.
final class _WordTiming extends ChangeNotifier implements WordTimingRepository {
  _WordTiming(this._segments);

  final Map<QuranAddress, List<WordSegment>> _segments;

  @override
  Future<bool> hasWordTiming(String recitationId) async => true;

  @override
  Future<Result<List<WordSegment>>> segments(
    String recitationId,
    QuranAddress address,
  ) async => Ok(_segments[address] ?? const []);
}
