import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/audio_engine_service.dart';

import '../../integration_test/perf/audio_probe.dart';
import '../../integration_test/perf/perf_budget.dart';
import '../../integration_test/perf/perf_result.dart';
import '../../integration_test/perf/synthetic_audio.dart';

// The audio scenarios (NF-04, NF-09) run on a phone, over the real engine.
// Their logic does not: these tests drive it over an engine that is told what
// to report, with a clock that moves only when the run waits.

final class _Engine implements AudioEngineService {
  // The tests are short-lived and each makes its own engine.
  // ignore: close_sinks
  final events$ = StreamController<EngineEvent>.broadcast(sync: true);
  final queued = <int>[];
  final played = <int>[];
  var stopped = false;
  Exception? setNextError;
  void Function()? onPlay;

  @override
  Stream<EngineEvent> get events => events$.stream;

  @override
  Future<void> play(
    EngineTrack track, {
    EngineTrack? next,
    Duration from = Duration.zero,
  }) async {
    played.add(track.id);
    onPlay?.call();
  }

  @override
  Future<void> setNext(EngineTrack? next) async {
    if (setNextError case final error?) throw error;
    queued.add(next!.id);
  }

  @override
  Future<void> stop() async => stopped = true;

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

EngineTrack _track(int index) =>
    EngineTrack(id: index, uri: Uri.parse('file:///tone.wav'), streamed: false);

void main() {
  group('timeToFirstSound', () {
    test('is the time to the first position past the start', () async {
      final engine = _Engine();
      // ignore: close_sinks
      final events = engine.events$;
      engine.onPlay = () {
        Timer(const Duration(milliseconds: 20), () {
          events.add(const PositionChanged(Duration.zero));
        });
        Timer(const Duration(milliseconds: 60), () {
          events.add(const PositionChanged(Duration(milliseconds: 200)));
        });
      };

      final time = await timeToFirstSound(engine, _track(0));

      expect(time, greaterThanOrEqualTo(const Duration(milliseconds: 60)));
      expect(time, lessThan(const Duration(seconds: 5)));
    });

    test('fails when the engine fails', () async {
      final engine = _Engine();
      engine.onPlay = () =>
          engine.events$.add(const EngineFailed(EngineFailure.connection));

      expect(timeToFirstSound(engine, _track(0)), throwsA(isA<StateError>()));
    });

    test('fails when nothing is reported in time', () async {
      expect(
        timeToFirstSound(
          _Engine(),
          _track(0),
          timeout: const Duration(milliseconds: 30),
        ),
        throwsA(isA<TimeoutException>()),
      );
    });
  });

  group('playInBackground', () {
    const trackLength = Duration(minutes: 5);
    var clock = DateTime(2030);

    // Plays in order, a position report every [step], until [silentFrom] of
    // the run, then nothing.
    Future<BackgroundPlayback> run(
      _Engine engine, {
      required Duration total,
      Duration? silentFrom,
      Duration step = const Duration(seconds: 1),
      List<int>? memory,
    }) {
      clock = DateTime(2030);
      final start = clock;
      var onTrack = 0;
      var offset = Duration.zero;
      var reported = 0;
      return playInBackground(
        engine,
        track: _track,
        trackLength: trackLength,
        total: total,
        now: () => clock,
        memory: () => memory?[reported++ % memory.length] ?? 100 * 1024 * 1024,
        wait: (duration) async {
          final until = clock.add(duration);
          while (clock.isBefore(until)) {
            clock = clock.add(step);
            final since = clock.difference(start);
            if (silentFrom != null && since > silentFrom) continue;
            offset += step;
            if (offset >= trackLength) {
              engine.events$.add(TrackEnded(onTrack++));
              offset = Duration.zero;
            } else {
              engine.events$.add(PositionChanged(offset));
            }
          }
        },
      );
    }

    test(
      'plays tracks back to back to the total with no interruption',
      () async {
        final engine = _Engine();

        final result = await run(engine, total: const Duration(minutes: 12));

        expect(
          result.played,
          greaterThanOrEqualTo(const Duration(minutes: 12)),
        );
        expect(result.interruptions, 0);
        expect(
          result.longestGap,
          lessThanOrEqualTo(const Duration(seconds: 1)),
        );
        expect(engine.played, [0]);
        expect(engine.queued, [
          2,
          3,
        ], reason: 'the successor of each ended track');
        expect(engine.stopped, isTrue);
        expect(result.samples.length, greaterThanOrEqualTo(12));
      },
    );

    test('records the memory of the process at each look', () async {
      final engine = _Engine();
      const mb = 1024 * 1024;

      final result = await run(
        engine,
        total: const Duration(minutes: 3),
        memory: [100 * mb, 110 * mb, 120 * mb, 130 * mb, 140 * mb],
      );

      expect(result.samples.first.rssBytes, 100 * mb);
      expect(
        result.samples.map((s) => s.rssBytes),
        orderedEquals([...result.samples.map((s) => s.rssBytes)]..sort()),
      );
      expect(result.samples.last.toJson()['rssMb'], greaterThan(100));
    });

    test('counts a stretch without position reports as an interruption and '
        'does not wait for ever', () async {
      final engine = _Engine();

      final result = await run(
        engine,
        total: const Duration(minutes: 10),
        silentFrom: const Duration(minutes: 3),
      );

      expect(result.interruptions, 1, reason: 'one stall is counted once');
      expect(result.played, lessThan(const Duration(minutes: 10)));
      expect(result.elapsed, lessThanOrEqualTo(const Duration(minutes: 12)));
      expect(result.longestGap, greaterThan(const Duration(minutes: 5)));
    });

    test('counts an engine failure', () async {
      final engine = _Engine();
      engine.onPlay = () =>
          engine.events$.add(const EngineFailed(EngineFailure.playback));

      final result = await run(engine, total: const Duration(minutes: 2));

      expect(result.interruptions, 1);
    });

    test(
      'counts a pause or stop that came from outside, not a resume',
      () async {
        final engine = _Engine();
        engine.onPlay = () => engine.events$
          ..add(const RemoteCommandReceived(RemotePause()))
          ..add(const RemoteCommandReceived(RemoteStop()))
          ..add(const RemoteCommandReceived(RemotePlay()));

        final result = await run(engine, total: const Duration(minutes: 2));

        expect(result.interruptions, 2);
      },
    );

    test('counts a track that could not be queued', () async {
      final engine = _Engine()..setNextError = Exception('queue');

      final result = await run(engine, total: const Duration(minutes: 6));

      expect(result.interruptions, 1);
    });
  });

  group('the synthetic tone', () {
    test('is a PCM WAV of the length asked, and is not text', () {
      final bytes = syntheticToneWav(const Duration(seconds: 3));
      final data = ByteData.sublistView(bytes);

      expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE');
      expect(data.getUint16(20, Endian.little), 1, reason: 'PCM');
      expect(data.getUint32(24, Endian.little), 8000);
      expect(data.getUint32(40, Endian.little), 3 * 8000 * 2);
      expect(bytes.length, 44 + 3 * 8000 * 2);
      expect(data.getUint32(4, Endian.little), bytes.length - 8);
      var peak = 0;
      for (var i = 44; i < bytes.length; i += 2) {
        final sample = data.getInt16(i, Endian.little).abs();
        if (sample > peak) peak = sample;
      }
      expect(peak, inInclusiveRange(1000, 5000), reason: 'audible but quiet');
    });

    test('is written to the folder it is given', () async {
      final folder = Directory.systemTemp.createTempSync('tone');
      addTearDown(() => folder.deleteSync(recursive: true));

      final file = await writeSyntheticTone(folder, const Duration(seconds: 1));

      expect(file.lengthSync(), 44 + 8000 * 2);
    });
  });

  group('the budgets', () {
    final architecture = File('docs/ARCHITECTURE.md').readAsStringSync();
    String row(String id) => architecture
        .split('\n')
        .firstWhere((line) => line.startsWith('| $id |'));
    PerfCheck check(String scenario, String metric) => perfChecks.singleWhere(
      (c) => c.scenario == scenario && c.metric == metric,
    );

    test('NF-04 is 1 s from a file and 3 s streamed', () {
      expect(row('NF-04'), contains('1 s downloaded'));
      expect(row('NF-04'), contains('3 s streamed'));
      expect(check('audio_start', 'startMs').limit, 1000);
      expect(check('audio_start_streamed', 'startMs').limit, 3000);
    });

    test('NF-09 is 60 minutes without an interruption', () {
      expect(row('NF-09'), contains('60 minutes'));
      expect(row('NF-09'), contains('without interruption'));
      expect(check('background_playback', 'playedMinutes').limit, 60);
      final none = check('background_playback', 'interruptions');
      expect(none.limit, 0);
      expect(none.everyRun, isTrue);
    });

    PerfResult result(
      String scenario,
      Map<String, num> metrics, {
      Map<String, Object?> details = const {},
    }) => PerfResult(
      scenario: scenario,
      buildMode: 'profile',
      platform: 'android',
      metrics: metrics,
      details: {'device': 'test phone', ...details},
    );

    CheckOutcome outcome(List<PerfResult> results, String scenario, String m) =>
        evaluate(results).singleWhere(
          (o) => o.check.scenario == scenario && o.check.metric == m,
        );

    test('a start of five within a second is met, over it is missed', () {
      final within = result(
        'audio_start',
        {'startMs': 999},
        details: {'repetitions': 5},
      );
      final over = result(
        'audio_start',
        {'startMs': 1001},
        details: {'repetitions': 5},
      );

      expect(outcome([within], 'audio_start', 'startMs').verdict, Verdict.met);
      expect(outcome([over], 'audio_start', 'startMs').verdict, Verdict.missed);
    });

    test('a streamed start from another network is not held to the limit', () {
      final wifi = result(
        'audio_start_streamed_other_network',
        {'startMs': 9000},
        details: {'repetitions': 5},
      );

      expect(
        outcome([wifi], 'audio_start_streamed', 'startMs').verdict,
        Verdict.notMeasured,
      );
    });

    test(
      'an hour with no interruption is met; one interruption, or 59 minutes, '
      'is missed',
      () {
        final good = result('background_playback', {
          'playedMinutes': 60.02,
          'interruptions': 0,
        });
        final broken = result('background_playback', {
          'playedMinutes': 60.02,
          'interruptions': 1,
        });
        final short = result('background_playback', {
          'playedMinutes': 59,
          'interruptions': 0,
        });

        expect(
          outcome([good], 'background_playback', 'interruptions').verdict,
          Verdict.met,
        );
        expect(
          outcome([good], 'background_playback', 'playedMinutes').verdict,
          Verdict.met,
        );
        expect(
          outcome([broken], 'background_playback', 'interruptions').verdict,
          Verdict.missed,
        );
        expect(
          outcome([short], 'background_playback', 'playedMinutes').verdict,
          Verdict.missed,
        );
      },
    );

    test('a background run that failed is a miss of both of its checks', () {
      final failed = result(
        'background_playback',
        const {},
        details: {'failed': true, 'reason': 'the engine is not active'},
      );

      for (final metric in ['playedMinutes', 'interruptions']) {
        expect(
          outcome([failed], 'background_playback', metric).verdict,
          Verdict.missed,
        );
      }
    });
  });

  group('the protocol', () {
    final readme = File('integration_test/perf/README.md').readAsStringSync();

    test('names the targets, the drivers and the figures', () {
      for (final text in [
        'audio_start_test.dart',
        'background_playback_test.dart',
        'perf_long_driver.dart',
        '1 s',
        '3 s',
        '60 minutes',
        'PERF_STREAM_URL',
        'PERF_NETWORK',
      ]) {
        expect(readme, contains(text));
      }
    });

    test('the targets live outside test/, which flutter test test reads', () {
      for (final name in [
        'integration_test/perf/audio_start_test.dart',
        'integration_test/perf/background_playback_test.dart',
      ]) {
        expect(File(name).existsSync(), isTrue, reason: name);
      }
      expect(
        Directory('test')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.contains('audio_start_test'))
            .isEmpty,
        isTrue,
      );
    });
  });
}
