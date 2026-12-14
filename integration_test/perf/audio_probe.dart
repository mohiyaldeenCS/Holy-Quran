import 'dart:async';
import 'dart:io';

import 'package:holyquran/data/services/audio_engine_service.dart';

/// `NF-04`: the time from asking [engine] to play [track] to the first
/// position the player reports past the start of the track, which is the
/// first moment the track is audible. Throws when the engine fails or nothing
/// is reported within [timeout].
///
/// The engine must be active and idle; a position left over from an earlier
/// track would be taken for the start of this one.
Future<Duration> timeToFirstSound(
  AudioEngineService engine,
  EngineTrack track, {
  Duration timeout = const Duration(seconds: 30),
}) async {
  final heard = Completer<Duration>();
  final clock = Stopwatch();
  final subscription = engine.events.listen((event) {
    if (heard.isCompleted || !clock.isRunning) return;
    switch (event) {
      case PositionChanged(:final position) when position > Duration.zero:
        heard.complete(clock.elapsed);
      case EngineFailed(:final failure):
        heard.completeError(StateError('The engine failed: $failure'));
      case _:
    }
  });
  try {
    // A failure may be reported before the request returns; it is still ours.
    final sound = heard.future.timeout(timeout)..ignore();
    clock.start();
    await engine.play(track);
    return await sound;
  } finally {
    await subscription.cancel();
  }
}

/// What one look at a long playback found.
final class PlaybackSample {
  const PlaybackSample({
    required this.elapsed,
    required this.played,
    required this.rssBytes,
  });

  /// Wall-clock time since playback began.
  final Duration elapsed;

  /// Audio the player has actually played.
  final Duration played;

  /// The process's resident memory, native and Dart.
  final int rssBytes;

  Map<String, Object> toJson() => {
    'elapsedS': elapsed.inSeconds,
    'playedS': played.inSeconds,
    'rssMb': rssBytes ~/ (1024 * 1024),
  };
}

/// What a long playback did.
final class BackgroundPlayback {
  const BackgroundPlayback({
    required this.played,
    required this.elapsed,
    required this.interruptions,
    required this.longestGap,
    required this.samples,
  });

  final Duration played;
  final Duration elapsed;

  /// Stops of the audio that nobody asked for: an engine failure, a pause or
  /// stop that came from outside, a track that could not be queued, and a
  /// stretch longer than the allowed silence without a reported position.
  final int interruptions;

  /// The longest stretch between two position reports.
  final Duration longestGap;

  final List<PlaybackSample> samples;
}

int _processMemory() => ProcessInfo.currentRss;

/// `NF-09`: plays one track after another, with no gap, until [total] of audio
/// has been played, and looks at it every [interval]: how much has played and
/// how much memory the process holds. The harness never pauses, so anything
/// that stops the audio is an interruption.
///
/// [track] makes the track of an index (its id is the index) and each lasts
/// [trackLength]. The player holds the current track and the next, as the
/// player repository leaves it, so the successor of a track that ended is set
/// as soon as the end is reported. Playback that falls behind [total] by more
/// than a tenth stops being waited for: the run ends short, which misses the
/// check, instead of waiting for ever.
Future<BackgroundPlayback> playInBackground(
  AudioEngineService engine, {
  required EngineTrack Function(int index) track,
  required Duration trackLength,
  required Duration total,
  Duration interval = const Duration(minutes: 1),
  Duration allowedSilence = const Duration(seconds: 5),
  DateTime Function() now = DateTime.now,
  Future<void> Function(Duration) wait = _delay,
  int Function() memory = _processMemory,
  void Function(PlaybackSample sample)? onSample,
}) async {
  var completed = Duration.zero;
  var position = Duration.zero;
  var interruptions = 0;
  var longestGap = Duration.zero;
  var silent = false;
  DateTime? lastReport;
  final started = now();

  Duration played() => completed + position;

  void lookAtGap() {
    final last = lastReport;
    if (last == null) return;
    final gap = now().difference(last);
    if (gap > longestGap) longestGap = gap;
    if (gap > allowedSilence && !silent) {
      silent = true;
      interruptions++;
    }
  }

  final subscription = engine.events.listen((event) {
    switch (event) {
      case PositionChanged(position: final reported):
        lookAtGap();
        silent = false;
        lastReport = now();
        position = reported;
      case TrackEnded(:final id):
        lookAtGap();
        silent = false;
        lastReport = now();
        completed += trackLength;
        position = Duration.zero;
        unawaited(
          engine.setNext(track(id + 2)).catchError((Object _) {
            interruptions++;
          }),
        );
      case EngineFailed():
        interruptions++;
      case RemoteCommandReceived(command: RemotePause() || RemoteStop()):
        interruptions++;
      case _:
    }
  });

  final samples = <PlaybackSample>[];
  void look() {
    final sample = PlaybackSample(
      elapsed: now().difference(started),
      played: played(),
      rssBytes: memory(),
    );
    samples.add(sample);
    onSample?.call(sample);
  }

  try {
    look();
    await engine.play(track(0), next: track(1));
    final give = total + total ~/ 10;
    while (played() < total && now().difference(started) < give) {
      final remaining = total - played();
      await wait(
        remaining < interval
            ? remaining + const Duration(seconds: 1)
            : interval,
      );
      lookAtGap();
      look();
    }
    await engine.stop();
  } finally {
    await subscription.cancel();
  }
  return BackgroundPlayback(
    played: played(),
    elapsed: now().difference(started),
    interruptions: interruptions,
    longestGap: longestGap,
    samples: samples,
  );
}

Future<void> _delay(Duration duration) => Future<void>.delayed(duration);
