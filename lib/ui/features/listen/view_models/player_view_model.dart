import 'package:flutter/foundation.dart';

import 'package:holyquran/data/repositories/player_repository.dart';
import 'package:holyquran/data/repositories/quran_index_repository.dart';
import 'package:holyquran/domain/models/playback_range.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/domain/models/quran_address.dart';
import 'package:holyquran/domain/models/surah_info.dart';

/// The app-wide player as the full player and the mini player show it
/// (`AU-05`, `AU-06`). The repository runs every action in turn, so the
/// actions are plain calls rather than commands that drop a second tap; a
/// failure is reported, and the player's state says what the listener
/// sees.
final class PlayerViewModel extends ChangeNotifier {
  PlayerViewModel({required this._player, required this._index}) {
    _player.addListener(notifyListeners);
  }

  final PlayerRepository _player;
  final QuranIndexRepository _index;

  PlayerState get _state => _player.state;

  /// A plan is loaded and has not stopped, playing or paused: the only time
  /// the mini player shows (PRD §8.21, the acceptance criterion of `LV`).
  bool get active => _state.plan != null && _state.stopReason == null;

  bool get hasPlan => _state.plan != null;

  bool get playing => _state.playing;

  String? get reciter => _state.plan?.recitation.reciter;

  String? get style => _state.plan?.recitation.style;

  // The segment, not PlayerState.ayah: that keeps the last plan's ayah until
  // the new plan reaches an ayah of its own, as a plan of whole surahs never
  // does, and would name the wrong surah. The player sets an ayah only after
  // the segment that holds it, so there is none without a segment.
  QuranAddress? get _ayah => _state.segment?.address;

  SurahInfo? get surah => switch (_ayah) {
    final ayah? =>
      _index.surahs.where((info) => info.number == ayah.surah).firstOrNull,
    null => null,
  };

  /// The ayah heard, when the plan knows its ayat; a recitation served as
  /// whole surahs without timing data does not (D-112).
  int? get ayah => _state.plan?.hasAyahBoundaries ?? false ? _ayah?.ayah : null;

  int? get page => switch ((_ayah, surah)) {
    (final ayah?, _?) => _index.positionOf(ayah).page,
    _ => null,
  };

  /// Why playback cannot go on; the repository clears it when playback
  /// resumes or a new plan starts.
  PlayerError? get error => _state.error;

  PlaybackSpeed get speed => _state.speed;

  /// How far the segment has played, from 0 to 1; null when its length is
  /// not known: an ayah's own file before the engine reports its length,
  /// and every segment but such a file or a clip of a surah file (D-245).
  double? get progress => switch (_state.seekLength) {
    final length? when length > Duration.zero =>
      (_state.position.inMicroseconds / length.inMicroseconds).clamp(0.0, 1.0),
    _ => null,
  };

  /// Whether a seek can be asked for now (D-245); the track shows but does
  /// not move while it cannot.
  bool get seekable => _state.seekable;

  /// The time heard within the segment, when its length is known.
  Duration? get elapsed => switch (_state.seekLength) {
    _? => _state.seekTarget(_state.position),
    null => null,
  };

  /// The segment's length, when it is known.
  Duration? get total => _state.seekLength;

  bool get buffering => _state.buffering;

  /// Which hearing of its repeat unit is heard, of how many, while each
  /// unit is heard a set number of times over once (`AU-09`). A repeat
  /// without end has no total (D-204, D-252).
  ({int current, int? total})? get hearing =>
      switch ((_state.repeat, _state.repeatCount, _state.repeatUnlimited)) {
        (final current?, final total?, _) when total > 1 => (
          current: current,
          total: total,
        ),
        (final current?, null, true) => (current: current, total: null),
        _ => null,
      };

  /// What the plan playing covers; the panel's range chip names it.
  PlaybackRange? get range => _state.plan?.range;

  /// The repeat count when each unit is heard more than once.
  int? get repeatCount => switch (_state.plan?.repeat.count) {
    final count? when count > 1 => count,
    _ => null,
  };

  /// The repeat has no end (`AU-09`, D-204): a plan exists and its count is
  /// null.
  bool get repeatUnlimited => switch (_state.plan) {
    final plan? => plan.repeat.isUnlimited,
    null => false,
  };

  /// The silence after each ayah in whole seconds, when there is one.
  int? get silenceSeconds => switch (_state.plan?.silence.inSeconds) {
    final seconds? when seconds > 0 => seconds,
    _ => null,
  };

  Future<void> playPause() => _run(playing ? _player.pause : _player.resume);

  Future<void> nextAyah() => _run(_player.nextAyah);

  Future<void> previousAyah() => _run(_player.previousAyah);

  Future<void> stop() => _run(_player.stop);

  Future<void> nextSurah() => _run(_player.nextSurah);

  Future<void> previousSurah() => _run(_player.previousSurah);

  /// Moves to [fraction] of the segment, from 0 to 1, while it is
  /// [seekable].
  Future<void> seekTo(double fraction) async {
    final length = _state.seekLength;
    if (!seekable || length == null) return;
    await _run(() => _player.seek(length * fraction.clamp(0.0, 1.0)));
  }

  /// Moves by [step], forward or, when negative, back, within the segment
  /// while it is [seekable].
  Future<void> seekBy(Duration step) async {
    if (!seekable) return;
    final target = _state.seekTarget(_state.position + step);
    await _run(() => _player.seek(target));
  }

  /// One step faster, and from the fastest back to the slowest (`AU-06`).
  Future<void> nextSpeed() => _run(
    () => _player.setSpeed(
      speed.isFastest ? PlaybackSpeed.all.first : speed.faster,
    ),
  );

  // The views call these without awaiting them.
  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } on Exception catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(exception: error, stack: stack, library: 'player'),
      );
    }
  }

  @override
  void dispose() {
    _player.removeListener(notifyListeners);
    super.dispose();
  }
}
