import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:holyquran/data/services/audio_engine_service.dart';

import 'audio_probe.dart';
import 'perf_binding.dart';
import 'perf_result.dart';
import 'perf_run.dart';
import 'synthetic_audio.dart';

/// Starts of the downloaded track after the first. The first is reported
/// beside them, since it includes the session's activation.
const audioStartRepetitions = 5;

const _toneLength = Duration(minutes: 5);
const _settle = Duration(milliseconds: 500);

/// A mobile-data run is the only one `NF-04`'s streamed limit counts for, so
/// the target says which network the phone is on.
const perfNetwork = String.fromEnvironment('PERF_NETWORK');

/// The scenario a streamed start is published as.
const streamedScenario = perfNetwork == 'mobile'
    ? 'audio_start_streamed'
    : 'audio_start_streamed_other_network';

/// An audio file on a server, to stream: `--dart-define=PERF_STREAM_URL=...`.
/// Not a recitation; any file the person hosts will do.
const perfStreamUrl = String.fromEnvironment('PERF_STREAM_URL');

/// How long the background scenario plays, in minutes; the budget is 60.
const perfBackgroundMinutes = int.fromEnvironment(
  'PERF_BACKGROUND_MINUTES',
  defaultValue: 60,
);

num _round(num value, [int places = 1]) =>
    num.parse(value.toStringAsFixed(places));

num _megabytes(int bytes) => _round(bytes / (1024 * 1024));

/// The track the downloaded scenarios play: a tone in a file of the device's
/// temporary folder, as a downloaded recitation is a file on the device.
Future<EngineTrack> toneTrack(Directory folder, {int id = 0}) async {
  final file = await writeSyntheticTone(folder, _toneLength);
  return EngineTrack(id: id, uri: file.uri, streamed: false);
}

/// `NF-04`, downloaded: [audioStartRepetitions] starts of a track from a
/// file, each from a stopped player. The median of them is the figure; the
/// first start of the session, with the activation of the media session in
/// it, is `firstStartMs` and informative.
Future<PerfResult> audioStart(
  WidgetTester tester,
  AudioEngineService engine,
  EngineTrack track,
) async {
  final first = Stopwatch()..start();
  await engine.activate();
  final activationMs = millis(first.elapsed);
  final starts = await _starts(engine, track, audioStartRepetitions);
  return _startResult(tester, 'audio_start', starts, {
    'activationMs': _round(activationMs),
    'source': 'file',
  });
}

/// `NF-04`, streamed: the same, over [url]. The result is the scenario that
/// carries the limit only when the phone says it is on mobile data.
Future<PerfResult> audioStartStreamed(
  WidgetTester tester,
  AudioEngineService engine,
  Uri url,
) async {
  await engine.activate();
  final starts = await _starts(
    engine,
    EngineTrack(id: 0, uri: url, streamed: true),
    audioStartRepetitions,
  );
  return _startResult(tester, streamedScenario, starts, {
    'source': 'network',
    'network': perfNetwork,
    'host': url.host,
  });
}

Future<List<double>> _starts(
  AudioEngineService engine,
  EngineTrack track,
  int count,
) async {
  final starts = <double>[];
  for (var i = 0; i < count; i++) {
    final start = await timeToFirstSound(engine, track);
    starts.add(millis(start));
    await engine.stop();
    await Future<void>.delayed(_settle);
  }
  return starts;
}

PerfResult _startResult(
  WidgetTester tester,
  String scenario,
  List<double> starts,
  Map<String, Object?> details,
) {
  final sorted = [...starts]..sort();
  final median = sorted.length.isOdd
      ? sorted[sorted.length ~/ 2]
      : (sorted[sorted.length ~/ 2 - 1] + sorted[sorted.length ~/ 2]) / 2;
  return resultOf(
    tester,
    scenario,
    {
      'startMs': _round(median),
      'worstStartMs': _round(sorted.last),
      'firstStartMs': _round(starts.first),
    },
    {
      ...details,
      'repetitions': starts.length,
      'startsMs': starts.map(_round).toList(),
    },
  );
}

/// `NF-09`: [perfBackgroundMinutes] of tone, played back to back from one
/// track, while the phone's screen is locked. Memory is recorded, not judged:
/// the PRD sets no limit for it.
Future<PerfResult> backgroundPlayback(
  WidgetTester tester,
  AudioEngineService engine,
  EngineTrack track, {
  Duration? total,
  Duration interval = const Duration(minutes: 1),
}) async {
  final length = total ?? const Duration(minutes: perfBackgroundMinutes);
  await engine.activate();
  debugPrint('NF-09 playing $length: lock the screen now (README, "Audio")');
  final run = await playInBackground(
    engine,
    track: (index) => EngineTrack(id: index, uri: track.uri, streamed: false),
    trackLength: _toneLength,
    total: length,
    interval: interval,
    onSample: (sample) => debugPrint(
      'NF-09 ${sample.elapsed.inMinutes} min: '
      'played ${sample.played.inSeconds} s, '
      'memory ${sample.rssBytes ~/ (1024 * 1024)} MB',
    ),
  );
  final memory = [for (final sample in run.samples) sample.rssBytes];
  return resultOf(
    tester,
    'background_playback',
    {
      'playedMinutes': _round(run.played.inSeconds / 60, 2),
      'wallMinutes': _round(run.elapsed.inSeconds / 60, 2),
      'interruptions': run.interruptions,
      'longestGapMs': run.longestGap.inMilliseconds,
      'rssStartMb': _megabytes(memory.first),
      'rssEndMb': _megabytes(memory.last),
      'rssPeakMb': _megabytes(memory.reduce((a, b) => a > b ? a : b)),
      'rssGrowthMb': _megabytes(memory.last - memory.first),
    },
    {
      'requestedMinutes': length.inMinutes,
      'intervalS': interval.inSeconds,
      'samples': [for (final sample in run.samples) sample.toJson()],
    },
  );
}

/// Runs [run] and publishes what it returns. A run that ends in an error
/// publishes a failed result for each of [scenarios] first and lets the error
/// go on, as `runPerf` does (D-157).
Future<void> runAudioPerf(
  WidgetTester tester, {
  required List<String> scenarios,
  required Future<List<PerfResult>> Function() run,
}) async {
  try {
    (await run()).forEach(publish);
  } catch (error) {
    final reason = '$error';
    for (final scenario in scenarios) {
      publish(
        resultOf(tester, scenario, const {}, {
          'failed': true,
          'reason': reason.length > 300 ? reason.substring(0, 300) : reason,
        }),
      );
    }
    rethrow;
  }
}
