import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:holyquran/data/services/audio_engine_service.dart';
import 'package:holyquran/domain/models/pack_text.dart';
import 'package:holyquran/domain/models/playback_plan.dart';
import 'package:holyquran/domain/models/playback_rules.dart';
import 'package:holyquran/domain/models/playback_segment.dart';
import 'package:holyquran/domain/models/player_state.dart';
import 'package:holyquran/domain/models/recitation.dart';
import 'package:holyquran/domain/models/sleep_timer.dart';
import 'package:holyquran/domain/models/stop_after.dart';
import 'package:holyquran/domain/models/word_clip.dart';
import 'package:holyquran/domain/models/word_clip_state.dart';

/// Where a recitation's file is played from: its verified download, or its
/// address on the network when its rights record allows streaming.
typedef LocatedAudio = ({Uri uri, bool streamed});

/// Finds the file behind a segment of a plan; null when the recitation
/// offers none that may be played. Throws [AudioUnavailable] when the file
/// is there but cannot be had now.
typedef RecitationFileLocator = Future<LocatedAudio?> Function(
  Recitation recitation,
  PlaybackSource source,
);

/// A file that a [RecitationFileLocator] cannot give now, though the
/// recitation has it, with what the player shows for it: its pack could not
/// be installed, for want of a connection or for another reason.
final class AudioUnavailable implements Exception {
  const AudioUnavailable(this.error);

  final PlayerError error;

  @override
  String toString() => 'AudioUnavailable($error)';
}

/// A surah's name from the base pack, or null when it cannot be read.
typedef SurahNameLookup = Future<PackText?> Function(int surah);

/// The app-wide player (D-111): it runs a [PlaybackPlan] with its rules and
/// holds the state that the mini player, full player and reader read.
/// Listeners hear of every change.
abstract class PlayerRepository extends ChangeNotifier {
  PlayerState get state;

  SleepTimer? get sleepTimer;

  StopAfter? get stopAfter;

  /// Time left on a [SleepAfter].
  Duration? get sleepRemaining;

  /// Plays [plan] from its segment [startAt] in place of what is playing.
  /// The sleep timer and stop-after carry over where [plan] supports them.
  ///
  /// When that segment is an ayah, from its own file or a clip of a surah
  /// file, or a whole surah file, it starts at [from] within it, in media
  /// time, as listening that goes on does: the segment, its hearing and its
  /// ayah are those of a start at 0. [from] is held within the clip, or
  /// within the file once the engine reports its length; held at the end, it
  /// ends the segment as a seek to the end does (D-245). For a basmala or an
  /// isti'adha, [from] is ignored.
  Future<void> play(
    PlaybackPlan plan, {
    int startAt = 0,
    Duration from = Duration.zero,
  });

  Future<void> pause();

  /// Goes on from where playback paused, stopped, failed to start or lost
  /// its connection.
  Future<void> resume();

  Future<void> stop();

  /// Within the current segment's file, in media time whatever the speed,
  /// held within 0 and [PlayerState.seekLength]. The segment, its hearing
  /// and the rules are kept; a seek to the end ends the file as if it had
  /// played to it. It applies only to the file playing when it is asked
  /// for, and only while [PlayerState.seekable]: otherwise, as in a
  /// silence, once stopped, after a failure, while the file is still being
  /// looked for or before an ayah file's length is known, nothing happens
  /// (D-245). A seek from the lock screen follows the same rule.
  Future<void> seek(Duration position);

  Future<void> nextAyah();

  Future<void> previousAyah();

  Future<void> nextSurah();

  Future<void> previousSurah();

  Future<void> setSpeed(PlaybackSpeed speed);

  /// Fails with a [StateError] when nothing is playing and an
  /// [ArgumentError] when the plan has no boundary for [timer].
  Future<void> setSleepTimer(SleepTimer? timer);

  /// Fails as [setSleepTimer] does.
  Future<void> setStopAfter(StopAfter? stopAfter);

  /// The last word clip asked for and how it went; null before any.
  WordClipState? get clip;

  /// Plays [clip] (`AU-20`, D-243 (7)): the stretch of the ayah's own file in
  /// its recitation, from its start to its end, from the device when the file
  /// is there and as the player streams otherwise. A recitation playing is
  /// paused first, and is otherwise left as it is: its plan, queue, repeat,
  /// silence and position stay, and the listening position is not touched, so
  /// [resume] goes on from where it paused. A clip replaces the one playing,
  /// and [clip] says how it ends. Playing, resuming or starting a recitation
  /// ends a clip.
  Future<void> playClip(WordClip clip);

  /// Ends the clip playing, if any; [clip] then reads ended.
  Future<void> stopClip();

  /// Adds [plan] at the end of the queue (`AU-17`).
  void enqueue(PlaybackPlan plan);

  /// Moves the queued plan at [from] to [to]; both are indexes before the
  /// move.
  void moveInQueue(int from, int to);

  void removeFromQueue(int index);
}

/// [PlayerRepository] over an [AudioEngineService].
final class EnginePlayerRepository extends PlayerRepository {
  EnginePlayerRepository({
    required this._engine,
    required this._locate,
    required this._surahName,
    this._now = DateTime.now,
  }) {
    _events = _engine.events.listen(
      (event) => unawaited(switch (event) {
        RemoteCommandReceived(command: RemoteSeek(:final position)) => seek(
          position,
        ),
        _ => _serially(() => _onEngine(event), replaces: _replaces(event)),
      }),
    );
  }

  /// How long the sleep timer fades playback out (`AU-07`); the PRD gives
  /// no length.
  static const sleepFade = Duration(seconds: 8);
  static const _fadeSteps = 16;

  final AudioEngineService _engine;
  final RecitationFileLocator _locate;
  final SurahNameLookup _surahName;
  final DateTime Function() _now;
  late final StreamSubscription<EngineEvent> _events;

  PlayerState _state = PlayerState.idle;
  PlaybackRules? _rules;
  bool _activated = false;
  bool _failed = false;
  bool _disposed = false;
  int _serial = 0;
  int _trackIds = 0;
  int? _playingTrack;
  WordClipState? _clip;

  /// Counts the clips asked for, so that one replaced while it waited for its
  /// file does not play; and the engine track of the clip playing.
  int _clipsAsked = 0;
  int? _clipTrack;

  /// The lengths the engine reported, by track, for the playing track and
  /// those loaded after it.
  final _lengths = <int, Duration>{};

  /// A track started inside its file before its length was known, and where.
  ({int track, Duration offset})? _startedAt;
  _Preload? _preload;
  _Preload? _engineAhead;
  int? _announcedSurah;
  Timer? _silenceTimer;
  DateTime? _silenceEnds;
  Duration? _silenceLeft;
  Timer? _sleepAlarm;
  Timer? _fade;
  int _fadeRun = 0;
  bool _volumeLowered = false;
  Future<void> _tail = Future.value();

  /// Counts the commands that replace what is starting; the action running
  /// was asked for at [_runningAsked].
  int _asked = 0;
  int _runningAsked = 0;

  /// Completes to end the wait for the file of the segment starting.
  Completer<void>? _interrupt;

  @override
  PlayerState get state => _state;

  @override
  SleepTimer? get sleepTimer => _rules?.sleepTimer;

  @override
  StopAfter? get stopAfter => _rules?.stopAfter;

  @override
  Duration? get sleepRemaining => _rules?.sleepRemaining;

  @override
  Future<void> play(
    PlaybackPlan plan, {
    int startAt = 0,
    Duration from = Duration.zero,
  }) => _serially(() => _start(plan, startAt, from: from), replaces: true);

  @override
  WordClipState? get clip => _clip;

  /// The state shows the clip as playing at once, before its file is found,
  /// and what the engine reports of the clip that it replaces no longer
  /// counts.
  @override
  Future<void> playClip(WordClip clip) {
    final asked = ++_clipsAsked;
    _clipTrack = null;
    _setClip(WordClipState(clip, WordClipStatus.playing));
    return _serially(() => _playClip(clip, asked), replaces: true);
  }

  @override
  Future<void> stopClip() {
    _clipsAsked++;
    _clipTrack = null;
    return _serially(_endClip);
  }

  @override
  Future<void> pause() => _serially(_pause, replaces: true);

  @override
  Future<void> resume() => _serially(_resume);

  @override
  Future<void> stop() =>
      _serially(() => _handle(const UserStopped()), replaces: true);

  /// The track is taken when the seek is asked for, so that a seek asked
  /// for while a file is looked for, or before an end is handled, does not
  /// reach the file that follows.
  @override
  Future<void> seek(Duration position) {
    final track = _playingTrack;
    return _serially(() => _seek(position, track));
  }

  @override
  Future<void> nextAyah() => _serially(_nextAyah, replaces: true);

  @override
  Future<void> previousAyah() => _serially(_previousAyah, replaces: true);

  @override
  Future<void> nextSurah() => _serially(
    () => _jumpForward((s, current) => s.address.surah != current.surah),
    replaces: true,
  );

  @override
  Future<void> previousSurah() =>
      _serially(() => _jumpBack((s) => s.address.surah), replaces: true);

  @override
  Future<void> setSpeed(PlaybackSpeed speed) => _serially(() async {
    await _engine.setSpeed(speed.factor);
    _update(_state.copyWith(speed: speed));
  });

  @override
  Future<void> setSleepTimer(SleepTimer? timer) => _serially(() async {
    _running.sleepTimer = timer;
    _armSleepAlarm();
    notifyListeners();
    await _refreshNext();
  });

  @override
  Future<void> setStopAfter(StopAfter? stopAfter) => _serially(() async {
    _running.stopAfter = stopAfter;
    notifyListeners();
    await _refreshNext();
  });

  @override
  void enqueue(PlaybackPlan plan) =>
      _update(_state.copyWith(queue: [..._state.queue, plan]));

  @override
  void moveInQueue(int from, int to) {
    final queue = [..._state.queue];
    RangeError.checkValidIndex(to, queue, 'to');
    queue.insert(to, queue.removeAt(from));
    _update(_state.copyWith(queue: queue));
  }

  @override
  void removeFromQueue(int index) =>
      _update(_state.copyWith(queue: [..._state.queue]..removeAt(index)));

  /// Ends a wait for a file in progress, so that nothing follows disposal.
  @override
  void dispose() {
    _disposed = true;
    _interrupt?.complete();
    _interrupt = null;
    _cancelSilence();
    _sleepAlarm?.cancel();
    _fade?.cancel();
    unawaited(_events.cancel());
    super.dispose();
  }

  /// A command from the system's media controls that, like its button in
  /// the app, replaces what is starting.
  static bool _replaces(EngineEvent event) => switch (event) {
    RemoteCommandReceived(
      command: RemotePause() ||
          RemoteStop() ||
          RemoteNext() ||
          RemotePrevious(),
    ) =>
      true,
    _ => false,
  };

  PlaybackRules get _running => switch (_rules) {
    final rules? when !rules.isStopped => rules,
    _ => throw StateError('nothing is playing'),
  };

  /// Runs [action] after every earlier one, so that engine events and
  /// commands never interleave. An action that [replaces] what is starting
  /// first ends an earlier one's wait for a file, which may be a pack
  /// installing (D-224), so that it does not wait behind it.
  Future<void> _serially(
    Future<void> Function() action, {
    bool replaces = false,
  }) {
    if (replaces) {
      _asked++;
      _interrupt?.complete();
      _interrupt = null;
    }
    final asked = _asked;
    final done = _tail.then((_) {
      _runningAsked = asked;
      return action();
    });
    _tail = done.catchError((Object _) {});
    return done;
  }

  void _update(PlayerState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  void _setClip(WordClipState? next) {
    if (_disposed) return;
    _clip = next;
    notifyListeners();
  }

  /// A recitation that is playing is paused; nothing else of it changes. A
  /// file wait of a recitation starting is ended, as a pause ends it.
  Future<void> _playClip(WordClip clip, int asked) async {
    if (asked != _clipsAsked) return;
    await _pause();
    final LocatedAudio? located;
    try {
      located = await _locate(clip.recitation, AyahFile(clip.ayah));
    } on AudioUnavailable catch (unavailable) {
      return _clipFailed(clip, asked, unavailable.error);
    }
    if (asked != _clipsAsked || _disposed) return;
    if (located == null) {
      return _clipFailed(clip, asked, PlayerError.fileMissing);
    }
    final track = EngineTrack(
      id: ++_trackIds,
      uri: located.uri,
      streamed: located.streamed,
      start: clip.start,
      end: clip.end,
    );
    _clipTrack = track.id;
    await _engine.playClip(track);
  }

  void _clipFailed(WordClip clip, int asked, PlayerError error) {
    if (asked != _clipsAsked) return;
    _setClip(WordClipState(clip, WordClipStatus.failed, error: error));
  }

  bool get _clipPlaying => _clip?.status == WordClipStatus.playing;

  /// Silences the clip, when one is playing.
  Future<void> _endClip() async {
    final current = _clip;
    if (current == null || current.status != WordClipStatus.playing) return;
    _clipsAsked++;
    _clipTrack = null;
    await _engine.stopClip();
    _setClip(WordClipState(current.clip, WordClipStatus.ended));
  }

  /// A plan that starts [paused] readies its first segment for [resume].
  Future<void> _start(
    PlaybackPlan plan,
    int startAt, {
    Duration from = Duration.zero,
    bool paused = false,
  }) async {
    if (_clipPlaying) await _endClip();
    final rules =
        _rules?.handOver(plan, startAt: startAt) ??
        PlaybackRules(plan, clock: _now, startAt: startAt);
    _cancelSilence();
    await _cancelFade();
    _rules = rules;
    _announcedSurah = null;
    _failed = false;
    _preload = null;
    _engineAhead = null;
    _playingTrack = null;
    _armSleepAlarm();
    _update(
      _state.copyWith(
        plan: plan,
        position: Duration.zero,
        repeat: () => null,
        inSilence: false,
        stopReason: () => null,
        error: () => null,
      ),
    );
    if (!_activated) {
      try {
        await _engine.activate();
      } on Exception {
        _rules = null;
        _update(
          _state.copyWith(
            playing: false,
            error: () => PlayerError.playbackFailed,
          ),
        );
        return;
      }
      _activated = true;
    }
    await _apply(rules.start(), paused: paused, from: from);
  }

  /// [paused] when the user paused while the end that [input] reports was
  /// on its way: what follows starts paused.
  Future<void> _handle(PlaybackInput input, {bool paused = false}) async {
    final rules = _rules;
    if (rules == null) return;
    await _apply(rules.handle(input), paused: paused);
  }

  /// [from] is where the segment that [outputs] start begins, as [play]
  /// says.
  Future<void> _apply(
    List<PlaybackOutput> outputs, {
    bool paused = false,
    Duration from = Duration.zero,
  }) async {
    for (final output in outputs) {
      switch (output) {
        case SegmentStarted(:final segment, :final index, :final serial):
          await _segmentStarted(
            segment,
            index,
            serial,
            paused: paused,
            from: _startWithin(segment, from),
          );
        case AyahStarted(:final ayah):
          _update(_state.copyWith(ayah: ayah));
        case SilenceStarted(:final duration):
          await _startSilence(duration);
        case PlaybackStopped(:final reason, :final fade):
          await _stopped(reason, fade: fade, paused: paused);
      }
    }
  }

  /// A segment that starts [paused] is readied for [resume] without
  /// playing, at its start.
  Future<void> _segmentStarted(
    PlaybackSegment segment,
    int index,
    int serial, {
    bool paused = false,
    Duration from = Duration.zero,
  }) async {
    _serial = serial;
    _cancelSilence();
    _update(
      _state.copyWith(
        segment: segment,
        segmentIndex: index,
        position: from,
        fileDuration: () => null,
        repeat: () => _hearingOf(segment),
        playing: !paused,
        inSilence: false,
      ),
    );
    final ahead = _engineAhead;
    _engineAhead = null;
    _preload = null;
    if (ahead != null && identical(ahead.segment, segment)) {
      _playTrack(ahead.track.id);
      if (ahead.held && !paused) await _engine.resume();
      await _refreshNext();
    } else {
      final track = await _trackFor(segment);
      if (track == null) return;
      _playTrack(track.id);
      if (paused) {
        await _engine.load(track);
        await _refreshNext();
      } else {
        await _playFrom(track, from);
      }
    }
    await _announce(segment.address.surah);
  }

  /// Where [segment] starts within its file or its clip, as [play] says.
  static Duration _startWithin(PlaybackSegment segment, Duration from) {
    if (from <= Duration.zero) return Duration.zero;
    return switch ((segment.kind, segment.source)) {
      (SegmentKind.ayah, AyahFile()) ||
      (SegmentKind.surah, SurahFile()) => from,
      (SegmentKind.ayah, SurahClip(:final start, :final end)) =>
        from > end - start ? end - start : from,
      _ => Duration.zero,
    };
  }

  /// Plays [track] from [from], which is checked against the track's length
  /// when the engine reports it.
  Future<void> _playFrom(EngineTrack track, Duration from) async {
    _startedAt = from > Duration.zero && _lengths[track.id] == null
        ? (track: track.id, offset: from)
        : null;
    await _engine.play(track, next: await _nextTrack(), from: from);
  }

  /// A start beyond the end of the playing [track], known only now, ends it
  /// as a seek to its end does (D-245).
  Future<void> _holdStartWithin(int track, Duration length) async {
    final started = _startedAt;
    if (started == null || started.track != track) return;
    _startedAt = null;
    if (started.offset <= length) return;
    await _engine.seek(length, track: track);
    _update(_state.copyWith(position: length));
  }

  /// A basmala or an isti'adha belongs to the hearing of the ayah after it,
  /// though the plan numbers it 1 in every hearing (`AU-09`).
  int _hearingOf(PlaybackSegment segment) => switch (segment.kind) {
    SegmentKind.basmala ||
    SegmentKind.istiadha => _rules?.upcoming?.repeat ?? segment.repeat,
    SegmentKind.ayah || SegmentKind.surah => segment.repeat,
  };

  /// Makes track [id] the one playing; the lengths of the tracks before it
  /// are no longer needed.
  void _playTrack(int id) {
    _playingTrack = id;
    _lengths.removeWhere((track, _) => track < id);
    _showLength();
  }

  /// Shows the playing track's length when it is an ayah's own file.
  void _showLength() {
    final length = _state.segment?.source is AyahFile
        ? _lengths[_playingTrack]
        : null;
    if (length != _state.fileDuration) {
      _update(_state.copyWith(fileDuration: () => length));
    }
  }

  /// Sets the engine's next track to the plan's next segment when it
  /// follows the current one directly, so that it plays with no gap; with a
  /// silence or a stop due in between, the engine holds instead.
  Future<void> _refreshNext() async {
    if (_rules == null || _failed || _playingTrack == null) return;
    final before = _preload;
    final next = await _nextTrack();
    if (next?.id == before?.track.id) return;
    await _engine.setNext(next);
  }

  Future<EngineTrack?> _nextTrack() async {
    final rules = _rules!;
    final current = rules.current;
    final upcoming = rules.upcoming;
    if (current == null || upcoming == null || !_followsDirectly(current)) {
      _preload = null;
      return null;
    }
    if (_preload case final preload?
        when identical(preload.segment, upcoming)) {
      return preload.track;
    }
    final located = await _preloadable(upcoming.source);
    if (located == null) {
      _preload = null;
      return null;
    }
    final track = _track(upcoming, located);
    _preload = _Preload(upcoming, track);
    return track;
  }

  // Mirrors the end-of-segment checks of PlaybackRules, which keep them
  // private; the rules still decide, this only chooses what to preload.
  bool _followsDirectly(PlaybackSegment current) {
    final rules = _rules!;
    if (current.silenceAfter > Duration.zero) return false;
    final stops = switch (rules.stopAfter) {
      StopAfter.ayah => current.kind == SegmentKind.ayah,
      StopAfter.page => current.endsPage,
      StopAfter.surah => current.endsSurah,
      null => false,
    };
    final sleeps = switch (rules.sleepTimer) {
      SleepAtEndOfAyah() => current.kind == SegmentKind.ayah,
      SleepAtEndOfSurah() => current.endsSurah,
      SleepAfter() || null => false,
    };
    return !stops && !sleeps;
  }

  /// The track of the segment starting, or null when it cannot play. Its
  /// pack may be installing meanwhile (D-224), so the player shows itself
  /// buffering, and a later command that replaces it ends the wait: the
  /// segment is then loaded again on [resume].
  Future<EngineTrack?> _trackFor(PlaybackSegment segment) async {
    final interrupt = Completer<void>();
    if (_runningAsked == _asked) {
      _interrupt = interrupt;
    } else {
      interrupt.complete();
    }
    _update(_state.copyWith(buffering: true));
    final _Lookup found;
    try {
      found = await Future.any([
        _lookUp(segment.source),
        interrupt.future.then((_) => const _Replaced()),
      ]);
    } finally {
      if (identical(_interrupt, interrupt)) _interrupt = null;
      _update(_state.copyWith(buffering: false));
    }
    if (_disposed) return null;
    switch (found) {
      case _Found(:final audio):
        return _track(segment, audio);
      case _NotFound(:final error):
        await _fail(error);
      case _Replaced():
        // What replaces it may do nothing, as a next ayah from the last one
        // does: the player then rests paused here.
        _failed = true;
        _playingTrack = null;
        await _engine.stop();
        _update(_state.copyWith(playing: false));
    }
    return null;
  }

  Future<_Lookup> _lookUp(PlaybackSource source) async {
    try {
      return switch (await _locate(_state.plan!.recitation, source)) {
        final audio? => _Found(audio),
        null => const _NotFound(PlayerError.fileMissing),
      };
    } on AudioUnavailable catch (unavailable) {
      return _NotFound(unavailable.error);
    }
  }

  /// A file to load ahead; none when it cannot be had now, and it is looked
  /// for again when its segment starts.
  Future<LocatedAudio?> _preloadable(PlaybackSource source) async {
    try {
      return await _locate(_state.plan!.recitation, source);
    } on AudioUnavailable {
      return null;
    }
  }

  EngineTrack _track(PlaybackSegment segment, LocatedAudio located) {
    final clip = segment.source;
    return EngineTrack(
      id: ++_trackIds,
      uri: located.uri,
      streamed: located.streamed,
      start: clip is SurahClip ? clip.start : null,
      end: clip is SurahClip ? clip.end : null,
    );
  }

  Future<void> _announce(int surah) async {
    if (_announcedSurah == surah) return;
    _announcedSurah = surah;
    await _engine.setMediaInfo(
      MediaInfo(
        surahName: await _surahName(surah),
        reciter: _state.plan!.recitation.reciter,
      ),
    );
  }

  Future<void> _startSilence(Duration duration) async {
    _update(_state.copyWith(inSilence: true));
    if (_state.playing) {
      _runSilence(duration);
    } else {
      _silenceLeft = duration;
      await _engine.setSessionPlaying(false);
    }
    final upcoming = _rules!.upcoming;
    if (upcoming == null) return;
    final located = await _preloadable(upcoming.source);
    if (located == null) return;
    final track = _track(upcoming, located);
    _playingTrack = null;
    await _engine.load(track);
    _engineAhead = _Preload(upcoming, track, held: true);
  }

  void _runSilence(Duration duration) {
    final serial = _serial;
    _silenceEnds = _now().add(duration);
    _silenceTimer = Timer(
      duration,
      // A pause handled after the timer fired holds what follows.
      () => unawaited(
        _serially(() => _handle(SilenceEnded(serial), paused: !_state.playing)),
      ),
    );
  }

  void _cancelSilence() {
    _silenceTimer?.cancel();
    _silenceTimer = null;
    _silenceEnds = null;
    _silenceLeft = null;
  }

  void _armSleepAlarm() {
    _sleepAlarm?.cancel();
    _sleepAlarm = null;
    final left = _rules?.sleepRemaining;
    if (left == null) return;
    _sleepAlarm = Timer(
      left,
      () => unawaited(_serially(() => _handle(const SleepTimerFired()))),
    );
  }

  /// [paused] when the user paused while the end that stopped the plan was
  /// on its way: the next queued plan then starts paused.
  Future<void> _stopped(
    StopReason reason, {
    required bool fade,
    bool paused = false,
  }) async {
    _cancelSilence();
    _sleepAlarm?.cancel();
    _preload = null;
    _engineAhead = null;
    _playingTrack = null;
    _update(
      _state.copyWith(
        playing: false,
        inSilence: false,
        stopReason: () => reason,
      ),
    );
    // The next queued plan replaces the engine's tracks without a stop, so
    // the media session stays in front.
    if (reason == StopReason.endOfPlan && _state.queue.isNotEmpty) {
      final [next, ...rest] = _state.queue;
      _update(_state.copyWith(queue: rest));
      return _start(next, 0, paused: paused);
    }
    if (fade) {
      await _engine.setNext(null);
      _fadeOut();
    } else {
      await _engine.stop();
    }
  }

  /// Steps the volume down over [sleepFade], then stops. Playing again
  /// before the end cancels it.
  void _fadeOut() {
    final run = ++_fadeRun;
    var step = 0;
    _volumeLowered = true;
    _fade = Timer.periodic(sleepFade ~/ _fadeSteps, (timer) {
      step++;
      if (step < _fadeSteps) {
        unawaited(_engine.setVolume(1 - step / _fadeSteps));
        return;
      }
      timer.cancel();
      _fade = null;
      unawaited(
        _serially(() async {
          if (run == _fadeRun) await _restoreVolume();
        }),
      );
    });
  }

  Future<void> _cancelFade() async {
    _fadeRun++;
    _fade?.cancel();
    _fade = null;
    if (_volumeLowered) await _restoreVolume();
  }

  Future<void> _restoreVolume() async {
    _volumeLowered = false;
    await _engine.stop();
    await _engine.setVolume(1);
  }

  Future<void> _seek(Duration position, int? asked) async {
    final track = _playingTrack;
    if (track == null || track != asked || _failed || !_state.seekable) {
      return;
    }
    final target = _state.seekTarget(position);
    await _engine.seek(target, track: track);
    _update(_state.copyWith(position: target));
  }

  Future<void> _pause() async {
    final rules = _rules;
    if (rules == null || rules.isStopped || !_state.playing) return;
    if (_silenceEnds case final ends?) {
      final left = ends.difference(_now());
      _cancelSilence();
      _silenceLeft = left.isNegative ? Duration.zero : left;
    }
    if (_state.inSilence) {
      await _engine.setSessionPlaying(false);
    } else {
      await _engine.pause();
    }
    _update(_state.copyWith(playing: false));
  }

  Future<void> _resume() async {
    final rules = _rules;
    final plan = _state.plan;
    if (plan == null) return;
    if (rules == null || rules.isStopped) {
      return _start(plan, _state.segmentIndex ?? 0);
    }
    if (_state.playing) return;
    if (_clipPlaying) await _endClip();
    _update(_state.copyWith(playing: true, error: () => null));
    if (_failed) return _reload();
    if (_state.inSilence) {
      _runSilence(_silenceLeft ?? Duration.zero);
      _silenceLeft = null;
      return _engine.setSessionPlaying(true);
    }
    await _engine.resume();
  }

  /// Plays the current segment again from the position kept when the
  /// connection was lost.
  Future<void> _reload() async {
    final segment = _rules!.current!;
    _failed = false;
    _preload = null;
    final length = _state.fileDuration;
    final track = await _trackFor(segment);
    if (track == null) return;
    // The same file again: its length is known until the engine reports it.
    if (length != null) _lengths[track.id] = length;
    _playTrack(track.id);
    await _playFrom(track, _state.position);
  }

  Future<void> _fail(PlayerError error) async {
    _failed = true;
    _cancelSilence();
    _preload = null;
    _engineAhead = null;
    _playingTrack = null;
    await _engine.stop();
    _update(_state.copyWith(playing: false, error: () => error));
  }

  Future<void> _nextAyah() => _jumpForward(
    (segment, current) =>
        segment.address.surah != current.surah ||
        segment.address.ayah != current.ayah,
  );

  Future<void> _previousAyah() =>
      _jumpBack((segment) => (segment.address.surah, segment.address.ayah));

  Future<void> _jumpForward(
    bool Function(PlaybackSegment segment, ({int surah, int ayah}) current)
    wanted,
  ) async {
    final (plan, index, current) = _position() ?? (null, 0, null);
    if (plan == null || current == null) return;
    final here = (surah: current.address.surah, ayah: current.address.ayah);
    var at = 0;
    for (final segment in plan.segments) {
      if (at > index) {
        if (wanted(segment, here)) return _start(plan, at);
        // A plan repeating without end never reaches another ayah once it
        // comes back to this one.
        if (plan.repeat.isUnlimited &&
            segment.kind == current.kind &&
            segment.address == current.address) {
          return;
        }
      }
      at++;
    }
  }

  /// Goes to the start of the run of segments, grouped by [key], before
  /// the current run; from the first run, to its start.
  Future<void> _jumpBack(Object Function(PlaybackSegment segment) key) async {
    final (plan, index, current) = _position() ?? (null, 0, null);
    if (plan == null || current == null) return;
    var previousRun = 0;
    var currentRun = 0;
    Object? runKey;
    var at = 0;
    for (final segment in plan.segments.take(index + 1)) {
      final segmentKey = key(segment);
      if (at == 0 || segmentKey != runKey) {
        previousRun = currentRun;
        currentRun = at;
        runKey = segmentKey;
      }
      at++;
    }
    await _start(plan, currentRun == 0 ? 0 : previousRun);
  }

  (PlaybackPlan, int, PlaybackSegment)? _position() {
    final plan = _state.plan;
    final index = _state.segmentIndex;
    final segment = _state.segment;
    if (_rules == null || plan == null || index == null || segment == null) {
      return null;
    }
    return (plan, index, segment);
  }

  Future<void> _onEngine(EngineEvent event) async {
    switch (event) {
      case TrackEnded(:final id) when id == _playingTrack:
        _engineAhead = _preload;
        _preload = null;
        _playingTrack = _engineAhead?.track.id;
        await _handle(SegmentEnded(_serial), paused: !_state.playing);
      case TrackEnded():
        break;
      case PositionChanged(:final position):
        if (!_state.inSilence && !_failed && _playingTrack != null) {
          _update(_state.copyWith(position: position));
        }
      case DurationChanged(:final id, :final duration):
        _lengths[id] = duration;
        if (id == _playingTrack) {
          _showLength();
          await _holdStartWithin(id, duration);
        }
      case ClipEnded(:final id) when id == _clipTrack:
        _clipTrack = null;
        if (_clip case final current?) {
          _setClip(WordClipState(current.clip, WordClipStatus.ended));
        }
      case ClipFailed(:final id, :final failure) when id == _clipTrack:
        _clipTrack = null;
        if (_clip case final current?) {
          _setClip(
            WordClipState(
              current.clip,
              WordClipStatus.failed,
              error: switch (failure) {
                EngineFailure.connection => PlayerError.connectionFailed,
                EngineFailure.playback => PlayerError.playbackFailed,
              },
            ),
          );
        }
      case ClipEnded() || ClipFailed():
        break;
      case BufferingChanged(:final buffering):
        _update(_state.copyWith(buffering: buffering));
      case EngineFailed(:final failure):
        if (_rules == null || _rules!.isStopped) return;
        // Only the next ayah's preload failed; it is fetched again when
        // the silence ends.
        if (_state.inSilence) {
          _engineAhead = null;
          return;
        }
        await _fail(switch (failure) {
          EngineFailure.connection => PlayerError.connectionFailed,
          EngineFailure.playback => PlayerError.playbackFailed,
        });
      case RemoteCommandReceived(:final command):
        await switch (command) {
          RemotePlay() => _resume(),
          RemotePause() => _pause(),
          RemoteStop() => _handle(const UserStopped()),
          RemoteNext() => _nextAyah(),
          RemotePrevious() => _previousAyah(),
          // Taken by the listener in the constructor, as a [seek].
          RemoteSeek() => Future<void>.value(),
        };
    }
  }
}

sealed class _Lookup {
  const _Lookup();
}

final class _Found extends _Lookup {
  const _Found(this.audio);

  final LocatedAudio audio;
}

final class _NotFound extends _Lookup {
  const _NotFound(this.error);

  final PlayerError error;
}

/// A later command took the place of the segment that was waiting.
final class _Replaced extends _Lookup {
  const _Replaced();
}

final class _Preload {
  const _Preload(this.segment, this.track, {this.held = false});

  final PlaybackSegment segment;
  final EngineTrack track;

  /// Loaded and paused at its start, rather than queued after the current
  /// track.
  final bool held;
}
