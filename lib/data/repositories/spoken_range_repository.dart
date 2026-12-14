import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../domain/models/playback_segment.dart';
import '../../domain/models/player_state.dart';
import '../../domain/models/quran_address.dart';
import '../../domain/models/spoken_range.dart';
import '../../domain/models/word_segment.dart';
import '../../utils/result.dart';
import 'player_repository.dart';
import 'word_timing_repository.dart';

/// The words the recitation speaks now (`SY-02`, `SY-04`, D-221 (4)): the
/// segment of the playing ayah's word timing with `start <= position < end`,
/// the position being the player's in the ayah's file. Null when nothing is
/// spoken: between segments, when the recitation has no word timing or the
/// ayah's was dropped, outside an ayah's own file (a basmala, an isti'adha,
/// a silence, a surah file), and once playback stops. A pause keeps the
/// range of the paused position.
abstract interface class SpokenRangeRepository
    implements ValueListenable<SpokenRange?> {}

/// [SpokenRangeRepository] over the app's player and the word timing.
///
/// Every position the player reports places the range; between reports, a
/// timer moves it at the next segment boundary, in real time divided by the
/// playback speed, so it follows the speed (`SY-04`) and does not wait for
/// the next report. [elapsed] reads a clock that only moves forward; tests
/// give fake time.
final class PlayerSpokenRangeRepository extends ChangeNotifier
    implements SpokenRangeRepository {
  PlayerSpokenRangeRepository({
    required this._player,
    required this._timing,
    Duration Function()? elapsed,
  }) : _elapsed = elapsed ?? _stopwatch() {
    _player.addListener(_onPlayer);
    _timing.addListener(_onTiming);
    _onPlayer();
  }

  final PlayerRepository _player;
  final WordTimingRepository _timing;
  final Duration Function() _elapsed;

  SpokenRange? _value;

  /// The recitation and ayah whose timing [_segments] holds.
  (String, QuranAddress)? _ayah;
  List<WordSegment> _segments = const [];
  int _loads = 0;

  // The last report placed: the player's segment, its position, whether it
  // moves, and at which speed; and the position the range is placed at, a
  // boundary the timer reached since, and when it was placed there.
  PlaybackSegment? _segment;
  Duration _reported = Duration.zero;
  bool _moving = false;
  PlaybackSpeed _speed = PlaybackSpeed.normal;
  Duration _at = Duration.zero;
  Duration _placedAt = Duration.zero;
  Timer? _boundary;
  bool _disposed = false;

  @override
  SpokenRange? get value => _value;

  void _onPlayer() {
    final state = _player.state;
    final ayah = _timedAyah(state);
    final moving = state.playing && !state.buffering;
    final changed = ayah != _ayah;
    if (changed) {
      _ayah = ayah;
      _segments = const [];
      if (ayah != null) unawaited(_load(ayah));
    }
    final sameReport =
        !changed &&
        identical(state.segment, _segment) &&
        state.position == _reported;
    if (sameReport && moving == _moving && state.speed == _speed) return;
    // A change of speed or of buffering brings no new position: the range
    // goes on from where the timer took it, by the time played since.
    final position = sameReport ? _playedTo() : state.position;
    _segment = state.segment;
    _reported = state.position;
    _moving = moving;
    _speed = state.speed;
    _place(position);
  }

  /// Where the player is now by the clock, from the last placed position.
  Duration _playedTo() =>
      _moving ? _at + (_elapsed() - _placedAt) * _speed.factor : _at;

  // The catalogue or the installed packs changed: the timing is read again,
  // and the range kept until it is.
  void _onTiming() {
    if (_ayah case final ayah?) unawaited(_load(ayah));
  }

  Future<void> _load((String, QuranAddress) ayah) async {
    final load = ++_loads;
    final result = await _timing.segments(ayah.$1, ayah.$2);
    if (_disposed || load != _loads || ayah != _ayah) return;
    final segments = switch (result) {
      Ok(:final value) => value,
      Failure() => const <WordSegment>[],
    };
    if (listEquals(segments, _segments)) return;
    _segments = segments;
    // A first read verifies the whole pack and may take hundreds of ms: the
    // player has moved on meanwhile.
    _place(_playedTo());
  }

  /// Places the range at [position] and, while the player moves, sets the
  /// timer that places it at the next boundary.
  void _place(Duration position) {
    _boundary?.cancel();
    _boundary = null;
    _at = position;
    _placedAt = _elapsed();
    final ayah = _ayah;
    final spoken = ayah == null ? null : segmentAt(_segments, position);
    _set(
      spoken == null
          ? null
          : SpokenRange(
              ayah: ayah!.$2,
              firstWord: spoken.firstWord,
              lastWord: spoken.lastWord,
            ),
    );
    if (!_moving) return;
    final next = nextChangeAfter(_segments, position);
    if (next == null) return;
    _boundary = Timer(
      (next - position) * (1 / _speed.factor),
      () => _place(next),
    );
  }

  void _set(SpokenRange? value) {
    if (value == _value) return;
    _value = value;
    notifyListeners();
  }

  /// The recitation and ayah of the player's segment when it is an ayah
  /// played from its own file, whose times the word timing gives; null
  /// otherwise.
  static (String, QuranAddress)? _timedAyah(PlayerState state) {
    final plan = state.plan;
    final segment = state.segment;
    if (plan == null ||
        segment == null ||
        state.stopReason != null ||
        state.inSilence ||
        segment.kind != SegmentKind.ayah ||
        segment.source is! AyahFile) {
      return null;
    }
    return (plan.recitation.id, segment.address.ayahAddress);
  }

  static Duration Function() _stopwatch() {
    final stopwatch = Stopwatch()..start();
    return () => stopwatch.elapsed;
  }

  @override
  void dispose() {
    _disposed = true;
    _boundary?.cancel();
    _player.removeListener(_onPlayer);
    _timing.removeListener(_onTiming);
    super.dispose();
  }
}
